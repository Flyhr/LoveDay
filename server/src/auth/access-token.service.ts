import { Injectable } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { readBase64Key } from '../common/keys';
import { serviceUnavailable, unauthenticated } from '../common/api-error';

export const ACCESS_TOKEN_TTL_SECONDS = 900;
const ISSUER = 'loveday-api';
const AUDIENCE = 'loveday-mobile';
const ALGORITHM = 'HS256';
const KEY_ID = 'loveday-access-v1';
const KEY_ENV = 'ACCESS_TOKEN_KEY_BASE64';

export interface AccessTokenIdentity {
  userId: string;
  sessionId: string;
}

interface AccessTokenPayload {
  sub: string;
  sid: string;
}

interface DecodedAccessToken {
  header?: {
    alg?: string;
    kid?: string;
  };
  payload?: Partial<AccessTokenPayload>;
}

@Injectable()
export class AccessTokenService {
  constructor(private readonly jwt: JwtService) {}

  async sign(userId: string, sessionId: string): Promise<string> {
    let secret: Buffer;
    try {
      secret = readBase64Key(KEY_ENV, 32);
    } catch {
      throw serviceUnavailable();
    }

    return this.jwt.signAsync(
      { sub: userId, sid: sessionId },
      {
        secret,
        algorithm: ALGORITHM,
        issuer: ISSUER,
        audience: AUDIENCE,
        expiresIn: ACCESS_TOKEN_TTL_SECONDS,
        keyid: KEY_ID,
      },
    );
  }

  async verify(token: string): Promise<AccessTokenIdentity> {
    let secret: Buffer;
    try {
      secret = readBase64Key(KEY_ENV, 32);
    } catch {
      throw serviceUnavailable();
    }

    try {
      const decoded = this.jwt.decode<DecodedAccessToken>(token, {
        complete: true,
      });
      if (
        !decoded?.header ||
        decoded.header.alg !== ALGORITHM ||
        decoded.header.kid !== KEY_ID ||
        !decoded.payload ||
        typeof decoded.payload.sub !== 'string' ||
        typeof decoded.payload.sid !== 'string'
      ) {
        throw unauthenticated();
      }

      const payload = await this.jwt.verifyAsync<AccessTokenPayload>(token, {
        secret,
        algorithms: [ALGORITHM],
        issuer: ISSUER,
        audience: AUDIENCE,
      });
      if (
        typeof payload.sub !== 'string' ||
        typeof payload.sid !== 'string'
      ) {
        throw unauthenticated();
      }

      return { userId: payload.sub, sessionId: payload.sid };
    } catch {
      throw unauthenticated();
    }
  }
}
