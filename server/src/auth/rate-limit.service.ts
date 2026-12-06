import { createHmac } from 'node:crypto';
import { Injectable } from '@nestjs/common';
import { rateLimited, serviceUnavailable } from '../common/api-error';
import { ConfigurationError } from '../common/configuration-error';
import { readBase64Key } from '../common/keys';
import { RedisService } from '../redis/redis.service';

const COOLDOWN_SECONDS = 60;
const EMAIL_LIMIT = 5;
const IP_LIMIT = 10;
const WINDOW_SECONDS = 3_600;

const RATE_LIMIT_SCRIPT = `
local cooldownTtl = redis.call('PTTL', KEYS[1])
if cooldownTtl > 0 then
  return {0, math.ceil(cooldownTtl / 1000)}
end

local emailCount = tonumber(redis.call('GET', KEYS[2]) or '0')
local emailTtl = redis.call('TTL', KEYS[2])
if emailCount >= tonumber(ARGV[2]) then
  if emailTtl < 1 then
    redis.call('EXPIRE', KEYS[2], ARGV[4])
    emailTtl = tonumber(ARGV[4])
  end
  return {0, emailTtl}
end

local ipCount = tonumber(redis.call('GET', KEYS[3]) or '0')
local ipTtl = redis.call('TTL', KEYS[3])
if ipCount >= tonumber(ARGV[3]) then
  if ipTtl < 1 then
    redis.call('EXPIRE', KEYS[3], ARGV[4])
    ipTtl = tonumber(ARGV[4])
  end
  return {0, ipTtl}
end

redis.call('SET', KEYS[1], '1', 'EX', ARGV[1])
local newEmailCount = redis.call('INCR', KEYS[2])
if newEmailCount == 1 or emailTtl < 0 then
  redis.call('EXPIRE', KEYS[2], ARGV[4])
end

local newIpCount = redis.call('INCR', KEYS[3])
if newIpCount == 1 or ipTtl < 0 then
  redis.call('EXPIRE', KEYS[3], ARGV[4])
end

return {1, 0}
`;

@Injectable()
export class RateLimitService {
  constructor(private readonly redis: RedisService) {}

  async consume(
    emailNormalized: string,
    purpose: 'REGISTER' | 'RESET_PASSWORD',
    sourceIp: string,
  ): Promise<void> {
    let rateLimitKey: Buffer;
    try {
      rateLimitKey = readBase64Key('RATE_LIMIT_HMAC_KEY_BASE64', 32);
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      throw error;
    }

    const emailHash = hmac(rateLimitKey, `email:${emailNormalized}`);
    const emailPurposeHash = hmac(
      rateLimitKey,
      `email-purpose:${emailNormalized}:${purpose}`,
    );
    const ipHash = hmac(rateLimitKey, `ip:${sourceIp}`);

    let result: unknown;
    try {
      result = await this.redis.evalScript(
        RATE_LIMIT_SCRIPT,
        [
          `auth:code:cooldown:${emailPurposeHash}`,
          `auth:code:email:${emailHash}`,
          `auth:code:ip:${ipHash}`,
        ],
        [
          String(COOLDOWN_SECONDS),
          String(EMAIL_LIMIT),
          String(IP_LIMIT),
          String(WINDOW_SECONDS),
        ],
      );
    } catch (error) {
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      throw error;
    }

    if (!Array.isArray(result) || Number(result[0]) !== 1) {
      const retryAfter = Array.isArray(result) ? Number(result[1]) : 1;
      throw rateLimited(Number.isFinite(retryAfter) ? retryAfter : 1);
    }
  }
}

function hmac(key: Buffer, value: string): string {
  return createHmac('sha256', key).update(value, 'utf8').digest('base64url');
}
