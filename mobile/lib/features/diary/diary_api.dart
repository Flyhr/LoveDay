import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../auth/auth_controller.dart';
import 'diary_models.dart';
import 'diary_requests.dart';

final personalDiaryApiProvider = Provider<PersonalDiaryApi>((ref) {
  return PersonalDiaryApi(ref.watch(sharedApiClientProvider));
});

class PersonalDiaryApi {
  PersonalDiaryApi(this._client);

  final ApiClient _client;

  Future<NotebookPage> listNotebooks({String? cursor, int limit = 100}) async {
    final json = await _client.getJson(
      'notebooks',
      queryParameters: {'cursor': ?cursor, 'limit': '$limit'},
    );
    return _parse(NotebookPage.fromJson, json);
  }

  Future<EntryPage> listEntries(EntryListQuery query) async {
    final json = await _client.getJson(
      'entries',
      queryParameters: {
        'notebookId': query.notebookId,
        'from': ?query.from?.value,
        'to': ?query.to?.value,
        'q': ?query.q,
        'cursor': ?query.cursor,
        'limit': '${query.limit}',
      },
    );
    return _parse(EntryPage.fromJson, json);
  }

  Future<OfflineEntryPage> listOfflineEntries(OfflineEntryQuery query) async {
    final json = await _client.getJson(
      'entries/offline',
      queryParameters: {
        'notebookId': query.notebookId,
        'cursor': ?query.cursor,
        'limit': '${query.limit}',
      },
    );
    return _parse(OfflineEntryPage.fromJson, json);
  }

  Future<DeletedEntryPage> listDeletedEntries(
    DeletedEntryListQuery query,
  ) async {
    final json = await _client.getJson(
      'entries/deleted',
      queryParameters: {
        'notebookId': query.notebookId,
        'cursor': ?query.cursor,
        'limit': '${query.limit}',
      },
    );
    return _parse(DeletedEntryPage.fromJson, json);
  }

  Future<Entry> getEntry(String id) async {
    final json = await _client.getJson('entries/${Uri.encodeComponent(id)}');
    return _parse(Entry.fromJson, json);
  }

  Future<Entry> createEntry({
    required EntryCreateRequest request,
    required EntryIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'entries',
      body: request.toJson(),
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(Entry.fromJson, json);
  }

  Future<Entry> updateEntry({
    required String id,
    required EntryUpdateRequest request,
    required EntryIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.putJson(
      'entries/${Uri.encodeComponent(id)}',
      body: request.toJson(),
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(Entry.fromJson, json);
  }

  Future<void> deleteEntry({
    required String id,
    required int version,
    required EntryIdempotencyKey idempotencyKey,
  }) async {
    await _client.deleteNoContent(
      'entries/${Uri.encodeComponent(id)}',
      queryParameters: {'version': '$version'},
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
  }

  Future<Entry> restoreEntry({
    required String id,
    required int version,
    required EntryIdempotencyKey idempotencyKey,
  }) async {
    final json = await _client.postJson(
      'entries/${Uri.encodeComponent(id)}/restore',
      queryParameters: {'version': '$version'},
      headers: {'Idempotency-Key': idempotencyKey.value},
    );
    return _parse(Entry.fromJson, json);
  }

  Future<Calendar> getCalendar(CalendarQuery query) async {
    final json = await _client.getJson(
      'calendar',
      queryParameters: {
        'notebookId': query.notebookId,
        'month': query.month.value,
      },
    );
    return _parse(Calendar.fromJson, json);
  }

  T _parse<T>(
    T Function(Map<String, Object?>) parser,
    Map<String, Object?> json,
  ) {
    try {
      return parser(json);
    } on FormatException {
      throw const ApiException(
        code: ApiErrorCode.invalidResponse,
        message: '服务返回异常，请稍后重试',
      );
    }
  }
}
