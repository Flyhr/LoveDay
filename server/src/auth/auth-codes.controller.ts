import { Body, Controller, HttpCode, Post, Req } from '@nestjs/common';
import { AuthCodesService } from './auth-codes.service';
import { CodeRequestDto, CodeSent } from './auth-codes.dto';
import { normalizeRemoteAddress } from './ip';

interface RequestWithRemoteAddress {
  socket: {
    remoteAddress?: string;
  };
}

@Controller('auth')
export class AuthCodesController {
  constructor(private readonly authCodes: AuthCodesService) {}

  @Post('codes')
  @HttpCode(202)
  async sendCode(
    @Body() body: CodeRequestDto,
    @Req() request: RequestWithRemoteAddress,
  ): Promise<CodeSent> {
    const sourceIp = normalizeRemoteAddress(request.socket.remoteAddress);
    return this.authCodes.requestCode(body, sourceIp);
  }
}
