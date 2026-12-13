import { createHmac, randomUUID } from 'node:crypto';
import { Injectable } from '@nestjs/common';
import { rateLimited, serviceUnavailable } from '../common/api-error';
import { ConfigurationError } from '../common/configuration-error';
import { readBase64Key } from '../common/keys';
import { RedisService } from '../redis/redis.service';

const CONSUME_SCRIPT = `
local n = #KEYS
local window = ARGV[n + 1]
for i = 1, n do
  local count = tonumber(redis.call('GET', KEYS[i]) or '0')
  local ttl = redis.call('TTL', KEYS[i])
  if count >= tonumber(ARGV[i]) then
    if ttl < 0 then
      redis.call('EXPIRE', KEYS[i], window)
      ttl = tonumber(window)
    end
    return {0, math.max(ttl, 1)}
  end
end
for i = 1, n do
  local newCount = redis.call('INCR', KEYS[i])
  if newCount == 1 or redis.call('TTL', KEYS[i]) < 0 then
    redis.call('EXPIRE', KEYS[i], window)
  end
end
return {1, 0}
`;

// Each login attempt occupies one slot in both buckets with a unique token. A
// successful login removes only its own token, so earlier failures remain and
// a reservation that expires with its window cannot decrement a newer window.
const LOGIN_RESERVE_SCRIPT = `
local n = #KEYS
local windowMs = tonumber(ARGV[n + 1]) * 1000
local token = ARGV[n + 2]
local time = redis.call('TIME')
local now = tonumber(time[1]) * 1000 + math.floor(tonumber(time[2]) / 1000)
for i = 1, n do
  redis.call('ZREMRANGEBYSCORE', KEYS[i], '-inf', now)
  local count = redis.call('ZCARD', KEYS[i])
  if count >= tonumber(ARGV[i]) then
    local oldest = redis.call('ZRANGE', KEYS[i], 0, 0, 'WITHSCORES')
    local retryAfter = 1
    if oldest[2] then
      retryAfter = math.max(1, math.ceil((tonumber(oldest[2]) - now) / 1000))
    end
    return {0, retryAfter}
  end
end
for i = 1, n do
  redis.call('ZADD', KEYS[i], now + windowMs, token)
  redis.call('PEXPIRE', KEYS[i], windowMs)
end
return {1, 0}
`;

const LOGIN_RELEASE_SCRIPT = `
for i = 1, #KEYS do
  redis.call('ZREM', KEYS[i], ARGV[1])
end
return 1
`;

const REGISTER_WINDOW_SECONDS = 3_600;
const RESET_WINDOW_SECONDS = 3_600;
const LOGIN_WINDOW_SECONDS = 900;
const REFRESH_WINDOW_SECONDS = 60;
const ME_WINDOW_SECONDS = 60;
const NOTEBOOKS_WINDOW_SECONDS = 60;
const ENTRIES_WINDOW_SECONDS = 60;
const COUPLE_WINDOW_SECONDS = 60;
const MEDIA_INIT_WINDOW_SECONDS = 60;
const MEDIA_OPERATION_WINDOW_SECONDS = 60;

type MediaOperation = 'get' | 'download' | 'complete' | 'delete';

const MEDIA_OPERATION_LIMITS: Record<MediaOperation, number> = {
  get: 120,
  download: 120,
  complete: 60,
  delete: 60,
};

@Injectable()
export class AuthRateLimitService {
  constructor(private readonly redis: RedisService) {}

