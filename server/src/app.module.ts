import { Module } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { LoggerModule } from 'nestjs-pino';
import { HealthController } from './health/health.controller';
import { ReadinessService } from './health/readiness.service';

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
  controllers: [HealthController],
  providers: [ReadinessService],
})
export class AppModule {}
