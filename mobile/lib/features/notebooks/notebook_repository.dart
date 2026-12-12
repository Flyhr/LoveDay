import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../diary/diary_api.dart';
import '../diary/diary_models.dart';

final notebookRepositoryProvider = Provider<NotebookRepository>((ref) {
  return NotebookRepository(ref.watch(personalDiaryApiProvider));
});

class NotebookRepository {
  NotebookRepository(this._api);

  final PersonalDiaryApi _api;

  Future<NotebookPage> listPage({String? cursor, int limit = 20}) {
    return _api.listNotebooks(cursor: cursor, limit: limit);
  }

  Future<Notebook?> findById(String id) async {
    String? cursor;
    do {
      final page = await _api.listNotebooks(cursor: cursor, limit: 100);
      for (final notebook in page.items) {
        if (notebook.id == id) {
          return notebook;
        }
      }
      cursor = page.nextCursor;
    } while (cursor != null);
    return null;
  }
}
