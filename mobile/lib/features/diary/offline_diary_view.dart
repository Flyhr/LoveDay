import '../drafts/draft_store.dart';
import 'diary_models.dart';

/// 本地时间线/日历的一项；[draftId] 非空表示这是尚未写入服务器的本地新建。
class LocalEntryListItem {
  const LocalEntryListItem({required this.entry, this.pending, this.draftId});

  final EntrySummary entry;
  final PendingSyncItem? pending;
  final String? draftId;
}

/// 离线详情；草稿内容覆盖缓存快照。
class LocalEntryDetail {
  const LocalEntryDetail({
    required this.entry,
    required this.hasDraft,
    this.pending,
  });

  final Entry entry;
  final bool hasDraft;
  final PendingSyncItem? pending;
}

/// 读取整本缓存并按记录日期、ID 倒序叠加本地草稿。
Future<List<LocalEntryListItem>> loadLocalEntryList(
  DraftStore store, {
  required String notebookId,
  IsoDate? date,
}) async {
  final cached = await store.listCachedEntries(
    notebookId: notebookId,
    date: date,
  );
  final drafts = await store.listDrafts();
  final pendingItems = await store.listPendingSyncItems();

  final pendingByDraft = <String, List<PendingSyncItem>>{};
  for (final item in pendingItems) {
    (pendingByDraft[item.draftId] ??= <PendingSyncItem>[]).add(item);
  }

  final draftByEntryId = <String, Draft>{};
  final newDrafts = <Draft>[];
  for (final draft in drafts) {
    if (draft.notebookId != notebookId) {
      continue;
    }
    final entryId = draft.entryId;
    if (entryId != null) {
      draftByEntryId[entryId] = draft;
    } else if (date == null || draft.recordDate == date.value) {
      newDrafts.add(draft);
    }
  }

  final items = <LocalEntryListItem>[];
  final coveredEntryIds = <String>{};
  for (final entry in cached) {
    final draft = draftByEntryId[entry.id];
    final recordDate = draft?.recordDate ?? entry.recordDate;
    if (draft != null) {
      coveredEntryIds.add(entry.id);
    }
    if (date != null && recordDate != date.value) {
      continue;
    }
    final pending = draft == null
        ? null
        : pendingItemForDraftDisplay(
            pendingByDraft[draft.id] ?? const <PendingSyncItem>[],
          );
    items.add(
      LocalEntryListItem(
        entry: EntrySummary(
          authorDisplayName: null,
          id: entry.id,
          recordDate: IsoDate.parse(recordDate),
          title: draft?.title ?? entry.title,
          bodyPreview: localBodyPreview(draft?.body ?? entry.body),
          version: draft?.baseVersion ?? entry.version,
        ),
        pending: pending,
      ),
    );
  }

  for (final draft in draftByEntryId.values) {
    final entryId = draft.entryId;
    if (entryId == null || coveredEntryIds.contains(entryId)) {
      continue;
    }
    if (date != null && draft.recordDate != date.value) {
      continue;
    }
    items.add(
      LocalEntryListItem(
        entry: EntrySummary(
          authorDisplayName: null,
          id: entryId,
          recordDate: IsoDate.parse(draft.recordDate),
          title: draft.title,
          bodyPreview: localBodyPreview(draft.body),
          version: draft.baseVersion ?? 1,
        ),
        pending: pendingItemForDraftDisplay(
          pendingByDraft[draft.id] ?? const <PendingSyncItem>[],
        ),
      ),
    );
  }

  for (final draft in newDrafts) {
    items.add(
      LocalEntryListItem(
        entry: EntrySummary(
          authorDisplayName: null,
          id: draft.id,
          recordDate: IsoDate.parse(draft.recordDate),
          title: draft.title,
          bodyPreview: localBodyPreview(draft.body),
          version: draft.baseVersion ?? 1,
        ),
        pending: pendingItemForDraftDisplay(
          pendingByDraft[draft.id] ?? const <PendingSyncItem>[],
        ),
        draftId: draft.id,
      ),
    );
  }

  items.sort(_compareItems);
  return items;
}

Future<LocalEntryDetail?> loadLocalEntryDetail(
  DraftStore store,
  String entryId,
) async {
  final cached = await store.findCachedEntry(entryId);
  final draft = await store.findDraftForEntry(entryId);
  if (cached == null && draft == null) {
    return null;
  }
  final pending = draft == null
      ? null
      : await store.findLatestPendingItemForDraft(draft.id);
  if (draft != null) {
    return LocalEntryDetail(
      entry: Entry(
        notebookId: draft.notebookId,
        isAuthor: cached?.isAuthor ?? true,
        authorDisplayName: null,
        id: entryId,
        recordDate: IsoDate.parse(draft.recordDate),
        title: draft.title,
        body: draft.body,
        version: draft.baseVersion ?? cached?.version ?? 1,
        createdAt: cached?.createdAt ?? draft.createdAt,
        updatedAt: cached?.updatedAt ?? draft.updatedAt,
      ),
      hasDraft: true,
      pending: pending,
    );
  }
  final snapshot = cached!;
  return LocalEntryDetail(
    entry: Entry(
      notebookId: snapshot.notebookId,
      isAuthor: snapshot.isAuthor,
      authorDisplayName: null,
      id: snapshot.id,
      recordDate: IsoDate.parse(snapshot.recordDate),
      title: snapshot.title,
      body: snapshot.body,
      version: snapshot.version,
      createdAt: snapshot.createdAt,
      updatedAt: snapshot.updatedAt,
    ),
    hasDraft: false,
  );
}

Future<Map<IsoDate, int>> loadLocalCalendarCounts(
  DraftStore store, {
  required String notebookId,
  required IsoMonth month,
}) async {
  final items = await loadLocalEntryList(store, notebookId: notebookId);
  final counts = <IsoDate, int>{};
  for (final item in items) {
    final date = item.entry.recordDate;
    if (date.year != month.year || date.month != month.month) {
      continue;
    }
    counts[date] = (counts[date] ?? 0) + 1;
  }
  return counts;
}

String localBodyPreview(String body) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length <= 200) {
    return text;
  }
  return text.substring(0, 200);
}

int _compareItems(LocalEntryListItem a, LocalEntryListItem b) {
  final byDate = b.entry.recordDate.value.compareTo(a.entry.recordDate.value);
  if (byDate != 0) {
    return byDate;
  }
  return b.entry.id.compareTo(a.entry.id);
}
