import {
  Body,
  Controller,
  Headers,
  HttpCode,
  Post,
  Req,
} from '@nestjs/common';
import {
  LoginDto,
  parseRegistrationIdempotencyKey,
  RefreshDto,
  RegisterDto,
  ResetPasswordDto,
  TokenPair,
} from './auth.dto';
import { AuthService } from './auth.service';
import { RequestWithRemoteAddress, sourceIpOf } from './ip';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Post('register')
  @HttpCode(201)
  register(
    @Body() body: RegisterDto,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Req() request: RequestWithRemoteAddress,
  ): Promise<TokenPair> {
    const key = parseRegistrationIdempotencyKey(idempotencyKey);
    return this.auth.register(body, key, sourceIpOf(request));
  }

  @Post('login')
  @HttpCode(200)
  login(
    @Body() body: LoginDto,
    @Req() request: RequestWithRemoteAddress,
  ): Promise<TokenPair> {
    return this.auth.login(body, sourceIpOf(request));
  }

  @Post('refresh')
  @HttpCode(200)
  refresh(
    @Body() body: RefreshDto,
    @Req() request: RequestWithRemoteAddress,
  ): Promise<TokenPair> {
    return this.auth.refresh(body, sourceIpOf(request));
  }

  @Post('logout')
  @HttpCode(204)
  async logout(
    @Headers('authorization') authorization: string | undefined,
  ): Promise<void> {
    await this.auth.logout(authorization);
  }

  @Post('password/reset')
  @HttpCode(204)
  async resetPassword(
    @Body() body: ResetPasswordDto,
    @Req() request: RequestWithRemoteAddress,
  ): Promise<void> {
    await this.auth.resetPassword(body, sourceIpOf(request));
  }
}
