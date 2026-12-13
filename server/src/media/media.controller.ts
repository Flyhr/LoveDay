import {
  Body,
  Controller,
  Delete,
  Get,
  Header,
  Headers,
  HttpCode,
  Param,
  Post,
  Query,
} from '@nestjs/common';
import {
  Media,
  MediaIdParamDto,
  MediaInitDto,
  MediaVersionQueryDto,
  parseMediaIdempotencyKey,
} from './media.dto';
import { MediaService } from './media.service';

@Controller('media')
export class MediaController {
  constructor(private readonly media: MediaService) {}

  @Get(':id')
  @Header('Cache-Control', 'no-store')
  get(
    @Headers('authorization') authorization: string | undefined,
    @Param() params: MediaIdParamDto,
  ): Promise<Media> {
    return this.media.get(authorization, params.id);
  }

  @Get(':id/download')
  @Header('Cache-Control', 'no-store')
  download(
    @Headers('authorization') authorization: string | undefined,
    @Param() params: MediaIdParamDto,
  ) {
    return this.media.download(authorization, params.id);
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

  @Post(':id/complete')
  @HttpCode(202)
  complete(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: MediaIdParamDto,
    @Query() query: MediaVersionQueryDto,
  ): Promise<Media> {
    return this.media.complete(
      authorization,
      params.id,
      query.version,
      parseMediaIdempotencyKey(idempotencyKey),
    );
  }

  @Delete(':id')
  @HttpCode(202)
  delete(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: MediaIdParamDto,
    @Query() query: MediaVersionQueryDto,
  ): Promise<Media> {
    return this.media.delete(
      authorization,
      params.id,
      query.version,
      parseMediaIdempotencyKey(idempotencyKey),
    );
  }
}
