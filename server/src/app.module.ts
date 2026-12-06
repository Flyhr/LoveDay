import { Module } from '@nestjs/common';
import { APP_FILTER, APP_PIPE } from '@nestjs/core';
import { randomUUID } from 'node:crypto';
import { LoggerModule } from 'nestjs-pino';
import { ZodValidationPipe } from 'nestjs-zod';
import { AuthCodesController } from './auth/auth-codes.controller';
import { AuthCodesService } from './auth/auth-codes.service';
import { CodeSendReadinessService } from './auth/code-send-readiness.service';
import { RateLimitService } from './auth/rate-limit.service';
import { ApiExceptionFilter } from './common/api-exception.filter';
import { DatabaseService } from './database/database.service';
import { HealthController } from './health/health.controller';
import { ReadinessService } from './health/readiness.service';
import { RedisService } from './redis/redis.service';

@Module({
  imports: [LoggerModule.forRoot({
    pinoHttp: {
      genReqId: (_request, response) => {
        const requestId = randomUUID();
        response.setHeader('x-request-id', requestId);
        return requestId;
      },
      customProps: (request) => ({ requestId: request.id }),
      serializers: {
        req: (request) => ({ method: request.method }),
        res: (response) => ({ statusCode: response.statusCode }),
        err: () => ({}),
      },
    },
  })],
  controllers: [HealthController, AuthCodesController],
  providers: [
    ReadinessService,
    DatabaseService,
    RedisService,
    RateLimitService,
    CodeSendReadinessService,
    AuthCodesService,
    {
      provide: APP_PIPE,
      useClass: ZodValidationPipe,
    },
    {
      provide: APP_FILTER,
      useClass: ApiExceptionFilter,
    },
  ],
})
export class AppModule {}
