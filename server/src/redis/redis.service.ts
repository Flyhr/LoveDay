import { Injectable, OnModuleDestroy } from '@nestjs/common';
import { createClient, RedisClientType } from '@redis/client';
import { ApiError, serviceUnavailable } from '../common/api-error';
import { ConfigurationError } from '../common/configuration-error';
import { readRedisConfig } from '../config/env';

type RedisClient = RedisClientType<{}, {}, {}, 3, {}>;

@Injectable()
export class RedisService implements OnModuleDestroy {
  private client: RedisClient | null = null;

  async evalScript(
    script: string,
    keys: string[],
    args: string[],
  ): Promise<unknown> {
    const client = await this.getClient();
    try {
      return await client.sendCommand([
        'EVAL',
        script,
        String(keys.length),
        ...keys,
        ...args,
      ]);
    } catch (error) {
      this.client?.destroy();
      this.client = null;
      if (error instanceof ConfigurationError || error instanceof ApiError) {
        throw error;
      }
      throw serviceUnavailable();
    }
  }

  async onModuleDestroy(): Promise<void> {
    const client = this.client;
    this.client = null;
    if (client?.isOpen) {
      client.destroy();
    }
  }

  private async getClient(): Promise<RedisClient> {
    if (this.client?.isReady) {
      return this.client;
    }

    if (this.client) {
      this.client.destroy();
      this.client = null;
    }

    let client: RedisClient | null = null;
    try {
      const config = readRedisConfig();
      client = createClient({
        socket: {
          host: config.host,
          port: config.port,
          connectTimeout: 2_000,
          reconnectStrategy: false,
        },
        password: config.password,
      });
      // connect()/commands report failures; this listener prevents an unhandled error event.
      client.on('error', () => undefined);
      await client.connect();
      this.client = client;
      return client;
    } catch (error) {
      if (client?.isOpen) {
        client.destroy();
      }
      if (error instanceof ConfigurationError) {
        throw serviceUnavailable();
      }
      if (error instanceof ApiError) {
        throw error;
      }
      throw serviceUnavailable();
    }
  }
}
