import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'diary_api.dart';
import 'diary_models.dart';
import 'diary_requests.dart';

final personalDiaryRepositoryProvider = Provider<PersonalDiaryRepository>((
  ref,
) {
  return PersonalDiaryRepository(ref.watch(personalDiaryApiProvider));
});

class PersonalNotebookUnavailable implements Exception {
  const PersonalNotebookUnavailable();

  @override
  String toString() => 'PersonalNotebookUnavailable';
}

class PersonalDiaryRepository {
  PersonalDiaryRepository(this._api);

  final PersonalDiaryApi _api;

  Future<Notebook> findActivePersonalNotebook() async {
    String? cursor;
    do {
      final page = await _api.listNotebooks(cursor: cursor);
      for (final notebook in page.items) {
        if (notebook.kind == NotebookKind.personal &&
            notebook.status == NotebookStatus.active) {
          return notebook;
        }
      }
      cursor = page.nextCursor;
    } while (cursor != null);
    throw const PersonalNotebookUnavailable();
  }

  Future<EntryPage> listEntries(EntryListQuery query) {
    return _api.listEntries(query);
  }

  Future<DeletedEntryPage> listDeletedEntries(DeletedEntryListQuery query) {
    return _api.listDeletedEntries(query);
  }

  Future<OfflineEntryPage> listOfflineEntries(OfflineEntryQuery query) {
    return _api.listOfflineEntries(query);
  }

  Future<Entry> getEntry(String id) {
    return _api.getEntry(id);
  }

  Future<Entry> createEntry({
    required EntryCreateRequest request,
    required EntryIdempotencyKey idempotencyKey,
  }) {
    return _api.createEntry(request: request, idempotencyKey: idempotencyKey);
  }

  Future<Entry> updateEntry({
    required String id,
    required EntryUpdateRequest request,
    required EntryIdempotencyKey idempotencyKey,
  }) {
    return _api.updateEntry(
      id: id,
      request: request,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<void> deleteEntry({
    required String id,
    required int version,
    required EntryIdempotencyKey idempotencyKey,
  }) {
    return _api.deleteEntry(
      id: id,
      version: version,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<Entry> restoreEntry({
    required String id,
    required int version,
    required EntryIdempotencyKey idempotencyKey,
  }) {
    return _api.restoreEntry(
      id: id,
      version: version,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<Calendar> getCalendar(CalendarQuery query) {
    return _api.getCalendar(query);
  }
}
