import { Controller, Get, Headers, Query } from '@nestjs/common';
import { Calendar, CalendarQueryDto } from './entries.dto';
import { EntriesService } from './entries.service';

@Controller('calendar')
export class CalendarController {
  constructor(private readonly entries: EntriesService) {}

  @Get()
  get(
    @Headers('authorization') authorization: string | undefined,
    @Query() query: CalendarQueryDto,
  ): Promise<Calendar> {
    return this.entries.calendar(authorization, query);
  }
}
