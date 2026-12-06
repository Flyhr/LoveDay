import {
  createCipheriv,
  createDecipheriv,
  createHmac,
  randomBytes,
  randomInt,
} from 'node:crypto';
import { z } from 'zod';
import { ConfigurationError } from '../common/configuration-error';
import { readBase64Key } from '../common/keys';

const ENVELOPE_VERSION = 1;
const IV_BYTES = 12;
const TAG_BYTES = 16;
const ENVELOPE_HEADER_BYTES = 1 + IV_BYTES + TAG_BYTES;

export interface EmailEnvelopePayload {
  email: string;
  code: string;
  purpose: 'REGISTER' | 'RESET_PASSWORD';
  expiresAt: string;
}

const emailEnvelopePayloadSchema = z
  .object({
    email: z.string().max(254),
    code: z.string().regex(/^[0-9]{6}$/),
    purpose: z.enum(['REGISTER', 'RESET_PASSWORD']),
    expiresAt: z.string().datetime(),
  })
  .strict();

export class EnvelopeError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'EnvelopeError';
  }
}

export function assertEmailEncryptionKey(): void {
  readEmailEncryptionKey();
}

export function assertVerificationCodeHmacKey(): void {
  readBase64Key('VERIFICATION_CODE_HMAC_KEY_BASE64', 32);
}

export function generateVerificationCode(): string {
  return randomInt(0, 1_000_000).toString().padStart(6, '0');
}

export function hmacVerificationCode(
  challengeId: string,
  code: string,
): string {
  const key = readBase64Key('VERIFICATION_CODE_HMAC_KEY_BASE64', 32);
  return createHmac('sha256', key)
    .update(`verification-code:v1:${challengeId}:${code}`, 'utf8')
    .digest('base64url');
}

export function encryptEmailEnvelope(
  payload: EmailEnvelopePayload,
  challengeId: string,
): Buffer {
  const key = readEmailEncryptionKey();
  const iv = randomBytes(IV_BYTES);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  cipher.setAAD(Buffer.from(`email_outbox:v1:${challengeId}`, 'utf8'));
  const ciphertext = Buffer.concat([
    cipher.update(JSON.stringify(payload), 'utf8'),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return Buffer.concat([Buffer.from([ENVELOPE_VERSION]), iv, tag, ciphertext]);
}

export function decryptEmailEnvelope(
  envelope: Buffer,
  challengeId: string,
): EmailEnvelopePayload {
  if (envelope.length <= ENVELOPE_HEADER_BYTES) {
    throw new EnvelopeError('envelope is too short');
  }
  if (envelope[0] !== ENVELOPE_VERSION) {
    throw new EnvelopeError('unsupported envelope version');
  }

  const ivStart = 1;
  const tagStart = ivStart + IV_BYTES;
  const ciphertextStart = tagStart + TAG_BYTES;
  const iv = envelope.subarray(ivStart, tagStart);
  const tag = envelope.subarray(tagStart, ciphertextStart);
  const ciphertext = envelope.subarray(ciphertextStart);

  let plaintext: string;
  try {
    const key = readEmailEncryptionKey();
    const decipher = createDecipheriv('aes-256-gcm', key, iv);
    decipher.setAAD(Buffer.from(`email_outbox:v1:${challengeId}`, 'utf8'));
    decipher.setAuthTag(tag);
    plaintext = Buffer.concat([
      decipher.update(ciphertext),
      decipher.final(),
    ]).toString('utf8');
  } catch (error) {
    if (error instanceof ConfigurationError || error instanceof EnvelopeError) {
      throw error;
    }
    throw new EnvelopeError('envelope authentication failed');
  }

  try {
    return emailEnvelopePayloadSchema.parse(JSON.parse(plaintext));
  } catch {
    throw new EnvelopeError('envelope payload is invalid');
  }
}

function readEmailEncryptionKey(): Buffer {
  return readBase64Key('EMAIL_ENCRYPTION_KEY_BASE64', 32);
}
