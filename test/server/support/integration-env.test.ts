import { describe, expect, it } from 'vitest';
import { createRandomTestKey } from './integration-env';

describe('createRandomTestKey', () => {
  it('returns a 32-byte key that differs between test processes', () => {
    const first = createRandomTestKey();
    const second = createRandomTestKey();

    expect(Buffer.from(first, 'base64')).toHaveLength(32);
    expect(Buffer.from(second, 'base64')).toHaveLength(32);
    expect(first).not.toBe(second);
  });
});
