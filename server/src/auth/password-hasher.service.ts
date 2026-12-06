import { Injectable } from '@nestjs/common';
import {
  Algorithm,
  hash as argon2Hash,
  verify as argon2Verify,
} from '@node-rs/argon2';
import { randomBytes } from 'node:crypto';

const ARGON2_OPTIONS = {
  algorithm: Algorithm.Argon2id,
  memoryCost: 19 * 1024,
  timeCost: 2,
  parallelism: 1,
} as const;

@Injectable()
export class PasswordHasherService {
  private dummyHash: Promise<string> | null = null;

  hash(password: string): Promise<string> {
    return argon2Hash(password, ARGON2_OPTIONS);
  }

  async verify(passwordHash: string | null, password: string): Promise<boolean> {
    if (passwordHash === null) {
      await this.verifyDummy(password);
      return false;
    }
    return argon2Verify(passwordHash, password);
  }

  private verifyDummy(password: string): Promise<boolean> {
    this.dummyHash ??= argon2Hash(
      randomBytes(32).toString('base64url'),
      ARGON2_OPTIONS,
    );
    return this.dummyHash.then((dummyHash) => argon2Verify(dummyHash, password));
  }
}
