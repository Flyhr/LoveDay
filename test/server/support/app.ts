import { INestApplication } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { AppModule } from '../../../server/src/app.module';
import {
  applyIntegrationEnvironment,
  IntegrationEnvironment,
} from './integration-env';

export interface TestApp {
  app: INestApplication;
  baseUrl: string;
}

export async function startTestApp(
  environment: IntegrationEnvironment,
): Promise<TestApp> {
  applyIntegrationEnvironment(environment);
  const app = await NestFactory.create(AppModule, {
    logger: false,
    bufferLogs: false,
  });
  app.setGlobalPrefix('api/v1');
  await app.listen(0, '127.0.0.1');
  return { app, baseUrl: await app.getUrl() };
}

export interface ApiResponse<T = unknown> {
  status: number;
  body: T;
}

export interface ApiRequestOptions {
  token?: string;
  idempotencyKey?: string;
  body?: unknown;
}

export async function apiRequest<T = unknown>(
  baseUrl: string,
  method: 'GET' | 'POST' | 'PUT' | 'DELETE',
  path: string,
  options: ApiRequestOptions = {},
): Promise<ApiResponse<T>> {
  const headers: Record<string, string> = {};
  if (options.body !== undefined) {
    headers['content-type'] = 'application/json';
  }
  if (options.token !== undefined) {
    headers.authorization = `Bearer ${options.token}`;
  }
  if (options.idempotencyKey !== undefined) {
    headers['idempotency-key'] = options.idempotencyKey;
  }

  const response = await fetch(`${baseUrl}/api/v1${path}`, {
    method,
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
  });
  const text = await response.text();
  return {
    status: response.status,
    body: (text.length === 0 ? null : JSON.parse(text)) as T,
  };
}
