import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';

import '../diary/diary_models.dart';
import '../diary/diary_requests.dart';
import 'draft_database.dart';
import 'draft_models.dart';

export 'draft_database.dart'
    show
        CachedEntry,
        Draft,
        PendingSyncItem,
        DraftSyncOperation,
        DraftSyncStatus;

DatabaseSetup draftEncryptionSetup(String passphrase) {
  if (!draftKeyPattern.hasMatch(passphrase)) {
    throw const DraftStoreException(DraftStoreFailure.keyStorage);
  }
  final escaped = passphrase.replaceAll("'", "''");
  return (database) {
    try {
      final cipher = database.select('PRAGMA cipher');
      final cipherValue = cipher.isEmpty || cipher.first.values.isEmpty
          ? null
          : cipher.first.values.first;
      // SQLite3MC 2.7.1 does not expose cipher_version; PRAGMA cipher is the
      // library probe, and the post-key check and header assertions still fail
      // closed on a non-encrypting library.
      if (cipherValue is! String || cipherValue.isEmpty) {
        throw const DraftStoreException(
          DraftStoreFailure.encryptionUnavailable,
        );
      }
    } on DraftStoreException {
      rethrow;
    } on Object {
      throw const DraftStoreException(DraftStoreFailure.encryptionUnavailable);
    }

    try {
      database.execute("PRAGMA cipher = 'chacha20';");
      database.execute('PRAGMA plaintext_header_size = 0;');
      database.execute("PRAGMA key = '$escaped';");
      database.select('SELECT count(*) FROM sqlite_master;');
    } on Object {
      throw const DraftStoreException(DraftStoreFailure.wrongKeyOrCorrupt);
    }

    try {
      final active = database.select('PRAGMA cipher');
      final activeValue = active.isEmpty || active.first.values.isEmpty
          ? null
          : active.first.values.first;
      if (activeValue != 'chacha20') {
        throw const DraftStoreException(
          DraftStoreFailure.encryptionUnavailable,
        );
      }
    } on DraftStoreException {
      rethrow;
    } on Object {
      throw const DraftStoreException(DraftStoreFailure.encryptionUnavailable);
    }
  };
}

/// Prefers the earliest item awaiting review, otherwise the latest item.
PendingSyncItem? pendingItemForDraftDisplay(Iterable<PendingSyncItem> items) {
  PendingSyncItem? earliestReview;
  PendingSyncItem? latest;
  for (final item in items) {
    if (latest == null || item.position > latest.position) {
      latest = item;
    }
    final needsReview =
        item.status == DraftSyncStatus.uncertain ||
        item.status == DraftSyncStatus.needsReview;
    if (needsReview &&
        (earliestReview == null || item.position < earliestReview.position)) {
      earliestReview = item;
    }
  }
  return earliestReview ?? latest;
}

class DraftStore {
  DraftStore(this._database, this.scope);

  static const idempotencyWindow = Duration(days: 30);

  final DraftDatabase _database;
  final DraftAccountScope scope;

