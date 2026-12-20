# Base Flash-Loan Arbitrage Scanner (Read-only)

Phase 1 is a **pool-discovery scanner**, not an execution bot. It queries the public DexScreener API for Base WETH/USDC pools, checks liquidity, and reports observed spot-price dispersion.

## Hard safety boundaries

- Base Mainnet only (chain ID 8453).
- Target asset: native Circle USDC on Base: `0x833589fCD6eDb6E08f4c7C32D4F71b54bdA02913`.
- WETH: `0x4200000000000000000000000000000000000006`.
- No MetaMask connection, private key, seed phrase, signing, approvals, deployment, or transactions.
- The configured recipient address is informational only. It is not used by this scanner.
- **No candidate is called executable or profitable.** Spot-price dispersion is not a size-aware swap quote and excludes fees, price impact, flash-loan premium, gas, MEV, failed-transaction costs, and sponsorship eligibility.
- The $50 net-profit rule is not evaluated in Phase 1. A later phase must obtain firm size-specific quotes and simulate the complete flash-loan receiver transaction before it can evaluate the threshold.

## Run locally

Python 3.10+

```bash
python -m venv .venv
source .venv/bin/activate   # Windows: .venv\\Scripts\\activate
pip install -r requirements.txt
python scanner.py
```

No API key or wallet connection is required for this discovery-only phase. DexScreener availability and rate limits may change.

## Output

For each matching Base pool, the scanner prints the DEX, pair address, liquidity, and spot price in USDC per WETH. It also reports the observed spread between the cheapest and most expensive pool.

A spread is only a lead for further investigation. It is **not** an arbitrage signal.

## Next engineering gates

1. Add firm, size-specific quotes from independent routing sources (some providers require API keys).
2. Read current Aave V3 Base reserve availability and live flash-loan premium from the deployed Pool.
3. Calculate exact route fees, slippage, gas and L2 data fees.
4. Simulate the entire receiver callback and repayment path against a fork/current state.
5. Verify a genuinely free, eligible gas sponsor with no user payment or liability.
6. Only report a candidate if conservative net profit is at least $50 and all gates pass.

Until every gate is verified, this remains a read-only research tool.
