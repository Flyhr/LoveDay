class IsoDate {
  IsoDate._(this.value);

  factory IsoDate.parse(String value) {
    final match = _pattern.firstMatch(value);
    if (match == null) {
      throw const FormatException('Invalid date.');
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (year < 1) {
      throw const FormatException('Invalid date.');
    }
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Invalid date.');
    }
    return IsoDate._(value);
  }

  static final RegExp _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  final String value;

  int get year => int.parse(value.substring(0, 4));

  int get month => int.parse(value.substring(5, 7));

  int get day => int.parse(value.substring(8, 10));

  @override
  bool operator ==(Object other) => other is IsoDate && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

class IsoMonth {
  IsoMonth._(this.value);

  factory IsoMonth.parse(String value) {
    final match = _pattern.firstMatch(value);
    if (match == null) {
      throw const FormatException('Invalid month.');
    }
    if (int.parse(match.group(1)!) < 1) {
      throw const FormatException('Invalid month.');
    }
    return IsoMonth._(value);
  }

  static final RegExp _pattern = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$');

  final String value;

  int get year => int.parse(value.substring(0, 4));

  int get month => int.parse(value.substring(5, 7));

  @override
  bool operator ==(Object other) => other is IsoMonth && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

enum NotebookKind {
  personal('PERSONAL'),
  couple('COUPLE');

  const NotebookKind(this.wireValue);

  final String wireValue;

  static NotebookKind fromWire(String value) {
    return switch (value) {
      'PERSONAL' => NotebookKind.personal,
      'COUPLE' => NotebookKind.couple,
      _ => throw const FormatException('Invalid notebook kind.'),
    };
  }
}

enum NotebookStatus {
  active('ACTIVE'),
  archived('ARCHIVED');

  const NotebookStatus(this.wireValue);

  final String wireValue;

  static NotebookStatus fromWire(String value) {
    return switch (value) {
      'ACTIVE' => NotebookStatus.active,
      'ARCHIVED' => NotebookStatus.archived,
      _ => throw const FormatException('Invalid notebook status.'),
    };
  }
}

class Notebook {
  const Notebook({
    required this.id,
    required this.kind,
    required this.status,
    this.version = 1,
    this.archivedAt,
  });

  factory Notebook.fromJson(Map<String, Object?> json) {
    final version = _requiredInt(json, 'version');
    if (version < 1) {
      throw const FormatException('Invalid notebook version.');
    }
    // createdAt 仅校验，客户端暂不消费。
    _requiredDateTime(json, 'createdAt');
    return Notebook(
      id: _requiredNonEmptyString(json, 'id'),
      kind: NotebookKind.fromWire(_requiredString(json, 'kind')),
      status: NotebookStatus.fromWire(_requiredString(json, 'status')),
      version: version,
      archivedAt: _optionalDateTime(json, 'archivedAt'),
    );
  }

  final String id;
  final NotebookKind kind;
  final NotebookStatus status;
  final int version;
  final DateTime? archivedAt;
}

class NotebookPage {
  const NotebookPage({required this.items, required this.nextCursor});

  factory NotebookPage.fromJson(Map<String, Object?> json) {
    return NotebookPage(
      items: _parseList(json['items'], Notebook.fromJson),
      nextCursor: _optionalString(json, 'nextCursor'),
    );
  }

  final List<Notebook> items;
  final String? nextCursor;
}

class EntrySummary {
  const EntrySummary({
    required this.authorDisplayName,
    required this.id,
    required this.recordDate,
    required this.title,
    required this.bodyPreview,
    required this.version,
    this.notebookId = '',
    this.isAuthor = true,
  });

  factory EntrySummary.fromJson(Map<String, Object?> json) {
    _requireEmptyMedia(json);
    final version = _requiredInt(json, 'version');
    if (version < 1) {
      throw const FormatException('Invalid entry version.');
    }
    // createdAt/updatedAt 仅校验，客户端暂不消费。
    _requiredDateTime(json, 'createdAt');
    _requiredDateTime(json, 'updatedAt');
    return EntrySummary(
      authorDisplayName: _optionalString(json, 'authorDisplayName'),
      id: _requiredNonEmptyString(json, 'id'),
      notebookId: _requiredNonEmptyString(json, 'notebookId'),
      isAuthor: _requiredBool(json, 'isAuthor'),
      recordDate: _requiredDate(json, 'recordDate'),
      title: _requiredString(json, 'title'),
      bodyPreview: _requiredString(json, 'bodyPreview'),
      version: version,
    );
  }

  final String? authorDisplayName;
  final String id;
  final IsoDate recordDate;
  final String title;
  final String bodyPreview;
  final int version;
  final String notebookId;
  final bool isAuthor;
}

class DeletedEntrySummary extends EntrySummary {
  const DeletedEntrySummary({
    required super.authorDisplayName,
    required super.id,
    required super.recordDate,
    required super.title,
    required super.bodyPreview,
    required super.version,
    required this.purgeAfter,
    super.notebookId,
    super.isAuthor,
  });

  factory DeletedEntrySummary.fromJson(Map<String, Object?> json) {
    // deletedAt 仅校验，「剩余天数」由 purgeAfter 计算。
    final summary = EntrySummary.fromJson(json);
    _requiredDateTime(json, 'deletedAt');
    return DeletedEntrySummary(
      authorDisplayName: summary.authorDisplayName,
      id: summary.id,
      recordDate: summary.recordDate,
      title: summary.title,
      bodyPreview: summary.bodyPreview,
      version: summary.version,
      purgeAfter: _requiredDateTime(json, 'purgeAfter'),
      notebookId: summary.notebookId,
      isAuthor: summary.isAuthor,
    );
  }

  final DateTime purgeAfter;
}

class EntryPage {
  const EntryPage({required this.items, required this.nextCursor});

  factory EntryPage.fromJson(Map<String, Object?> json) {
    return EntryPage(
      items: _parseList(json['items'], EntrySummary.fromJson),
      nextCursor: _optionalString(json, 'nextCursor'),
    );
  }

  final List<EntrySummary> items;
  final String? nextCursor;
}

class DeletedEntryPage {
  const DeletedEntryPage({required this.items, required this.nextCursor});

  factory DeletedEntryPage.fromJson(Map<String, Object?> json) {
    return DeletedEntryPage(
      items: _parseList(json['items'], DeletedEntrySummary.fromJson),
      nextCursor: _optionalString(json, 'nextCursor'),
    );
  }

  final List<DeletedEntrySummary> items;
  final String? nextCursor;
}

class OfflineEntry {
  const OfflineEntry({
    required this.id,
    required this.notebookId,
    required this.recordDate,
    required this.title,
    required this.body,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.isAuthor,
  });

  factory OfflineEntry.fromJson(Map<String, Object?> json) {
    final version = _requiredInt(json, 'version');
    if (version < 1) {
      throw const FormatException('Invalid entry version.');
    }
    return OfflineEntry(
      id: _requiredNonEmptyString(json, 'id'),
      notebookId: _requiredNonEmptyString(json, 'notebookId'),
      recordDate: _requiredDate(json, 'recordDate'),
      title: _requiredString(json, 'title'),
      body: _requiredString(json, 'body'),
      version: version,
      createdAt: _requiredDateTime(json, 'createdAt'),
      updatedAt: _requiredDateTime(json, 'updatedAt'),
      isAuthor: _requiredBool(json, 'isAuthor'),
    );
  }

  final String id;
  final String notebookId;
  final IsoDate recordDate;
  final String title;
  final String body;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isAuthor;
}

class OfflineEntryPage {
  const OfflineEntryPage({required this.items, required this.nextCursor});

  factory OfflineEntryPage.fromJson(Map<String, Object?> json) {
    return OfflineEntryPage(
      items: _parseList(json['items'], OfflineEntry.fromJson),
      nextCursor: _optionalString(json, 'nextCursor'),
    );
  }

  final List<OfflineEntry> items;
  final String? nextCursor;
}

class Entry {
  const Entry({
    required this.notebookId,
    required this.isAuthor,
    required this.authorDisplayName,
    required this.id,
    required this.recordDate,
    required this.title,
    required this.body,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Entry.fromJson(Map<String, Object?> json) {
    _requireEmptyMedia(json);
    final version = _requiredInt(json, 'version');
    if (version < 1) {
      throw const FormatException('Invalid entry version.');
    }
    return Entry(
      notebookId: _requiredNonEmptyString(json, 'notebookId'),
      isAuthor: _requiredBool(json, 'isAuthor'),
      authorDisplayName: _optionalString(json, 'authorDisplayName'),
      id: _requiredNonEmptyString(json, 'id'),
      recordDate: _requiredDate(json, 'recordDate'),
      title: _requiredString(json, 'title'),
      body: _requiredString(json, 'body'),
      version: version,
      createdAt: _requiredDateTime(json, 'createdAt'),
      updatedAt: _requiredDateTime(json, 'updatedAt'),
    );
  }

  final String notebookId;
  final bool isAuthor;
  final String? authorDisplayName;
  final String id;
  final IsoDate recordDate;
  final String title;
  final String body;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class CalendarDay {
  const CalendarDay({required this.date, required this.count});

  factory CalendarDay.fromJson(Map<String, Object?> json) {
    final count = _requiredInt(json, 'count');
    if (count < 1) {
      throw const FormatException('Invalid calendar count.');
    }
    return CalendarDay(date: _requiredDate(json, 'date'), count: count);
  }

  final IsoDate date;
  final int count;
}

class Calendar {
  const Calendar({required this.month, required this.days});

  factory Calendar.fromJson(Map<String, Object?> json) {
    return Calendar(
      month: _requiredMonth(json, 'month'),
      days: _parseList(json['days'], CalendarDay.fromJson),
    );
  }

  final IsoMonth month;
  final List<CalendarDay> days;
}

Map<String, Object?> _asObject(Object? value) {
  if (value is! Map) {
    throw const FormatException('Invalid object.');
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) {
      throw const FormatException('Invalid object key.');
    }
    result[key] = entry.value;
  }
  return result;
}

List<T> _parseList<T>(Object? value, T Function(Map<String, Object?>) parse) {
  if (value is! List) {
    throw const FormatException('Invalid list.');
  }
  return [for (final item in value) parse(_asObject(item))];
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String _requiredNonEmptyString(Map<String, Object?> json, String key) {
  final value = _requiredString(json, key);
  if (value.isEmpty) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

int _requiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

bool _requiredBool(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! bool) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

DateTime _requiredDateTime(Map<String, Object?> json, String key) {
  final value = _requiredString(json, key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw FormatException('Invalid $key.');
  }
  return parsed.toUtc();
}

DateTime? _optionalDateTime(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw FormatException('Invalid $key.');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw FormatException('Invalid $key.');
  }
  return parsed.toUtc();
}

IsoDate _requiredDate(Map<String, Object?> json, String key) {
  return IsoDate.parse(_requiredString(json, key));
}

IsoMonth _requiredMonth(Map<String, Object?> json, String key) {
  return IsoMonth.parse(_requiredString(json, key));
}

void _requireEmptyMedia(Map<String, Object?> json) {
  final media = json['media'];
  if (media is! List || media.isNotEmpty) {
    throw const FormatException('Invalid media.');
  }
}
