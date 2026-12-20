# Base Aave V3 USDC Flash-Loan Integration (not deployed)

This folder contains a deliberately incomplete, **non-executing integration scaffold**. No contract has been deployed and no transaction has been sent.

## Verified Base/Aave configuration

- Chain ID: `8453` (Base Mainnet).
- Aave V3 PoolAddressesProvider: `0xe20fCBdBfFC4Dd138cE8b2E6FBb6CB49777ad64D`.
- Aave V3 Pool proxy currently listed by the Aave Address Book: `0xA238Dd80C259a72e81d7e4664a9801593F98d1c5`.
- Native Circle USDC: `0x833589fCD6eDb6E08f4c7C32D4F71b54bdA02913` (6 decimals).

The contract resolves the Pool through `PoolAddressesProvider.getPool()` at runtime instead of trusting a hard-coded Pool proxy. Verify these addresses and reserve status again immediately before any future deployment or simulation.

## What the receiver does

1. Owner calls `startFlashLoan(amount, router, routeData, minProfit)`.
2. Contract requests one USDC asset through Aave V3 `flashLoanSimple`.
3. Aave calls `executeOperation` in the same transaction.
4. Receiver approves only the configured router for exactly the borrowed amount, executes its calldata, then clears the router allowance.
5. Receiver requires its post-route USDC balance to cover its starting balance + principal + Aave premium + minimum profit.
6. It transfers only the surplus profit to the configured recipient and approves Aave for exact repayment.
7. Aave pulls principal + premium. If any check fails, the entire transaction reverts.

## Important limitations

- This is **not a profitable strategy** and includes no DEX integration, route finder, quote adapter, price-impact calculation, MEV protection, or fork test yet.
- Router calldata is router-specific. Only allowlist a reviewed router and a reviewed calldata builder. An allowlisted router is a powerful trust boundary.
- The `minProfit` check is net of Aave premium but **does not include gas**. It cannot establish $50 net profit on its own.
- No generic `execute arbitrary target` method is provided.
- The contract owner is set at construction. For a gas-sponsored flow, the owner should ultimately be an ERC-4337 smart account controlled by the user's wallet, not an ordinary EOA.
- No private key, seed phrase, or MetaMask connection belongs in this repository.

## Zero-cost gas sponsorship: fail closed

An Aave flash loan does not pay the transaction's network gas. The gas payer must be an ERC-4337 paymaster/sponsor (or another explicit sponsor).

Coinbase CDP Paymaster can sponsor Base smart-account UserOperations and advertises introductory gas credits, but the published offer is conditional/limited; it does **not** prove that this particular wallet, smart account, contract deployment, or arbitrage call is eligible. The credits are not Aave liquidity and do not pay the Aave flash-loan premium.

Before any future execution is even considered, an off-chain sponsor gate must verify all of the following for the exact UserOperation:
- smart account is deployed or deployment is also explicitly sponsored;
- paymaster quote is returned for the exact chain, sender, target, calldata, and gas limits;
- quote identifies an approved paymaster and has not expired;
- paymaster policy explicitly covers the receiver call and any required account deployment;
- user's maximum direct gas charge, token charge, deposit, and reimbursement liability are all zero;
- sponsor credits/budget remain available for the expected gas;
- the user is shown the exact sponsored operation and separately approves signing it.

If any condition is unknown, rejected, expired, capped, or requires the user to pay anything, **do not submit**. A paymaster quote is not a guarantee of inclusion or permanent free service. Never silently fall back to an EOA transaction.

## Current status

- Solidity receiver scaffold: added, not compiled or audited in this environment.
- Pool and USDC constants: sourced from the Aave Address Book.
- DEX route adapter: not implemented.
- ERC-4337 smart-account integration: not implemented.
- Sponsor eligibility for the user's account: **not verified**.
- Deployment: **not performed**.
- Transactions: **none**.

## Next engineering work (still test-only)

1. Add Foundry tests with mocked Aave Pool, ERC-20, and allowlisted router.
2. Add a specific DEX router adapter with exact-output/return-to-USDC guarantees.
3. Add quote aggregation, gas/L1 data fee estimation, and full fork simulation.
4. Add CDP paymaster UserOperation sponsorship checks, without any broadcast method enabled.
5. Audit and independently verify the entire system before considering a live deployment.
