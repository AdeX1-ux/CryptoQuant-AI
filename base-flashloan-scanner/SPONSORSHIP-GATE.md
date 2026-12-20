# Sponsorship gate — design only

The receiver contract cannot establish that its own transaction is gas-free. Gas sponsorship is negotiated outside the Aave callback by an ERC-4337 bundler/paymaster.

**Fail-closed rule:** do not sign or submit a UserOperation unless the sponsor returns a valid, unexpired sponsorship quote for the exact operation and the user's direct cost and liability are provably zero.

Required checks:
- Base chain ID 8453.
- Sender is the expected ERC-4337 smart account.
- Target and calldata are exactly the reviewed flash-loan receiver call.
- If account deployment is needed, deployment calldata is explicitly covered.
- Paymaster address is on a separately maintained trusted allowlist.
- Paymaster quote is valid for the full UserOperation gas envelope and has not expired.
- User pays 0 native gas, 0 token fee, 0 deposit, and has no reimbursement or subscription obligation.
- Sponsor budget/credits are available at simulation and submission time.
- Any missing/ambiguous field means rejection; no EOA fallback.

Coinbase CDP Paymaster is a candidate to evaluate. Its public offer of introductory credits is not proof of this user's eligibility, not a promise of indefinite free gas, and not an on-chain guarantee. This repository currently contains no credentials, account connection, signing code, bundler submission, or transaction broadcast.