  bool _initialized = false;
  bool _closed = false;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    try {
      await _ensureScope();
      await _recoverInterruptedAttempts();
    } on DraftStoreException {
      rethrow;
    } on DriftRemoteException catch (error) {
      final cause = error.remoteCause;
      if (cause is DraftStoreException) {
        throw cause;
      }
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    } on Object {
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    }
    _initialized = true;
  }

  Future<DraftSaveResult> saveDraft({
    String? draftId,
    required String notebookId,
    required IsoDate recordDate,
    required String title,
    required String body,
    String? entryId,
    int? baseVersion,
  }) {
    if ((entryId == null) != (baseVersion == null)) {
      throw ArgumentError('entryId and baseVersion must be provided together.');
    }
    if (entryId != null && entryId.isEmpty) {
      throw ArgumentError('entryId must not be empty.');
    }
    if (baseVersion != null && baseVersion < 1) {
      throw ArgumentError('baseVersion must be positive.');
    }
    if (notebookId.isEmpty) {
      throw ArgumentError('notebookId must not be empty.');
    }

    final now = _now();
    return _database.transaction(() async {
      final existing = draftId == null ? null : await findDraft(draftId);
      if (draftId != null && existing == null) {
        throw const DraftNotFoundException();
      }
      if (existing != null) {
        if (existing.accountId != scope.accountId) {
          throw const DraftStoreException(DraftStoreFailure.scopeMismatch);
        }
        if (existing.notebookId != notebookId) {
          throw ArgumentError('Draft notebook cannot change.');
        }
        if (existing.entryId != entryId) {
          throw ArgumentError('Draft entry target cannot change.');
        }
      }

      if (entryId != null) {
        final duplicateQuery = _database.select(_database.drafts)
          ..where(
            (table) =>
                table.entryId.equals(entryId) &
                table.accountId.equals(scope.accountId),
          );
        if (existing != null) {
          final currentId = existing.id;
          duplicateQuery.where((table) => table.id.equals(currentId).not());
        }
        final duplicate = await duplicateQuery.getSingleOrNull();
        if (duplicate != null) {
          throw DraftEntryConflict(duplicate.id);
        }
      }

      final snapshot = DraftSyncSnapshot(
        operation: entryId == null
            ? DraftSyncOperation.create
            : DraftSyncOperation.update,
        notebookId: notebookId,
        recordDate: recordDate.value,
        title: title,
        body: body,
        entryId: entryId,
        baseVersion: baseVersion,
      );
      final snapshotJson = snapshot.encode();
      final savedDraftId = existing?.id ?? _newDraftId();

      if (existing != null) {
        final currentId = existing.id;
        if (await _hasStaleAttempt(currentId, now)) {
          throw const DraftNeedsReviewException();
        }
        final latest = await _latestPendingItem(currentId);
        if (latest != null && latest.requestSnapshot == snapshotJson) {
          if (!_draftMatchesSnapshot(existing, snapshot) ||
              latest.draftRevision != existing.localRevision) {
            throw StateError('Draft and pending request are inconsistent.');
          }
          return DraftSaveResult(draft: existing, pendingItem: latest);
        }
        final unresolved =
            await (_database.select(_database.pendingSyncItems)
                  ..where(
                    (table) =>
                        table.draftId.equals(currentId) &
                        (table.status.equalsValue(DraftSyncStatus.uncertain) |
                            table.status.equalsValue(
                              DraftSyncStatus.needsReview,
                            )),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (unresolved != null) {
          throw const DraftNeedsReviewException();
        }
        if (existing.entryId == null) {
          final inFlight =
              await (_database.select(_database.pendingSyncItems)
                    ..where(
                      (table) =>
                          table.draftId.equals(currentId) &
                          (table.status.equalsValue(DraftSyncStatus.sending) |
                              table.status.equalsValue(
                                DraftSyncStatus.waiting,
                              )),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          if (inFlight != null) {
            throw const DraftSubmitInProgressException();
          }
        }
      }

      final revision = (existing?.localRevision ?? 0) + 1;
      final draftCompanion = DraftsCompanion(
        id: Value(savedDraftId),
        accountId: Value(scope.accountId),
        notebookId: Value(notebookId),
        recordDate: Value(recordDate.value),
        title: Value(title),
        body: Value(body),
        entryId: Value(entryId),
        baseVersion: Value(baseVersion),
        localRevision: Value(revision),
        createdAt: Value(existing?.createdAt ?? now),
        updatedAt: Value(now),
      );

      if (existing == null) {
        await _database.into(_database.drafts).insert(draftCompanion);
      } else {
        final currentId = existing.id;
        await (_database.update(
          _database.drafts,
        )..where((table) => table.id.equals(currentId))).write(draftCompanion);
        await (_database.delete(_database.pendingSyncItems)..where(
              (table) =>
                  table.draftId.equals(currentId) &
                  table.status.equalsValue(DraftSyncStatus.queued) &
                  table.firstAttemptAt.isNull(),
            ))
            .go();
        await (_database.delete(_database.pendingSyncItems)..where(
              (table) =>
                  table.draftId.equals(currentId) &
                  table.draftRevision.isSmallerThanValue(revision) &
                  (table.status.equalsValue(DraftSyncStatus.conflict) |
                      table.status.equalsValue(DraftSyncStatus.blocked)),
            ))
            .go();
      }

      final pendingId = _newPendingSyncItemId();
      final pendingCompanion = PendingSyncItemsCompanion.insert(
        id: pendingId,
        draftId: savedDraftId,
        draftRevision: revision,
        operation: snapshot.operation,
        notebookId: notebookId,
        entryId: Value(entryId),
        baseVersion: Value(baseVersion),
        recordDate: recordDate.value,
        title: title,
        body: body,
        idempotencyKey: EntryIdempotencyKey.generate().value,
        requestSnapshot: snapshotJson,
        status: DraftSyncStatus.queued,
        position: await _nextPosition(),
        createdAt: now,
        updatedAt: now,
      );
      await _database.into(_database.pendingSyncItems).insert(pendingCompanion);

      final savedDraft = await findDraft(savedDraftId);
      final savedPending = await findPendingSyncItem(pendingId);
      if (savedDraft == null || savedPending == null) {
        throw StateError('Draft save did not persist.');
      }
      return DraftSaveResult(draft: savedDraft, pendingItem: savedPending);
    });
  }

  Future<bool> confirmSynced({
    required String draftId,
    required String pendingItemId,
    required int draftRevision,
    Entry? serverEntry,
  }) {
    return _database.transaction(() async {
      final item =
          await (_database.select(_database.pendingSyncItems)..where(
                (table) =>
                    table.id.equals(pendingItemId) &
                    table.draftId.equals(draftId) &
                    table.draftRevision.equals(draftRevision),
              ))
              .getSingleOrNull();
      if (item == null) {
        return false;
      }

      final now = _now();
      await (_database.delete(
        _database.pendingSyncItems,
      )..where((table) => table.id.equals(item.id))).go();

      // 服务器确认结果与本地清除必须同一事务：先写入服务器版本快照，
      // 再清除匹配修订的草稿；较新的本地修订保留并以新版本续传。
      if (serverEntry != null) {
        final cacheState = await (_database.select(
          _database.offlineCacheStates,
        )..where((table) => table.id.equals(1))).getSingleOrNull();
        final scanId =
            cacheState != null &&
                cacheState.notebookId == serverEntry.notebookId
            ? cacheState.scanId
            : 0;
        await _writeCachedEntry(serverEntry, scanId);
      }

      final draft = await findDraft(draftId);
      if (draft == null) {
        return true;
      }
      if (draft.localRevision == draftRevision) {
        await (_database.delete(
          _database.drafts,
        )..where((table) => table.id.equals(draftId))).go();
        return true;
      }
      final serverVersion = serverEntry?.version;
      if (serverVersion == null || draft.entryId == null || serverVersion < 1) {
        return true;
      }

      await (_database.update(
        _database.drafts,
      )..where((table) => table.id.equals(draftId))).write(
        DraftsCompanion(
          baseVersion: Value(serverVersion),
          updatedAt: Value(now),
        ),
      );
      final newer =
          await (_database.select(_database.pendingSyncItems)..where(
                (table) =>
                    table.draftId.equals(draftId) &
                    table.draftRevision.isBiggerThanValue(draftRevision) &
                    table.status.equalsValue(DraftSyncStatus.queued) &
                    table.firstAttemptAt.isNull(),
              ))
              .get();
      for (final queued in newer) {
        if (queued.operation != DraftSyncOperation.update ||
            queued.entryId == null) {
          continue;
        }
        final snapshot = DraftSyncSnapshot(
          operation: DraftSyncOperation.update,
          notebookId: queued.notebookId,
          recordDate: queued.recordDate,
          title: queued.title,
          body: queued.body,
          entryId: queued.entryId,
          baseVersion: serverVersion,
        );
        await (_database.update(
          _database.pendingSyncItems,
        )..where((table) => table.id.equals(queued.id))).write(
          PendingSyncItemsCompanion(
            baseVersion: Value(serverVersion),
            idempotencyKey: Value(EntryIdempotencyKey.generate().value),
            requestSnapshot: Value(snapshot.encode()),
            updatedAt: Value(now),
          ),
        );
      }
      return true;
    });
  }

  Future<DraftAttemptClaim?> markAttemptStarted(
    String pendingItemId, {
    DateTime? at,
  }) async {
    final now = (at ?? _now()).toUtc();
    return _database.transaction(() async {
      final item = await findPendingSyncItem(pendingItemId);
      if (item == null) {
        return null;
      }
      final draft = await findDraft(item.draftId);
      if (draft == null) {
        throw const DraftNotFoundException();
      }
      if (_isStaleAttempt(item.firstAttemptAt, now)) {
        throw const DraftNeedsReviewException();
      }
      if (item.status == DraftSyncStatus.needsReview) {
        throw const DraftNeedsReviewException();
      }
      if (item.status != DraftSyncStatus.queued &&
          item.status != DraftSyncStatus.waiting) {
        throw const DraftAttemptNotAllowedException();
      }
      if (item.status == DraftSyncStatus.waiting &&
          item.nextAttemptAt != null &&
          item.nextAttemptAt!.isAfter(now)) {
        throw const DraftAttemptNotAllowedException();
      }
      final unresolved =
          await (_database.select(_database.pendingSyncItems)
                ..where(
                  (table) =>
                      table.draftId.equals(item.draftId) &
                      table.id.equals(item.id).not() &
                      (table.status.equalsValue(DraftSyncStatus.uncertain) |
                          table.status.equalsValue(
                            DraftSyncStatus.needsReview,
                          )),
                )
                ..limit(1))
              .getSingleOrNull();
      if (unresolved != null) {
        throw const DraftNeedsReviewException();
      }
      final blocking =
          await (_database.select(_database.pendingSyncItems)
                ..where(
                  (table) =>
                      table.draftId.equals(item.draftId) &
                      table.id.equals(item.id).not() &
                      (table.status.equalsValue(DraftSyncStatus.sending) |
                          (table.position.isSmallerThanValue(item.position) &
                              (table.status.equalsValue(
                                    DraftSyncStatus.queued,
                                  ) |
                                  table.status.equalsValue(
                                    DraftSyncStatus.waiting,
                                  )))),
                )
                ..limit(1))
              .getSingleOrNull();
      if (blocking != null) {
        throw const DraftAttemptNotAllowedException();
      }

      await (_database.update(
        _database.pendingSyncItems,
      )..where((table) => table.id.equals(pendingItemId))).write(
        PendingSyncItemsCompanion(
          status: const Value(DraftSyncStatus.sending),
          firstAttemptAt: Value(item.firstAttemptAt ?? now),
          lastAttemptAt: Value(now),
          nextAttemptAt: const Value(null),
          lastErrorCode: const Value(null),
          updatedAt: Value(now),
        ),
      );
      final started = await findPendingSyncItem(pendingItemId);
      if (started == null) {
        return null;
      }
      return DraftAttemptClaim(previous: item, started: started);
    });
  }

  Future<void> releaseAttemptClaim(DraftAttemptClaim claim) async {
    // A claim released before HTTP must not consume the first-attempt window.
    await _database.transaction(() async {
      final current = await findPendingSyncItem(claim.started.id);
      if (current == null ||
          current.status != DraftSyncStatus.sending ||
          current.firstAttemptAt != claim.started.firstAttemptAt ||
          current.lastAttemptAt != claim.started.lastAttemptAt) {
        return;
      }
      final previous = claim.previous;
      await (_database.update(
        _database.pendingSyncItems,
      )..where((table) => table.id.equals(current.id))).write(
        PendingSyncItemsCompanion(
          status: Value(previous.status),
          firstAttemptAt: Value(previous.firstAttemptAt),
          lastAttemptAt: Value(previous.lastAttemptAt),
          nextAttemptAt: Value(previous.nextAttemptAt),
          lastErrorCode: Value(previous.lastErrorCode),
        ),
      );
    });
  }

  Future<PendingSyncItem?> markUncertain(
    String pendingItemId, {
    String? errorCode,
    DateTime? at,
  }) {
    return _updateAttemptOutcome(
      pendingItemId,
      status: DraftSyncStatus.uncertain,
      errorCode: errorCode,
      at: at,
    );
  }

  Future<PendingSyncItem?> markWaiting(
    String pendingItemId, {
    required int retryAfterSeconds,
    String? errorCode,
    DateTime? at,
  }) {
    if (retryAfterSeconds < 0) {
      throw ArgumentError('retryAfterSeconds must not be negative.');
    }
    final now = (at ?? _now()).toUtc();
    return _updateAttemptOutcome(
      pendingItemId,
      status: DraftSyncStatus.waiting,
      errorCode: errorCode,
      at: now,
      nextAttemptAt: now.add(Duration(seconds: retryAfterSeconds)),
    );
  }

  Future<PendingSyncItem?> markConflict(
    String pendingItemId, {
    required String errorCode,
    DateTime? at,
  }) {
    return _updateAttemptOutcome(
      pendingItemId,
      status: DraftSyncStatus.conflict,
      errorCode: errorCode,
      at: at,
    );
  }

  Future<PendingSyncItem?> markBlocked(
    String pendingItemId, {
    required String errorCode,
    DateTime? at,
  }) {
    return _updateAttemptOutcome(
      pendingItemId,
      status: DraftSyncStatus.blocked,
      errorCode: errorCode,
      at: at,
    );
  }

  Future<PendingSyncItem?> markNeedsReview(
    String pendingItemId, {
    String? errorCode,
    DateTime? at,
  }) {
    return _updateAttemptOutcome(
      pendingItemId,
      status: DraftSyncStatus.needsReview,
      errorCode: errorCode,
      at: at,
    );
  }

  Future<PendingSyncItem?> _updateAttemptOutcome(
    String pendingItemId, {
    required DraftSyncStatus status,
    String? errorCode,
    DateTime? at,
    DateTime? nextAttemptAt,
  }) async {
    final now = (at ?? _now()).toUtc();
    return _database.transaction(() async {
      final item = await findPendingSyncItem(pendingItemId);
      if (item == null) {
        return null;
      }
      await (_database.update(
        _database.pendingSyncItems,
      )..where((table) => table.id.equals(pendingItemId))).write(
        PendingSyncItemsCompanion(
          status: Value(status),
          firstAttemptAt: Value(item.firstAttemptAt ?? now),
          lastAttemptAt: Value(now),
          nextAttemptAt: Value(nextAttemptAt),
          lastErrorCode: Value(errorCode),
          updatedAt: Value(now),
        ),
      );
      return findPendingSyncItem(pendingItemId);
    });
  }

  Future<Draft?> findDraft(String draftId) {
    return (_database.select(_database.drafts)..where(
          (table) =>
              table.id.equals(draftId) &
              table.accountId.equals(scope.accountId),
        ))
        .getSingleOrNull();
  }

  Future<Draft?> findDraftForEntry(String entryId) {
    return (_database.select(_database.drafts)..where(
          (table) =>
              table.entryId.equals(entryId) &
              table.accountId.equals(scope.accountId),
        ))
        .getSingleOrNull();
  }

  Future<PendingSyncItem?> findPendingSyncItem(String pendingItemId) {
    return (_database.select(
      _database.pendingSyncItems,
    )..where((table) => table.id.equals(pendingItemId))).getSingleOrNull();
  }

  /// Returns the item an editor should surface: the earliest item awaiting
  /// review, otherwise the latest item.
  Future<PendingSyncItem?> findLatestPendingItemForDraft(String draftId) async {
    final items = await listPendingSyncItems(draftId: draftId);
    return pendingItemForDraftDisplay(items);
  }

  Future<PendingSyncItem?> requestRetry(
    String pendingItemId, {
    DateTime? at,
  }) async {
    final now = (at ?? _now()).toUtc();
    return _database.transaction(() async {
      final item = await findPendingSyncItem(pendingItemId);
      if (item == null) {
        return null;
      }
      if (item.status == DraftSyncStatus.needsReview) {
        throw const DraftNeedsReviewException();
      }
      if (item.status != DraftSyncStatus.uncertain &&
          item.status != DraftSyncStatus.blocked &&
          item.status != DraftSyncStatus.waiting) {
        return item;
      }
      await (_database.update(
        _database.pendingSyncItems,
      )..where((table) => table.id.equals(pendingItemId))).write(
        PendingSyncItemsCompanion(
          status: const Value(DraftSyncStatus.queued),
          nextAttemptAt: const Value(null),
          lastErrorCode: const Value(null),
          updatedAt: Value(now),
        ),
      );
      return findPendingSyncItem(pendingItemId);
    });
  }

  Future<void> deleteDraft(String draftId) async {
    await deleteDraftWithRiskCheck(draftId, unconfirmedConfirmed: true);
  }

  Future<bool> hasUnconfirmedPendingForDraft(String draftId) async {
    final items = await listPendingSyncItems(draftId: draftId);
    return items.any((item) => _needsDeleteConfirmation(item.status));
  }

  Future<DraftDeleteOutcome> deleteDraftWithRiskCheck(
    String draftId, {
    required bool unconfirmedConfirmed,
  }) {
    return _database.transaction(() async {
      final draft = await findDraft(draftId);
      if (draft == null) {
        throw const DraftNotFoundException();
      }
      if (!unconfirmedConfirmed &&
          await hasUnconfirmedPendingForDraft(draftId)) {
        return DraftDeleteOutcome.needsConfirmation;
      }
      await (_database.delete(
        _database.pendingSyncItems,
      )..where((table) => table.draftId.equals(draftId))).go();
      await (_database.delete(
        _database.drafts,
      )..where((table) => table.id.equals(draftId))).go();
      return DraftDeleteOutcome.deleted;
    });
  }

  bool _needsDeleteConfirmation(DraftSyncStatus status) {
    return status == DraftSyncStatus.sending ||
        status == DraftSyncStatus.uncertain ||
        status == DraftSyncStatus.needsReview;
  }

  Stream<List<Draft>> watchDrafts() {
    return (_database.select(_database.drafts)
          ..where((table) => table.accountId.equals(scope.accountId))
          ..orderBy([
            (table) => OrderingTerm.desc(table.updatedAt),
            (table) => OrderingTerm.asc(table.id),
          ]))
        .watch();
  }

  /// 草稿与其最新待同步项；draft 为 null 表示已同步消失，不再查 pending。
  Future<(Draft?, PendingSyncItem?)> readDraftWithLatestPending(
    String draftId,
  ) async {
    final draft = await findDraft(draftId);
    if (draft == null) {
      return (null, null);
    }
    return (draft, await findLatestPendingItemForDraft(draftId));
  }

  Future<List<PendingSyncItem>> listPendingSyncItems({String? draftId}) {
    final query = _database.select(_database.pendingSyncItems)
      ..orderBy([(table) => OrderingTerm.asc(table.position)]);
    if (draftId != null) {
      query.where((table) => table.draftId.equals(draftId));
    }
    return query.get();
  }

  Stream<List<PendingSyncItem>> watchPendingSyncItems({String? draftId}) {
    final query = _database.select(_database.pendingSyncItems)
      ..orderBy([(table) => OrderingTerm.asc(table.position)]);
    if (draftId != null) {
      query.where((table) => table.draftId.equals(draftId));
    }
    return query.watch();
  }

  Future<void> saveLastPersonalNotebookId(String notebookId) async {
    if (notebookId.isEmpty) {
      throw ArgumentError('notebookId must not be empty.');
    }
    await (_database.update(
      _database.draftAccountStates,
    )..where((table) => table.id.equals(1))).write(
      DraftAccountStatesCompanion(lastPersonalNotebookId: Value(notebookId)),
    );
  }

  Future<String?> readLastPersonalNotebookId() async {
    final state = await (_database.select(
      _database.draftAccountStates,
    )..where((table) => table.id.equals(1))).getSingleOrNull();
    return state?.lastPersonalNotebookId;
  }

  /// 开始一次整本扫描；中断时已写入的页保留，下一次从第一页重扫。
  Future<int> beginCacheScan(String notebookId) async {
    if (notebookId.isEmpty) {
      throw ArgumentError('notebookId must not be empty.');
    }
    return _database.transaction(() async {
      final state = await (_database.select(
        _database.offlineCacheStates,
      )..where((table) => table.id.equals(1))).getSingleOrNull();
      final scanId = (state?.scanId ?? 0) + 1;
      await _database
          .into(_database.offlineCacheStates)
          .insertOnConflictUpdate(
            OfflineCacheStatesCompanion.insert(
              id: const Value(1),
              notebookId: Value(notebookId),
              scanId: Value(scanId),
            ),
          );
      return scanId;
    });
  }

  /// 写入一页服务器结果；版本较旧的页面不会覆盖较新的本地快照。
  Future<void> applyCachePage({
    required String notebookId,
    required List<OfflineEntry> entries,
    required int scanId,
  }) {
    return _database.transaction(() async {
      for (final entry in entries) {
        if (entry.notebookId != notebookId) {
          throw const FormatException('Cache entry notebook mismatch.');
        }
        await _writeOfflineEntry(entry, scanId);
      }
    });
  }

  /// 仅在完整扫描成功后清理服务器已不存在的缓存；草稿与队列不受影响。
  Future<int> completeCacheScan({
    required String notebookId,
    required int scanId,
  }) {
    return _database.transaction(() async {
      final state = await (_database.select(
        _database.offlineCacheStates,
      )..where((table) => table.id.equals(1))).getSingleOrNull();
      if (state == null ||
          state.notebookId != notebookId ||
          state.scanId != scanId) {
        return 0;
      }
      final removed =
          await (_database.delete(_database.cachedEntries)..where(
                (table) =>
                    table.notebookId.equals(notebookId) &
                    table.scanId.isSmallerThanValue(scanId),
              ))
              .go();
      await (_database.update(_database.offlineCacheStates)..where(
            (table) => table.id.equals(1) & table.notebookId.equals(notebookId),
          ))
          .write(OfflineCacheStatesCompanion(completedAt: Value(_now())));
      return removed;
    });
  }

  Future<bool> hasCompletedCacheScan(String notebookId) async {
    final state = await (_database.select(
      _database.offlineCacheStates,
    )..where((table) => table.id.equals(1))).getSingleOrNull();
    return state?.notebookId == notebookId && state?.completedAt != null;
  }

  Future<List<CachedEntry>> listCachedEntries({
    required String notebookId,
    IsoDate? date,
  }) {
    final query = _database.select(_database.cachedEntries)
      ..where((table) => table.notebookId.equals(notebookId))
      ..orderBy([
        (table) => OrderingTerm.desc(table.recordDate),
        (table) => OrderingTerm.desc(table.id),
      ]);
    if (date != null) {
      query.where((table) => table.recordDate.equals(date.value));
    }
    return query.get();
  }

  Future<CachedEntry?> findCachedEntry(String entryId) {
    return (_database.select(
      _database.cachedEntries,
    )..where((table) => table.id.equals(entryId))).getSingleOrNull();
  }

  Future<List<Draft>> listDrafts() {
    return (_database.select(_database.drafts)
          ..where((table) => table.accountId.equals(scope.accountId))
          ..orderBy([(table) => OrderingTerm.desc(table.updatedAt)]))
        .get();
  }

  Future<void> _writeCachedEntry(Entry entry, int scanId) {
    final companion = _cachedCompanion(
      id: entry.id,
      notebookId: entry.notebookId,
      recordDate: entry.recordDate.value,
      title: entry.title,
      body: entry.body,
      version: entry.version,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
      isAuthor: entry.isAuthor,
      scanId: scanId,
    );
    return _upsertCachedEntry(
      id: entry.id,
      companion: companion,
      incomingVersion: entry.version,
      scanId: scanId,
    );
  }

  Future<void> _writeOfflineEntry(OfflineEntry entry, int scanId) {
    final companion = _cachedCompanion(
      id: entry.id,
      notebookId: entry.notebookId,
      recordDate: entry.recordDate.value,
      title: entry.title,
      body: entry.body,
      version: entry.version,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
      isAuthor: entry.isAuthor,
      scanId: scanId,
    );
    return _upsertCachedEntry(
      id: entry.id,
      companion: companion,
      incomingVersion: entry.version,
      scanId: scanId,
    );
  }

  CachedEntriesCompanion _cachedCompanion({
    required String id,
    required String notebookId,
    required String recordDate,
    required String title,
    required String body,
    required int version,
    required DateTime createdAt,
    required DateTime updatedAt,
    required bool isAuthor,
    required int scanId,
  }) {
    return CachedEntriesCompanion(
      id: Value(id),
      notebookId: Value(notebookId),
      recordDate: Value(recordDate),
      title: Value(title),
      body: Value(body),
      version: Value(version),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      isAuthor: Value(isAuthor),
      scanId: Value(scanId),
    );
  }

  Future<void> _upsertCachedEntry({
    required String id,
    required CachedEntriesCompanion companion,
    required int incomingVersion,
    required int scanId,
  }) async {
    final existing = await (_database.select(
      _database.cachedEntries,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
    if (existing == null) {
      await _database.into(_database.cachedEntries).insert(companion);
      return;
    }
    if (existing.version < incomingVersion) {
      await (_database.update(
        _database.cachedEntries,
      )..where((table) => table.id.equals(id))).write(companion);
      return;
    }
    // 服务器本轮返回同条较旧版本时仍算已看见，但不覆盖本机较新快照。
    await (_database.update(_database.cachedEntries)
          ..where((table) => table.id.equals(id)))
        .write(CachedEntriesCompanion(scanId: Value(scanId)));
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _database.close();
  }

  Future<void> _ensureScope() async {
    final states = await _database.select(_database.draftAccountStates).get();
    if (states.isEmpty) {
      await _database
          .into(_database.draftAccountStates)
          .insert(
            DraftAccountStatesCompanion.insert(
              id: const Value(1),
              accountId: scope.accountId,
              apiOrigin: scope.apiOrigin,
            ),
          );
      return;
    }
    if (states.length != 1) {
      throw const DraftStoreException(DraftStoreFailure.scopeMismatch);
    }
    final state = states.single;
    if (state.id != 1 ||
        state.accountId != scope.accountId ||
        state.apiOrigin != scope.apiOrigin) {
      throw const DraftStoreException(DraftStoreFailure.scopeMismatch);
    }
  }

  Future<void> _recoverInterruptedAttempts() async {
    final now = _now();
    await _database.transaction(() async {
      final sending =
          await (_database.select(_database.pendingSyncItems)..where(
                (table) => table.status.equalsValue(DraftSyncStatus.sending),
              ))
              .get();
      for (final item in sending) {
        await (_database.update(
          _database.pendingSyncItems,
        )..where((table) => table.id.equals(item.id))).write(
          PendingSyncItemsCompanion(
            status: const Value(DraftSyncStatus.uncertain),
            firstAttemptAt: Value(item.firstAttemptAt ?? now),
            nextAttemptAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
      }

      final cutoff = now.subtract(idempotencyWindow);
      final stale =
          await (_database.select(_database.pendingSyncItems)..where(
                (table) =>
                    (table.status.equalsValue(DraftSyncStatus.uncertain) |
                        table.status.equalsValue(DraftSyncStatus.waiting)) &
                    table.firstAttemptAt.isSmallerOrEqualValue(cutoff),
              ))
              .get();
      for (final item in stale) {
        await (_database.update(
          _database.pendingSyncItems,
        )..where((table) => table.id.equals(item.id))).write(
          PendingSyncItemsCompanion(
            status: const Value(DraftSyncStatus.needsReview),
            nextAttemptAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<bool> _hasStaleAttempt(String draftId, DateTime now) async {
    final cutoff = now.subtract(idempotencyWindow);
    final item =
        await (_database.select(_database.pendingSyncItems)
              ..where(
                (table) =>
                    table.draftId.equals(draftId) &
                    (table.status.equalsValue(DraftSyncStatus.uncertain) |
                        table.status.equalsValue(DraftSyncStatus.waiting)) &
                    table.firstAttemptAt.isSmallerOrEqualValue(cutoff),
              )
              ..limit(1))
            .getSingleOrNull();
    return item != null;
  }

  bool _isStaleAttempt(DateTime? firstAttemptAt, DateTime now) {
    return firstAttemptAt != null &&
        !firstAttemptAt.isAfter(now.subtract(idempotencyWindow));
  }

  Future<PendingSyncItem?> _latestPendingItem(String draftId) {
    return (_database.select(_database.pendingSyncItems)
          ..where((table) => table.draftId.equals(draftId))
          ..orderBy([(table) => OrderingTerm.desc(table.position)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<int> _nextPosition() async {
    final last =
        await (_database.select(_database.pendingSyncItems)
              ..orderBy([(table) => OrderingTerm.desc(table.position)])
              ..limit(1))
            .getSingleOrNull();
    return (last?.position ?? 0) + 1;
  }

  bool _draftMatchesSnapshot(Draft draft, DraftSyncSnapshot snapshot) {
    return draft.notebookId == snapshot.notebookId &&
        draft.recordDate == snapshot.recordDate &&
        draft.title == snapshot.title &&
        draft.body == snapshot.body &&
        draft.entryId == snapshot.entryId &&
        draft.baseVersion == snapshot.baseVersion;
  }

  DateTime _now() => DateTime.now().toUtc();
}

String _newDraftId() => _uuidV4();

String _newPendingSyncItemId() => _uuidV4();

String _uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
