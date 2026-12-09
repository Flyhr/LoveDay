import 'dart:convert';
import 'dart:math';

import 'diary_models.dart';

class EntryListQuery {
  const EntryListQuery({
    required this.notebookId,
    this.from,
    this.to,
    this.q,
    this.cursor,
    this.limit = 20,
  });

  final String notebookId;
  final IsoDate? from;
  final IsoDate? to;
  final String? q;
  final String? cursor;
  final int limit;
}

class DeletedEntryListQuery {
  const DeletedEntryListQuery({
    required this.notebookId,
    this.cursor,
    this.limit = 20,
  });

  final String notebookId;
  final String? cursor;
  final int limit;
}

class CalendarQuery {
  const CalendarQuery({required this.notebookId, required this.month});

  final String notebookId;
  final IsoMonth month;
}

class EntryCreateRequest {
  const EntryCreateRequest({
    required this.notebookId,
    required this.recordDate,
    required this.title,
    required this.body,
  });

  final String notebookId;
  final IsoDate recordDate;
  final String title;
  final String body;

  Map<String, Object?> toJson() {
    return {
      'notebookId': notebookId,
      'recordDate': recordDate.value,
      'title': title,
      'body': body,
      'mediaIds': const <String>[],
    };
  }
}

class EntryUpdateRequest {
  const EntryUpdateRequest({
    required this.recordDate,
    required this.title,
    required this.body,
    required this.version,
  });

  final IsoDate recordDate;
  final String title;
  final String body;
  final int version;

  Map<String, Object?> toJson() {
    return {
      'recordDate': recordDate.value,
      'title': title,
      'body': body,
      'mediaIds': const <String>[],
      'version': version,
    };
  }
}

class EntryIdempotencyKey {
  const EntryIdempotencyKey._(this.value);

  factory EntryIdempotencyKey.generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return EntryIdempotencyKey._(base64Url.encode(bytes).replaceAll('=', ''));
  }

  final String value;
}
