/**
 * Fail-closed validation for a normalized ERC-4337 sponsorship quote.
 *
 * This is NOT a Coinbase CDP API client, signer, bundler, or broadcaster.
 * A trusted provider adapter must obtain and authenticate the quote first.
 * The caller must stop if this function returns false.
 */

export type SponsorshipQuote = {
  chainId: number;
  operationHash: string;
  paymasterAddress: string;
  paymasterAndData: string;
  validUntil: number; // Unix seconds
  maxUserGasCostWei: string;
  maxUserTokenCost: string;
  userDepositRequired: boolean;
  reimbursementRequired: boolean;
  subscriptionRequired: boolean;
  coversExecutionGas: boolean;
  coversVerificationGas: boolean;
  coversPreVerificationGas: boolean;
  coversAccountDeployment: boolean;
  sponsorBudgetConfirmed: boolean;
  providerResponseAuthenticated: boolean;
};

export type SponsorGateInput = {
  expectedOperationHash: string;
  expectedPaymasterAddress: string;
  accountDeploymentNeeded: boolean;
  nowUnixSeconds?: number;
};

export function verifyZeroCostSponsorship(
  quote: SponsorshipQuote | null | undefined,
  input: SponsorGateInput,
): { ok: boolean; reason: string } {
  const fail = (reason: string) => ({ ok: false, reason });
  if (!quote) return fail("No sponsor quote.");
  if (quote.chainId !== 8453) return fail("Wrong chain; Base Mainnet (8453) required.");
  if (!quote.providerResponseAuthenticated) return fail("Sponsor response is not authenticated.");
  if (!quote.operationHash || quote.operationHash.toLowerCase() !== input.expectedOperationHash.toLowerCase()) {
    return fail("Quote does not bind to the exact UserOperation.");
  }
  if (!quote.paymasterAddress || quote.paymasterAddress.toLowerCase() !== input.expectedPaymasterAddress.toLowerCase()) {
    return fail("Paymaster is not the explicitly trusted paymaster.");
  }
  if (!/^0x[0-9a-fA-F]+$/.test(quote.paymasterAndData)) {
    return fail("Missing or malformed paymasterAndData.");
  }
  const now = input.nowUnixSeconds ?? Math.floor(Date.now() / 1000);
  if (!Number.isFinite(quote.validUntil) || quote.validUntil <= now) {
    return fail("Sponsor quote is expired or has no valid expiry.");
  }

  let gasCost: bigint;
  let tokenCost: bigint;
  try {
    gasCost = BigInt(quote.maxUserGasCostWei);
    tokenCost = BigInt(quote.maxUserTokenCost);
  } catch {
    return fail("Malformed user-cost fields.");
  }
  if (gasCost !== 0n || tokenCost !== 0n) return fail("User cost is not exactly zero.");
  if (quote.userDepositRequired || quote.reimbursementRequired || quote.subscriptionRequired) {
    return fail("Sponsor terms require a deposit, reimbursement, or subscription.");
  }
  if (
    !quote.coversExecutionGas ||
    !quote.coversVerificationGas ||
    !quote.coversPreVerificationGas
  ) return fail("Sponsor does not cover the complete UserOperation gas envelope.");
  if (input.accountDeploymentNeeded && !quote.coversAccountDeployment) {
    return fail("Account deployment is not explicitly sponsored.");
  }
  if (!quote.sponsorBudgetConfirmed) return fail("Sponsor budget/credits are not confirmed.");
  return { ok: true, reason: "Exact operation has a currently valid, fully sponsored zero-user-cost quote." };
}
