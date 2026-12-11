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

class OfflineEntryQuery {
  OfflineEntryQuery({required this.notebookId, this.cursor, this.limit = 25}) {
    if (limit < 1 || limit > 50) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 50.');
    }
  }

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

/// 生成不带填充的 base64url 随机 token（幂等键、草稿文件/密钥标识共用）。
String newOpaqueToken(int byteCount) {
  final random = Random.secure();
  final bytes = List<int>.generate(byteCount, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

class EntryIdempotencyKey {
  const EntryIdempotencyKey._(this.value);

  factory EntryIdempotencyKey.generate() {
    return EntryIdempotencyKey._(newOpaqueToken(24));
  }

  factory EntryIdempotencyKey.fromValue(String value) {
    if (value.length < 16 || value.length > 128) {
      throw const FormatException('Invalid idempotency key.');
    }
    return EntryIdempotencyKey._(value);
  }

  final String value;
}
