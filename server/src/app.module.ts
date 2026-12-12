import { Module } from '@nestjs/common';
import { APP_FILTER, APP_PIPE } from '@nestjs/core';
import { JwtModule } from '@nestjs/jwt';
import { randomUUID } from 'node:crypto';
import { LoggerModule } from 'nestjs-pino';
import { ZodValidationPipe } from 'nestjs-zod';
import { AccessTokenService } from './auth/access-token.service';
import { AuthCodesController } from './auth/auth-codes.controller';
import { AuthCodesService } from './auth/auth-codes.service';
import { AuthController } from './auth/auth.controller';
import { AuthRateLimitService } from './auth/auth-rate-limit.service';
import { AuthService } from './auth/auth.service';
import { CodeSendReadinessService } from './auth/code-send-readiness.service';
import { MeController } from './auth/me.controller';
import { PasswordHasherService } from './auth/password-hasher.service';
import { RateLimitService } from './auth/rate-limit.service';
import { RegistrationReplayService } from './auth/registration-replay.service';
import { SessionService } from './auth/session.service';
import { ApiExceptionFilter } from './common/api-exception.filter';
import { CoupleController } from './couple/couple.controller';
import { CoupleIdempotencyService } from './couple/couple-idempotency.service';
import { CoupleService } from './couple/couple.service';
import { DatabaseService } from './database/database.service';
import { CalendarController } from './entries/calendar.controller';
import { EntriesController } from './entries/entries.controller';
import { EntriesService } from './entries/entries.service';
import { HealthController } from './health/health.controller';
import { ReadinessService } from './health/readiness.service';
import { MediaController } from './media/media.controller';
import { MediaService } from './media/media.service';
import { NotebooksController } from './notebooks/notebooks.controller';
import { NotebooksService } from './notebooks/notebooks.service';
import { RedisService } from './redis/redis.service';

@Module({
  imports: [
    LoggerModule.forRoot({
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
    }),
    JwtModule.register({}),
  ],
  controllers: [
    HealthController,
    AuthCodesController,
    AuthController,
    MeController,
    NotebooksController,
    CoupleController,
    EntriesController,
    CalendarController,
    MediaController,
  ],
  providers: [
    ReadinessService,
    DatabaseService,
    RedisService,
    RateLimitService,
    CodeSendReadinessService,
    AuthCodesService,
    AccessTokenService,
    SessionService,
    PasswordHasherService,
    RegistrationReplayService,
    AuthRateLimitService,
    AuthService,
    NotebooksService,
    CoupleIdempotencyService,
    CoupleService,
    EntriesService,
    MediaService,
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
