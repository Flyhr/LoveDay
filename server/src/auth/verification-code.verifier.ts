import { timingSafeEqual } from 'node:crypto';
import type { Transaction } from 'kysely';
import type { Database } from '../database/schema';
import { hmacVerificationCode } from './verification-code.crypto';

const MAX_ATTEMPTS = 5;

export type VerificationCodePurpose = 'REGISTER' | 'RESET_PASSWORD';

export interface VerificationCodeInput {
  challengeId: string;
  emailNormalized: string;
  purpose: VerificationCodePurpose;
  code: string;
}

export type VerificationCodeResult = 'VERIFIED' | 'INVALID';

// A wrong code records one attempt before returning INVALID; callers must let
// this transaction commit before mapping the result to INVALID_CODE.
export async function verifyAndConsumeVerificationCode(
  transaction: Transaction<Database>,
  input: VerificationCodeInput,
): Promise<VerificationCodeResult> {
  const challenge = await transaction
    .selectFrom('verification_codes')
    .select([
      'email_normalized',
      'purpose',
      'code_hmac',
      'attempts',
      'expires_at',
      'consumed_at',
    ])
    .where('id', '=', input.challengeId)
    .forUpdate()
    .executeTakeFirst();

  const now = new Date();
  if (
    !challenge ||
    challenge.email_normalized !== input.emailNormalized ||
    challenge.purpose !== input.purpose ||
    challenge.consumed_at !== null ||
    challenge.expires_at.getTime() <= now.getTime() ||
    challenge.attempts >= MAX_ATTEMPTS
  ) {
    return 'INVALID';
  }

  if (
    !verificationCodeMatches(input.challengeId, input.code, challenge.code_hmac)
  ) {
    await transaction
      .updateTable('verification_codes')
      .set({ attempts: challenge.attempts + 1 })
      .where('id', '=', input.challengeId)
      .execute();
    return 'INVALID';
  }

  await transaction
    .updateTable('verification_codes')
    .set({ consumed_at: now })
    .where('id', '=', input.challengeId)
    .execute();

  return 'VERIFIED';
}

function verificationCodeMatches(
  challengeId: string,
  code: string,
  storedHmac: string,
): boolean {
  const expected = Buffer.from(
    hmacVerificationCode(challengeId, code),
    'utf8',
  );
  const actual = Buffer.from(storedHmac, 'utf8');
  return expected.length === actual.length && timingSafeEqual(expected, actual);
}
