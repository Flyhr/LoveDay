import { Controller, Get, Req, Res } from '@nestjs/common';
import type { ServerResponse } from 'node:http';
import { ReadinessService } from './readiness.service';

interface RequestWithId {
  id: string;
  log?: {
    warn: (context: object, message: string) => void;
  };
}

@Controller('health')
export class HealthController {
  constructor(private readonly readiness: ReadinessService) {}

  @Get()
  health(): { status: 'ok' } {
    return { status: 'ok' };
  }

  @Get('ready')
  async ready(
    @Req() request: RequestWithId,
    @Res({ passthrough: true }) response: ServerResponse,
  ): Promise<
    | { status: 'ok' }
    | { code: 'SERVICE_UNAVAILABLE'; message: string; requestId: string }
  > {
    const unavailable = await this.readiness.check();
    if (unavailable.length === 0) {
      return { status: 'ok' };
    }

    request.log?.warn({ unavailable }, 'readiness check failed');
    response.statusCode = 503;
    response.setHeader('Retry-After', '1');
    return {
      code: 'SERVICE_UNAVAILABLE',
      message: '服务暂时不可用，请稍后重试',
      requestId: request.id,
    };
  }
}
