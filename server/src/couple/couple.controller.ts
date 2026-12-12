import { Body, Controller, Headers, HttpCode, Post } from '@nestjs/common';
import { parseIdempotencyKey } from '../common/idempotency-key';
import { Notebook } from '../notebooks/notebooks.dto';
import { AcceptCoupleInvitationDto, CoupleInvitation } from './couple.dto';
import { CoupleService } from './couple.service';

@Controller('couple/invitations')
export class CoupleController {
  constructor(private readonly couple: CoupleService) {}

  @Post()
  @HttpCode(201)
  create(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
  ): Promise<CoupleInvitation> {
    return this.couple.createInvitation(
      authorization,
      parseIdempotencyKey(idempotencyKey),
    );
  }

  @Post('accept')
  @HttpCode(201)
  accept(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Body() body: AcceptCoupleInvitationDto,
  ): Promise<Notebook> {
    return this.couple.acceptInvitation(
      authorization,
      body,
      parseIdempotencyKey(idempotencyKey),
    );
  }
}
