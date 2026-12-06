import { Controller, Get, Headers } from '@nestjs/common';
import { UserProfile } from './auth.dto';
import { AuthService } from './auth.service';

@Controller('me')
export class MeController {
  constructor(private readonly auth: AuthService) {}

  @Get()
  getMe(
    @Headers('authorization') authorization: string | undefined,
  ): Promise<UserProfile> {
    return this.auth.getMe(authorization);
  }
}