  async consumeRegister(email: string, sourceIp: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:register:email:${hmac(key, `register-email:${email}`)}`,
          limit: 5,
        },
        {
          key: `auth:register:ip:${hmac(key, `register-ip:${sourceIp}`)}`,
          limit: 20,
        },
      ],
      REGISTER_WINDOW_SECONDS,
    );
  }

  async consumeReset(email: string, sourceIp: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:reset:email:${hmac(key, `reset-email:${email}`)}`,
          limit: 5,
        },
        {
          key: `auth:reset:ip:${hmac(key, `reset-ip:${sourceIp}`)}`,
          limit: 20,
        },
      ],
      RESET_WINDOW_SECONDS,
    );
  }

  async reserveLogin(email: string, sourceIp: string): Promise<string> {
    const key = this.readRateLimitKey();
    const reservationId = randomUUID();
    const result = await this.redis.evalScript(
      LOGIN_RESERVE_SCRIPT,
      this.loginKeys(key, email, sourceIp),
      ['5', '30', String(LOGIN_WINDOW_SECONDS), reservationId],
    );
    this.assertAllowed(result);
    return reservationId;
  }

  async releaseLoginReservation(
    email: string,
    sourceIp: string,
    reservationId: string,
  ): Promise<void> {
    const key = this.readRateLimitKey();
    await this.redis.evalScript(
      LOGIN_RELEASE_SCRIPT,
      this.loginKeys(key, email, sourceIp),
      [reservationId],
    );
  }

  async consumeRefreshIp(sourceIp: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:refresh:ip:${hmac(key, `refresh-ip:${sourceIp}`)}`,
          limit: 60,
        },
      ],
      REFRESH_WINDOW_SECONDS,
    );
  }

  async consumeRefreshFamily(familyId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:refresh:family:${hmac(key, `refresh-family:${familyId}`)}`,
          limit: 10,
        },
      ],
      REFRESH_WINDOW_SECONDS,
    );
  }

  async consumeMe(userId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:me:user:${hmac(key, `me-user:${userId}`)}`,
          limit: 120,
        },
      ],
      ME_WINDOW_SECONDS,
    );
  }

  async consumeNotebooks(userId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:notebooks:user:${hmac(key, `notebooks-user:${userId}`)}`,
          limit: 120,
        },
      ],
      NOTEBOOKS_WINDOW_SECONDS,
    );
  }

  async consumeEntries(userId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:entries:user:${hmac(key, `entries-user:${userId}`)}`,
          limit: 120,
        },
      ],
      ENTRIES_WINDOW_SECONDS,
    );
  }

  async consumeCouple(userId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:couple:user:${hmac(key, `couple-user:${userId}`)}`,
          limit: 120,
        },
      ],
      COUPLE_WINDOW_SECONDS,
    );
  }

  async consumeMediaInit(userId: string): Promise<void> {
    const key = this.readRateLimitKey();
    await this.consume(
      [
        {
          key: `auth:media:init:user:${hmac(key, `media-init-user:${userId}`)}`,
          limit: 60,
        },
      ],
      MEDIA_INIT_WINDOW_SECONDS,
    );
  }

  async consumeMediaGet(userId: string): Promise<void> {
    await this.consumeMediaOperation('get', userId);
  }

  async consumeMediaDownload(userId: string): Promise<void> {
    await this.consumeMediaOperation('download', userId);
  }

  async consumeMediaComplete(userId: string): Promise<void> {
    await this.consumeMediaOperation('complete', userId);
  }

  async consumeMediaDelete(userId: string): Promise<void> {
    await this.consumeMediaOperation('delete', userId);
  }

  private consumeMediaOperation(
    operation: MediaOperation,
    userId: string,
  ): Promise<void> {
    const key = this.readRateLimitKey();
    const userKey = hmac(key, `media-${operation}-user:${userId}`);
    return this.consume(
      [
        {
          key: `auth:media:${operation}:user:${userKey}`,
          limit: MEDIA_OPERATION_LIMITS[operation],
        },
      ],
      MEDIA_OPERATION_WINDOW_SECONDS,
    );
  }

  private loginKeys(
    key: Buffer,
    email: string,
    sourceIp: string,
  ): string[] {
    return [
      `auth:login:email:${hmac(key, `login-email:${email}`)}`,
      `auth:login:ip:${hmac(key, `login-ip:${sourceIp}`)}`,
    ];
  }

  private async consume(
    buckets: Array<{ key: string; limit: number }>,
    windowSeconds: number,
  ): Promise<void> {
    const result = await this.redis.evalScript(
      CONSUME_SCRIPT,
      buckets.map((bucket) => bucket.key),
      [...buckets.map((bucket) => String(bucket.limit)), String(windowSeconds)],
    );
    this.assertAllowed(result);
  }

  private assertAllowed(result: unknown): void {
    if (!Array.isArray(result) || Number(result[0]) !== 1) {
      const retryAfter = Array.isArray(result) ? Number(result[1]) : 1;
      throw rateLimited(Number.isFinite(retryAfter) ? retryAfter : 1);
    }
  }

  private readRateLimitKey(): Buffer {
    try {
      return readBase64Key('RATE_LIMIT_HMAC_KEY_BASE64', 32);
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      throw error;
    }
  }
}

function hmac(key: Buffer, value: string): string {
  return createHmac('sha256', key).update(value, 'utf8').digest('base64url');
}
