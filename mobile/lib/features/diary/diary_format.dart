import 'diary_models.dart';

const _weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _twoDigits(int value) => value.toString().padLeft(2, '0');

IsoDate todayIsoDate() {
  final now = DateTime.now();
  return IsoDate.parse(
    '${now.year}-${_twoDigits(now.month)}-${_twoDigits(now.day)}',
  );
}

IsoMonth currentIsoMonth() {
  final now = DateTime.now();
  return IsoMonth.parse('${now.year}-${_twoDigits(now.month)}');
}

IsoDate isoDateFromParts(int year, int month, int day) {
  return IsoDate.parse('$year-${_twoDigits(month)}-${_twoDigits(day)}');
}

IsoMonth isoMonthFromParts(int year, int month) {
  return IsoMonth.parse('$year-${_twoDigits(month)}');
}

IsoDate? tryParseIsoDate(String? value) {
  if (value == null) {
    return null;
  }
  try {
    return IsoDate.parse(value);
  } on FormatException {
    return null;
  }
}

IsoMonth shiftIsoMonth(IsoMonth month, int offset) {
  final shifted = DateTime.utc(month.year, month.month + offset, 1);
  if (shifted.year < 1) {
    return month;
  }
  return isoMonthFromParts(shifted.year, shifted.month);
}

int daysInIsoMonth(IsoMonth month) {
  return DateTime.utc(month.year, month.month + 1, 0).day;
}

int firstWeekdayOfIsoMonth(IsoMonth month) {
  return DateTime.utc(month.year, month.month, 1).weekday;
}

String weekdayLabel(IsoDate date) {
  final weekday = DateTime.utc(date.year, date.month, date.day).weekday;
  return _weekdayLabels[weekday - 1];
}

String formatChineseDate(
  IsoDate date, {
  bool includeYear = true,
  bool includeWeekday = true,
}) {
  final buffer = StringBuffer();
  if (includeYear) {
    buffer.write('${date.year}年');
  }
  buffer.write('${date.month}月${date.day}日');
  if (includeWeekday) {
    buffer.write(' ${weekdayLabel(date)}');
  }
  return buffer.toString();
}

String formatChineseMonth(IsoMonth month) {
  return '${month.year}年${month.month}月';
}

String formatEntryAuthor({required bool isAuthor, String? authorDisplayName}) {
  if (isAuthor) {
    return '我';
  }
  final name = authorDisplayName?.trim();
  if (name == null || name.isEmpty) {
    return '对方';
  }
  return name;
}

String formatRemainingDays(DateTime purgeAfter, {DateTime? now}) {
  final remaining = purgeAfter.toUtc().difference(
    (now ?? DateTime.now()).toUtc(),
  );
  if (remaining <= Duration.zero) {
    return '可恢复期限已过';
  }
  if (remaining.inHours < 24) {
    return '剩余不足 1 天';
  }
  final days = (remaining.inSeconds / Duration.secondsPerDay).ceil();
  return '剩余 $days 天';
}
