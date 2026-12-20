// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal Aave V3 interfaces. The Pool is resolved from the provider
///         at call time so an Aave Pool proxy upgrade is not hard-coded here.
interface IPoolAddressesProvider {
    function getPool() external view returns (address);
}

interface IAaveV3Pool {
    function flashLoanSimple(
        address receiverAddress,
        address asset,
        uint256 amount,
        bytes calldata params,
        uint16 referralCode
    ) external;
}

interface IERC20Minimal {
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

/// @title BaseUsdcFlashLoanReceiver
/// @notice Conservative Aave V3 flashLoanSimple receiver for Base native USDC.
/// @dev This is an un-deployed integration scaffold. It has no built-in DEX
///      router and cannot discover profitable routes. The owner must explicitly
///      allowlist a router and provide its calldata. Never allowlist an
///      unreviewed router. Gas sponsorship is an off-chain ERC-4337 concern;
///      this contract cannot prove that the initiating UserOperation is free.
contract BaseUsdcFlashLoanReceiver {
    error Unauthorized();
    error WrongChain();
    error InvalidAddress();
    error InvalidAmount();
    error RouterNotAllowed();
    error InvalidCallback();
    error LoanNotActive();
    error InsufficientProfit(uint256 actual, uint256 required);
    error TokenCallFailed();
    error RouteCallFailed(bytes reason);

    uint256 public constant BASE_CHAIN_ID = 8453;
    address public constant USDC = 0x833589fCD6eDb6E08f4c7C32D4F71b54bdA02913;

    IPoolAddressesProvider public immutable ADDRESSES_PROVIDER;
    address public immutable OWNER;
    address public immutable PROFIT_RECIPIENT;

    mapping(address => bool) public allowedRouter;

    bool private loanActive;
    address private expectedRouter;
    uint256 private expectedAmount;
    uint256 private minimumProfit;
    uint256 private startingBalance;
    bytes private pendingRouteData;

    event RouterPermissionChanged(address indexed router, bool allowed);
    event FlashLoanRequested(uint256 amount, address indexed router, uint256 minimumProfit);
    event ArbitrageSettled(uint256 amount, uint256 premium, uint256 profit, address indexed recipient);

    modifier onlyOwner() {
        if (msg.sender != OWNER) revert Unauthorized();
        _;
    }

    constructor(address addressesProvider, address profitRecipient) {
        if (block.chainid != BASE_CHAIN_ID) revert WrongChain();
        if (addressesProvider == address(0) || profitRecipient == address(0)) {
            revert InvalidAddress();
        }
        ADDRESSES_PROVIDER = IPoolAddressesProvider(addressesProvider);
        OWNER = msg.sender;
        PROFIT_RECIPIENT = profitRecipient;
    }

    /// @notice Allow or revoke a DEX router. This is a high-trust owner action.
    function setRouterAllowed(address router, bool allowed) external onlyOwner {
        if (router == address(0)) revert InvalidAddress();
        allowedRouter[router] = allowed;
        emit RouterPermissionChanged(router, allowed);
    }

    /// @notice Initiate a single-asset USDC flash loan.
    /// @param amount USDC amount in 6-decimal base units.
    /// @param router An explicitly allowlisted DEX/router contract.
    /// @param routeData Router-specific calldata that must swap back into USDC.
    /// @param minProfit Minimum profit in USDC base units, net of Aave premium
    ///                  but not net of the off-chain gas bill.
    function startFlashLoan(
        uint256 amount,
        address router,
        bytes calldata routeData,
        uint256 minProfit
    ) external onlyOwner {
        if (block.chainid != BASE_CHAIN_ID) revert WrongChain();
        if (loanActive) revert LoanNotActive();
        if (amount == 0 || router == address(0)) revert InvalidAmount();
        if (!allowedRouter[router]) revert RouterNotAllowed();

        loanActive = true;
        expectedRouter = router;
        expectedAmount = amount;
        minimumProfit = minProfit;
        startingBalance = IERC20Minimal(USDC).balanceOf(address(this));
        pendingRouteData = routeData;

        emit FlashLoanRequested(amount, router, minProfit);
        IAaveV3Pool(ADDRESSES_PROVIDER.getPool()).flashLoanSimple(
            address(this), USDC, amount, bytes(""), 0
        );

        // The Pool pulls amount + premium after executeOperation returns.
        loanActive = false;
        expectedRouter = address(0);
        expectedAmount = 0;
        minimumProfit = 0;
        startingBalance = 0;
        delete pendingRouteData;
    }

    /// @notice Aave V3 callback. Only the currently registered Pool may call it.
    function executeOperation(
        address asset,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata
    ) external returns (bool) {
        if (msg.sender != ADDRESSES_PROVIDER.getPool()) revert InvalidCallback();
        if (!loanActive || initiator != address(this)) revert InvalidCallback();
        if (asset != USDC || amount != expectedAmount) revert InvalidCallback();

        IERC20Minimal token = IERC20Minimal(USDC);
        address router = expectedRouter;

        // Give only the approved router an exact, temporary allowance.
        _forceApprove(token, router, amount);
        (bool ok, bytes memory reason) = router.call(pendingRouteData);
        _forceApprove(token, router, 0);
        if (!ok) revert RouteCallFailed(reason);

        uint256 owed = amount + premium;
        uint256 balanceAfterRoute = token.balanceOf(address(this));
        uint256 requiredBalance = startingBalance + owed + minimumProfit;
        if (balanceAfterRoute < requiredBalance) {
            uint256 actual = balanceAfterRoute > startingBalance + owed
                ? balanceAfterRoute - startingBalance - owed
                : 0;
            revert InsufficientProfit(actual, minimumProfit);
        }

        uint256 profit = balanceAfterRoute - startingBalance - owed;
        if (profit > 0 && !_safeTransfer(token, PROFIT_RECIPIENT, profit)) {
            revert TokenCallFailed();
        }

        // Aave pulls the principal plus premium after this callback returns.
        _forceApprove(token, msg.sender, owed);
        emit ArbitrageSettled(amount, premium, profit, PROFIT_RECIPIENT);
        return true;
    }

    function _forceApprove(IERC20Minimal token, address spender, uint256 value) private {
        if (!_safeApprove(token, spender, 0)) revert TokenCallFailed();
        if (value != 0 && !_safeApprove(token, spender, value)) revert TokenCallFailed();
    }

    function _safeApprove(IERC20Minimal token, address spender, uint256 value)
        private
        returns (bool)
    {
        (bool success, bytes memory data) =
            address(token).call(abi.encodeCall(IERC20Minimal.approve, (spender, value)));
        return success && (data.length == 0 || abi.decode(data, (bool)));
    }

    function _safeTransfer(IERC20Minimal token, address to, uint256 value)
        private
        returns (bool)
    {
        (bool success, bytes memory data) =
            address(token).call(abi.encodeCall(IERC20Minimal.transfer, (to, value)));
        return success && (data.length == 0 || abi.decode(data, (bool)));
    }
}
