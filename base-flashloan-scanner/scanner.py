#!/usr/bin/env python3
"""Read-only Base WETH/USDC pool discovery. Never submits transactions."""

from __future__ import annotations

import sys
from dataclasses import dataclass
from typing import Any

import requests

CHAIN = "base"
USDC = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
WETH = "0x4200000000000000000000000000000000000006"
SEARCH_URL = "https://api.dexscreener.com/latest/dex/search/"
MIN_LIQUIDITY_USD = 25_000.0
HTTP_TIMEOUT_SECONDS = 15


@dataclass(frozen=True)
class Pool:
    dex: str
    pair_address: str
    price_usdc_per_weth: float
    liquidity_usd: float
    url: str


def _address(value: Any) -> str:
    return str(value or "").lower()


def fetch_pools() -> list[Pool]:
    response = requests.get(
        SEARCH_URL,
        params={"q": "WETH USDC"},
        timeout=HTTP_TIMEOUT_SECONDS,
        headers={"User-Agent": "base-flashloan-scanner/0.1"},
    )
    response.raise_for_status()
    payload = response.json()

    pools: list[Pool] = []
    for pair in payload.get("pairs") or []:
        if _address(pair.get("chainId")) != CHAIN:
            continue

        base = pair.get("baseToken") or {}
        quote = pair.get("quoteToken") or {}
        base_address = _address(base.get("address"))
        quote_address = _address(quote.get("address"))

        # Accept only the canonical Base WETH/USDC pair, in either orientation.
        if {base_address, quote_address} != {WETH, USDC}:
            continue

        try:
            liquidity = float((pair.get("liquidity") or {}).get("usd") or 0)
            if base_address == WETH:
                # priceUsd is the USD value of one base token (WETH).
                price = float(pair.get("priceUsd") or 0)
            else:
                # Here base is USDC and quote is WETH; priceNative is
                # WETH per USDC, so invert it to obtain USDC per WETH.
                price_native = float(pair.get("priceNative") or 0)
                price = 1.0 / price_native if price_native > 0 else 0
        except (TypeError, ValueError, ZeroDivisionError):
            continue

        if price <= 0 or liquidity < MIN_LIQUIDITY_USD:
            continue

        pools.append(
            Pool(
                dex=str(pair.get("dexId") or "unknown"),
                pair_address=str(pair.get("pairAddress") or ""),
                price_usdc_per_weth=price,
                liquidity_usd=liquidity,
                url=str(pair.get("url") or ""),
            )
        )

    unique = {pool.pair_address.lower(): pool for pool in pools}
    return sorted(unique.values(), key=lambda p: p.price_usdc_per_weth)


def main() -> int:
    print("BASE FLASH-LOAN SCANNER | READ-ONLY DISCOVERY")
    print("Network: Base Mainnet (8453)")
    print(f"Pair: WETH / native USDC | Minimum pool liquidity: ${MIN_LIQUIDITY_USD:,.0f}")
    print("Safety: no wallet access, signing, approvals, or transactions.\n")

    try:
        pools = fetch_pools()
    except requests.RequestException as exc:
        print(f"Data-source request failed: {exc}", file=sys.stderr)
        return 1
    except (ValueError, KeyError) as exc:
        print(f"Could not parse market data: {exc}", file=sys.stderr)
        return 1

    if len(pools) < 2:
        print(f"Found {len(pools)} qualifying pool(s). Need at least two to compare.")
        return 0

    print(f"Found {len(pools)} qualifying pools:\n")
    for pool in pools:
        print(
            f"{pool.dex:18} "
            f"{pool.price_usdc_per_weth:>12,.4f} USDC/WETH  "
            f"liquidity ${pool.liquidity_usd:>12,.0f}  "
            f"pair {pool.pair_address}"
        )
        if pool.url:
            print(f"  {pool.url}")

    cheapest, richest = pools[0], pools[-1]
    spread_bps = (
        (richest.price_usdc_per_weth / cheapest.price_usdc_per_weth) - 1.0
    ) * 10_000

    print("\nObserved spot-price dispersion:")
    print(f"  Low:  {cheapest.price_usdc_per_weth:,.4f} USDC/WETH ({cheapest.dex})")
    print(f"  High: {richest.price_usdc_per_weth:,.4f} USDC/WETH ({richest.dex})")
    print(f"  Spread: {spread_bps:,.2f} bps")

    print("\nNOT AN EXECUTABLE OPPORTUNITY.")
    print(
        "This result is not size-aware and excludes swap fees, price impact, "
        "flash-loan premium, gas/L2 fees, MEV, reverts, and sponsor eligibility."
    )
    print("No $50 net-profit test has been passed. Do not trade from this output.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
