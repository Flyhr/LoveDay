import {
  Body,
  Controller,
  Get,
  Headers,
  HttpCode,
  Param,
  Post,
} from '@nestjs/common';
import {
  Media,
  MediaIdParamDto,
  MediaInitDto,
  parseMediaIdempotencyKey,
} from './media.dto';
import { MediaService } from './media.service';

@Controller('media')
export class MediaController {
  constructor(private readonly media: MediaService) {}

  @Get(':id')
  get(
    @Headers('authorization') authorization: string | undefined,
    @Param() params: MediaIdParamDto,
  ): Promise<Media> {
    return this.media.get(authorization, params.id);
  }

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
