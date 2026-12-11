import {
  Body,
  Controller,
  Delete,
  Get,
  Headers,
  HttpCode,
  Param,
  Post,
  Put,
  Query,
} from '@nestjs/common';
import {
  CreateEntryDto,
  DeletedEntryPage,
  Entry,
  EntryIdParamDto,
  EntryPage,
  EntryVersionQueryDto,
  ListDeletedEntriesQueryDto,
  ListEntriesQueryDto,
  ListOfflineEntriesQueryDto,
  OfflineEntryPage,
  parseEntryIdempotencyKey,
  UpdateEntryDto,
} from './entries.dto';
import { EntriesService } from './entries.service';

@Controller('entries')
export class EntriesController {
  constructor(private readonly entries: EntriesService) {}

  @Get()
  list(
    @Headers('authorization') authorization: string | undefined,
    @Query() query: ListEntriesQueryDto,
  ): Promise<EntryPage> {
    return this.entries.list(authorization, query);
  }

  @Get('deleted')
  listDeleted(
    @Headers('authorization') authorization: string | undefined,
    @Query() query: ListDeletedEntriesQueryDto,
  ): Promise<DeletedEntryPage> {
    return this.entries.listDeleted(authorization, query);
  }

  @Get('offline')
  listOffline(
    @Headers('authorization') authorization: string | undefined,
    @Query() query: ListOfflineEntriesQueryDto,
  ): Promise<OfflineEntryPage> {
    return this.entries.listOffline(authorization, query);
  }

  @Get(':id')
  get(
    @Headers('authorization') authorization: string | undefined,
    @Param() params: EntryIdParamDto,
  ): Promise<Entry> {
    return this.entries.get(authorization, params.id);
  }

  @Post()
  @HttpCode(201)
  create(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Body() body: CreateEntryDto,
  ): Promise<Entry> {
    return this.entries.create(
      authorization,
      body,
      parseEntryIdempotencyKey(idempotencyKey),
    );
  }

  @Put(':id')
  update(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: EntryIdParamDto,
    @Body() body: UpdateEntryDto,
  ): Promise<Entry> {
    return this.entries.update(
      authorization,
      params.id,
      body,
      parseEntryIdempotencyKey(idempotencyKey),
    );
  }

  @Delete(':id')
  @HttpCode(204)
  async delete(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: EntryIdParamDto,
    @Query() query: EntryVersionQueryDto,
  ): Promise<void> {
    await this.entries.delete(
      authorization,
      params.id,
      query.version,
      parseEntryIdempotencyKey(idempotencyKey),
    );
  }

  @Post(':id/restore')
  @HttpCode(200)
  restore(
    @Headers('authorization') authorization: string | undefined,
    @Headers('idempotency-key') idempotencyKey: string | undefined,
    @Param() params: EntryIdParamDto,
    @Query() query: EntryVersionQueryDto,
  ): Promise<Entry> {
    return this.entries.restore(
      authorization,
      params.id,
      query.version,
      parseEntryIdempotencyKey(idempotencyKey),
    );
  }
}
