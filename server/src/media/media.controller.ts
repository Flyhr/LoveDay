import { Body, Controller, Headers, HttpCode, Post } from '@nestjs/common';
import { MediaInitDto, parseMediaIdempotencyKey } from './media.dto';
import { MediaService } from './media.service';

@Controller('media')
export class MediaController {
  constructor(private readonly media: MediaService) {}

  @Post()
  @HttpCode(201)
  init(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Body() body: MediaInitDto,
  ) {
    return this.media.init(
      authorization,
      body,
      parseMediaIdempotencyKey(idempotencyKey),
    );
  }
}
