import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/config/app_config.dart';
import '../../core/network/api_exception.dart';
import '../auth/auth_controller.dart';
import '../diary/diary_models.dart';
import '../diary/diary_repository.dart';
import '../diary/diary_requests.dart';
import '../diary/diary_signals.dart';
import 'draft_access_store.dart';
import 'draft_models.dart';
import 'draft_providers.dart';
import 'draft_registry.dart';
import 'draft_store.dart';
import 'offline_cache_pager.dart';

enum DraftAccessStatus { loading, locked, offline, online, error }

class DraftSessionState {
  const DraftSessionState({
    required this.status,
    this.store,
    this.syncing = false,
    this.error,
  });

  final DraftAccessStatus status;
  final DraftStore? store;
  final bool syncing;
  final String? error;

  bool get online => status == DraftAccessStatus.online;

  bool get hasLocalAccess =>
      status == DraftAccessStatus.online || status == DraftAccessStatus.offline;

  bool get canOpenDrafts => store != null && hasLocalAccess;
}

final draftSyncControllerProvider =
    NotifierProvider<DraftSyncController, DraftSessionState>(
      DraftSyncController.new,
    );

String draftStoreErrorMessage(DraftStoreException error) {
  return switch (error.failure) {
    DraftStoreFailure.keyStorage ||
    DraftStoreFailure.keyMissing => '本地草稿密钥不可用，请重新登录',
    DraftStoreFailure.wrongKeyOrCorrupt => '本地草稿无法解锁',
    DraftStoreFailure.scopeMismatch => '本地草稿不属于当前账号',
    DraftStoreFailure.encryptionUnavailable ||
    DraftStoreFailure.openFailed => '本地草稿无法打开',
  };
}

/// 编辑器/列表页判断异步结果是否仍然有效：页面未销毁、请求代次未变、
/// 会话代次未变（可选）、草稿库未更换（可选）。
bool isDraftRequestCurrent(
  WidgetRef ref, {
  required bool mounted,
  required int generation,
  required int expectedGeneration,
  int? epoch,
  DraftStore? store,
}) {
  return mounted &&
      generation == expectedGeneration &&
      (epoch == null || epoch == ref.read(diarySessionEpochProvider)) &&
      (store == null ||
          identical(ref.read(draftSyncControllerProvider).store, store));
}

class DraftSyncController extends Notifier<DraftSessionState> {
  static const _maxNetworkRetries = 3;
  static const _networkRetryDelay = Duration(seconds: 3);

  late final AppConfig _config;
  late final DraftStoreRegistry _registry;
  late final DraftAccessStore _accessStore;
  AppLifecycleListener? _lifecycle;

  DraftAccessRecord? _access;
  DraftStore? _store;
  DraftAccountScope? _storeScope;
  final Set<DraftAccountScope> _retiredScopes = {};
  bool _online = false;
  bool _foreground = true;
  bool _disposed = false;
  bool _initialized = false;
  int _epoch = 0;
  int _applyGeneration = 0;
  int _networkRetries = 0;
  Future<void>? _syncFuture;
  Future<void>? _cacheFuture;
  bool _cacheNeedsRefreshAfterReconnect = false;
  Timer? _retryTimer;
  Timer? _reconnectTimer;
  bool _reconnectProbeInFlight = false;
  bool _transportFailureSeen = false;

  @override
  DraftSessionState build() {
    _config = ref.read(appConfigProvider);
    _registry = ref.read(draftStoreRegistryProvider);
    _accessStore = ref.read(draftAccessStoreProvider);
    _lifecycle = AppLifecycleListener(
      onResume: _handleResume,
      onPause: _handlePause,
      onHide: _handlePause,
      onDetach: _handlePause,
    );
    ref.listen(authControllerProvider, (previous, next) {
      if (previous?.status != next.status ||
          previous?.user?.id != next.user?.id ||
          previous?.preserveLocalDrafts != next.preserveLocalDrafts) {
        unawaited(_applyAuth(next));
      }
    });
    final auth = ref.read(authControllerProvider.notifier);
    auth.onAuthenticatedTransportFailure = _handleTransportFailure;
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
      _reconnectTimer?.cancel();
      if (identical(
        auth.onAuthenticatedTransportFailure,
        _handleTransportFailure,
      )) {
        auth.onAuthenticatedTransportFailure = null;
      }
      _lifecycle?.dispose();
    });
    unawaited(_start());
    return const DraftSessionState(status: DraftAccessStatus.loading);
  }

  bool get transportUnavailable => _online && _transportFailureSeen;

  Future<void> _start() async {
    try {
      _access = await _accessStore.read();
    } on DraftStoreException catch (error) {
      _initialized = true;
      if (!_disposed) {
        state = DraftSessionState(
          status: DraftAccessStatus.error,
          error: draftStoreErrorMessage(error),
        );
      }
      return;
    }
    _initialized = true;
    await _applyAuth(ref.read(authControllerProvider));
  }

  Future<void> _applyAuth(AuthState auth) async {
    final generation = ++_applyGeneration;
    if (!_initialized || _disposed) {
      return;
    }
    switch (auth.status) {
      case AuthStatus.restoring:
        return;
      case AuthStatus.authenticated:
        final user = auth.user;
        if (user == null) {
          _suspendUnknownAccount(generation);
          return;
        }
        DraftAccountScope scope;
        try {
          scope = DraftAccountScope.confirmed(
            apiOrigin: _config.apiOrigin,
            accountId: user.id,
          );
        } on ArgumentError {
          state = const DraftSessionState(
            status: DraftAccessStatus.error,
            error: '本地草稿账号无效',
          );
          return;
        }
        await _activateOnline(scope, generation);
        return;
      case AuthStatus.restoreFailure:
      case AuthStatus.localOnly:
        await _openOffline(generation);
        return;
      case AuthStatus.unauthenticated:
        if (auth.preserveLocalDrafts == false) {
          await _lockAccess(generation);
          return;
        }
        await _openOffline(generation);
        return;
    }
  }

  void _suspendUnknownAccount(int generation) {
    if (generation != _applyGeneration || _disposed) {
      return;
    }
    _epoch++;
    _online = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retireCurrentStore();
    state = const DraftSessionState(status: DraftAccessStatus.loading);
  }

  Future<void> _activateOnline(DraftAccountScope scope, int generation) async {
    _transportFailureSeen = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      await _accessStore.write(scope: scope, unlocked: true);
      _access = DraftAccessRecord(scope: scope, unlocked: true);
    } on DraftStoreException catch (error) {
      if (generation != _applyGeneration || _disposed) {
        return;
      }
      _retireCurrentStore();
      state = DraftSessionState(
        status: DraftAccessStatus.error,
        error: draftStoreErrorMessage(error),
      );
      return;
    }
    if (generation != _applyGeneration || _disposed) {
      return;
    }

    if (_store != null && _storeScope == scope) {
      if (!_online) {
        _epoch++;
      }
      _online = true;
      _retryTimer?.cancel();
      state = DraftSessionState(
        status: DraftAccessStatus.online,
        store: _store,
        syncing: state.syncing,
      );
      unawaited(_syncThenRefreshCache());
      return;
    }

    _epoch++;
    _online = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    final previousScope = _storeScope;
    _store = null;
    _storeScope = null;
    if (previousScope != null) {
      _retireScope(previousScope);
    }
    state = const DraftSessionState(status: DraftAccessStatus.loading);

    DraftStore store;
    try {
      store = await _registry.open(scope);
    } on DraftStoreException catch (error) {
      if (generation != _applyGeneration || _disposed) {
        return;
      }
      state = DraftSessionState(
        status: DraftAccessStatus.error,
        error: draftStoreErrorMessage(error),
      );
      return;
    }
    if (generation != _applyGeneration || _disposed) {
      if (_storeScope != scope) {
        await _closeScope(scope);
      }
      return;
    }
    _store = store;
    _storeScope = scope;
    _online = true;
    state = DraftSessionState(status: DraftAccessStatus.online, store: store);
    unawaited(_syncThenRefreshCache());
  }

  Future<void> _openOffline(int generation) async {
    _transportFailureSeen = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final record = _access;
    if (record == null ||
        !record.unlocked ||
        record.scope.apiOrigin != _config.apiOrigin.origin) {
      _epoch++;
      _retireCurrentStore();
      _online = false;
      _retryTimer?.cancel();
      state = const DraftSessionState(status: DraftAccessStatus.locked);
      return;
    }

    if (_store != null && _storeScope == record.scope) {
      if (_online) {
        _epoch++;
      }
      _online = false;
      _retryTimer?.cancel();
      state = DraftSessionState(
        status: DraftAccessStatus.offline,
        store: _store,
      );
      return;
    }

    _epoch++;
    _online = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    final previousScope = _storeScope;
    _store = null;
    _storeScope = null;
    if (previousScope != null) {
      _retireScope(previousScope);
    }

    DraftStore store;
    try {
      store = await _registry.open(record.scope);
    } on DraftStoreException catch (error) {
      if (generation != _applyGeneration || _disposed) {
        return;
      }
      state = DraftSessionState(
        status: DraftAccessStatus.error,
        error: draftStoreErrorMessage(error),
      );
      return;
    }
    if (generation != _applyGeneration || _disposed) {
      if (_storeScope != record.scope) {
        await _closeScope(record.scope);
      }
      return;
    }
    _store = store;
    _storeScope = record.scope;
    state = DraftSessionState(status: DraftAccessStatus.offline, store: store);
  }

  Future<void> _lockAccess(int generation) async {
    _epoch++;
    _online = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retireCurrentStore();
    state = const DraftSessionState(status: DraftAccessStatus.locked);
    final record = _access;
    String? error;
    if (record != null && record.scope.apiOrigin == _config.apiOrigin.origin) {
      try {
        final locked = await _accessStore.lock();
        if (locked != null) {
          _access = locked;
        }
      } on DraftStoreException catch (failure) {
        error = draftStoreErrorMessage(failure);
      }
    }
    if (generation != _applyGeneration || _disposed) {
      return;
    }
    if (error != null) {
      state = DraftSessionState(status: DraftAccessStatus.locked, error: error);
    }
  }

  void _retireCurrentStore() {
    final scope = _storeScope;
    _store = null;
    _storeScope = null;
    _online = false;
    _transportFailureSeen = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (scope != null) {
      _retireScope(scope);
    }
  }

  void _retireScope(DraftAccountScope scope) {
    _retiredScopes.add(scope);
    if (_syncFuture == null && _cacheFuture == null) {
      unawaited(_closeRetired());
    }
  }

  Future<void> _closeRetired() async {
    if (_retiredScopes.isEmpty) {
      return;
    }
    final scopes = _retiredScopes.toList(growable: false);
    _retiredScopes.clear();
    for (final scope in scopes) {
      if (scope == _storeScope) {
        continue;
      }
      await _closeScope(scope);
    }
  }

  Future<void> _closeScope(DraftAccountScope scope) async {
    try {
      await _registry.close(scope);
    } on Object {
      // The database is already unusable; files and keys stay on disk.
    }
  }

  Future<void> rememberPersonalNotebook(String notebookId) async {
    final store = _store;
    if (store == null) {
      return;
    }
    try {
      final previous = await store.readLastPersonalNotebookId();
      await store.saveLastPersonalNotebookId(notebookId);
      if (previous != notebookId && _online && _foreground && !_disposed) {
        unawaited(refreshOfflineCache());
      }
    } on Object {
      // The identifier is an offline convenience, not a source of truth.
    }
  }

  /// 保存草稿并尽力同步，两个编辑器页共用的主流程。
  /// 返回 null 表示页面状态已过期（会话或草稿库已变化），调用方应直接返回。
  Future<DraftSaveOutcome?> saveEntryViaDraft({
    required String? draftId,
    required String notebookId,
    required IsoDate recordDate,
    required String title,
    required String body,
    required String? entryId,
    required int? version,
    required bool Function() isCurrent,
    required void Function(DraftSaveResult result) onSaved,
  }) async {
    final store = _store;
    if (store == null) {
      return null;
    }
    try {
      var currentDraftId = draftId;
      var currentVersion = version;
      if (currentDraftId != null) {
        final current = await store.findDraft(currentDraftId);
        if (!isCurrent()) {
          return null;
        }
        if (current != null) {
          currentVersion = current.baseVersion;
        } else {
          if (entryId == null) {
            return const DraftSaveMessage('草稿已同步，请返回列表');
          }
          currentDraftId = null;
          final entry = await ref
              .read(personalDiaryRepositoryProvider)
              .getEntry(entryId);
          currentVersion = entry.version;
          if (!isCurrent()) {
            return null;
          }
        }
      }

      final result = await store.saveDraft(
        draftId: currentDraftId,
        notebookId: notebookId,
        recordDate: recordDate,
        title: title,
        body: body,
        entryId: entryId,
        baseVersion: entryId == null ? null : currentVersion,
      );
      if (!isCurrent()) {
        return null;
      }
      onSaved(result);

      if (!_online) {
        ref.read(diaryRevisionProvider.notifier).bump();
        return const DraftSaveOffline();
      }
      await syncNow(manual: true);
      if (!isCurrent()) {
        return null;
      }
      final (remaining, pending) = await store.readDraftWithLatestPending(
        result.draft.id,
      );
      if (!isCurrent()) {
        return null;
      }
      if (remaining == null) {
        return const DraftSaveSynced();
      }
      return DraftSaveStillPending(draft: remaining, pending: pending);
    } on DraftNeedsReviewException {
      return const DraftSaveMessage('草稿需要先核对，暂不能修改');
    } on DraftSubmitInProgressException {
      return const DraftSaveMessage('草稿正在同步，请稍后');
    } on DraftEntryConflict {
      return const DraftSaveMessage('这篇日记已有本地草稿');
    } on DraftNotFoundException {
      return const DraftSaveMessage('草稿已变化，请重试');
    } on DraftStoreException catch (error) {
      return DraftSaveMessage(draftStoreErrorMessage(error));
    } on ApiException catch (error) {
      return DraftSaveMessage(error.message);
    } on ArgumentError {
      return const DraftSaveMessage('草稿数据异常');
    }
  }

  Future<DraftDeleteOutcome> deleteDraft(
    String draftId, {
    bool unconfirmedConfirmed = false,
  }) async {
    final store = _store;
    if (store == null) {
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    }
    final outcome = await store.deleteDraftWithRiskCheck(
      draftId,
      unconfirmedConfirmed: unconfirmedConfirmed,
    );
    if (outcome == DraftDeleteOutcome.deleted) {
      ref.read(diaryRevisionProvider.notifier).bump();
      unawaited(_scheduleNextRetryFromStore(store, _epoch));
    }
    return outcome;
  }

  Future<void> retryPendingItem(String pendingItemId) async {
    final store = _store;
    if (store == null) {
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    }
    await store.requestRetry(pendingItemId);
    await syncNow(manual: true);
  }

  Future<void> markWritten({
    required String draftId,
    required String pendingItemId,
    required int draftRevision,
  }) async {
    final store = _store;
    if (store == null) {
      throw const DraftStoreException(DraftStoreFailure.openFailed);
    }
    await store.confirmSynced(
      draftId: draftId,
      pendingItemId: pendingItemId,
      draftRevision: draftRevision,
    );
    ref.read(diaryRevisionProvider.notifier).bump();
  }

  Future<void> syncNow({bool manual = false}) async {
    if (_disposed) {
      return;
    }
    if (manual) {
      _networkRetries = 0;
    }
    var passes = 0;
    while (passes < 3 && !_disposed) {
      passes++;
      final inFlight = _syncFuture;
      if (inFlight != null) {
        await inFlight;
        continue;
      }
      if (!_online || _store == null || !_foreground) {
        return;
      }
      final future = _runSync();
      _syncFuture = future;
      try {
        await future;
      } finally {
        if (identical(_syncFuture, future)) {
          _syncFuture = null;
        }
        if (_cacheFuture == null) {
          await _closeRetired();
        }
      }
      if (!await _hasImmediatelyDueWork()) {
        _refreshCacheAfterReconnect();
        return;
      }
    }
    _refreshCacheAfterReconnect();
  }

  Future<void> _syncThenRefreshCache() async {
    await syncNow();
    if (_disposed || !_online || _store == null) {
      return;
    }
    try {
      await refreshOfflineCache();
    } on Object {
      // 拉取失败时保留已缓存页；下一次登录、回前台或手动刷新会重扫。
    }
  }

  /// 单飞拉取整本纯文字缓存；上传队列完成后才开始，失败不清理旧缓存。
  Future<void> refreshOfflineCache() async {
    if (_disposed || !_online || !_foreground || _cacheFuture != null) {
      return;
    }
    final startedEpoch = _epoch;
    final startedStore = _store;
    final future = _refreshOfflineCacheOnce();
    _cacheFuture = future;
    try {
      await future;
    } on Object {
      // 拉取失败保留已有页与草稿；下一次触发从头重扫。
    } finally {
      if (identical(_cacheFuture, future)) {
        _cacheFuture = null;
      }
      if (_syncFuture == null) {
        await _closeRetired();
      }
      // 等待期间切换了账号或草稿库时，旧扫描不得写入新账号；
      // 为当前已就绪的上下文补一次拉取。
      if (!_disposed &&
          _online &&
          _foreground &&
          _store != null &&
          (startedEpoch != _epoch || !identical(startedStore, _store))) {
        unawaited(refreshOfflineCache());
      }
    }
  }

  Future<void> _refreshOfflineCacheOnce() async {
    final store = _store;
    final epoch = _epoch;
    if (store == null) {
      return;
    }
    await syncNow();
    if (_disposed ||
        !_online ||
        !_foreground ||
        epoch != _epoch ||
        !identical(store, _store)) {
      return;
    }
    final notebookId = await store.readLastPersonalNotebookId();
    if (notebookId == null) {
      return;
    }
    final scanId = await store.beginCacheScan(notebookId);
    final pager = OfflineCachePager(
      notebookId: notebookId,
      fetchPage: (cursor) => ref
          .read(personalDiaryRepositoryProvider)
          .listOfflineEntries(
            OfflineEntryQuery(notebookId: notebookId, cursor: cursor),
          ),
      applyPage: (entries) => store.applyCachePage(
        notebookId: notebookId,
        entries: entries,
        scanId: scanId,
      ),
      isCurrent: () => _cacheContextCurrent(epoch, store),
      waitForRetry: (seconds) =>
          _waitBeforeCacheRetry(seconds, epoch: epoch, store: store),
    );
    if (!await pager.run()) {
      return;
    }
    if (!_cacheContextCurrent(epoch, store)) {
      return;
    }
    await store.completeCacheScan(notebookId: notebookId, scanId: scanId);
  }

  bool _cacheContextCurrent(int epoch, DraftStore store) {
    return !_disposed &&
        _online &&
        _foreground &&
        epoch == _epoch &&
        identical(store, _store);
  }

  /// 429/503 在同一扫描与 cursor 上按 Retry-After 等待；账号、前台或在线
  /// 状态变化时立即取消，旧重试不会写入新账号。
  Future<bool> _waitBeforeCacheRetry(
    int seconds, {
    required int epoch,
    required DraftStore store,
  }) async {
    final delay = Duration(seconds: seconds < 1 ? 1 : seconds);
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < delay) {
      if (!_cacheContextCurrent(epoch, store)) {
        return false;
      }
      final remaining = delay - stopwatch.elapsed;
      final chunk = remaining > const Duration(seconds: 1)
          ? const Duration(seconds: 1)
          : remaining;
      await Future<void>.delayed(chunk);
    }
    return _cacheContextCurrent(epoch, store);
  }

  void _refreshCacheAfterReconnect() {
    if (!_cacheNeedsRefreshAfterReconnect) {
      return;
    }
    _cacheNeedsRefreshAfterReconnect = false;
    if (_disposed ||
        !_online ||
        !_foreground ||
        _cacheFuture != null ||
        _store == null) {
      return;
    }
    unawaited(refreshOfflineCache());
  }

  void _handleTransportFailure() {
    _transportFailureSeen = true;
    if (_disposed || !_online || !_foreground) {
      return;
    }
    _scheduleReconnectProbe();
  }

  void _scheduleReconnectProbe() {
    if (_disposed ||
        !_online ||
        !_foreground ||
        _reconnectTimer != null ||
        _reconnectProbeInFlight) {
      return;
    }
    _reconnectTimer = Timer(const Duration(seconds: 30), () {
      _reconnectTimer = null;
      unawaited(_runReconnectProbe());
    });
  }

  Future<void> _runReconnectProbe() async {
    if (_disposed || !_online || !_foreground) {
      return;
    }
    _reconnectProbeInFlight = true;
    try {
      final reachable = await ref
          .read(authControllerProvider.notifier)
          .probeServerReachable();
      if (_disposed || !_online || !_foreground) {
        return;
      }
      if (!reachable) {
        return;
      }
      _transportFailureSeen = false;
      await _syncThenRefreshCache();
      if (_disposed || !_online || !_foreground) {
        return;
      }
      ref.read(diaryRevisionProvider.notifier).bump();
    } finally {
      _reconnectProbeInFlight = false;
      if (_transportFailureSeen &&
          !_disposed &&
          _online &&
          _foreground &&
          _reconnectTimer == null) {
        _scheduleReconnectProbe();
      }
    }
  }

  Future<void> _resumeAfterBackground() async {
    _transportFailureSeen = false;
    await _syncThenRefreshCache();
    if (_transportFailureSeen) {
      _scheduleReconnectProbe();
    } else {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    }
  }

  Future<bool> _hasImmediatelyDueWork() async {
    final store = _store;
    if (store == null || !_online || !_foreground || _disposed) {
      return false;
    }
    final now = DateTime.now().toUtc();
    final items = await store.listPendingSyncItems();
    for (final item in items) {
      if (item.status == DraftSyncStatus.queued) {
        return true;
      }
      if (item.status == DraftSyncStatus.waiting &&
          (item.nextAttemptAt == null || !item.nextAttemptAt!.isAfter(now))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _runSync() async {
    final store = _store;
    final scope = _storeScope;
    final epoch = _epoch;
    if (store == null || scope == null || !_online || _disposed) {
      return;
    }
    _setSyncing(true);
    final blockedDrafts = <String>{};
    final idleItems = <String>{};
    try {
      var iterations = 0;
      while (iterations < 200 &&
          !_disposed &&
          _foreground &&
          epoch == _epoch &&
          _online &&
          identical(store, _store)) {
        iterations++;
        final items = await store.listPendingSyncItems();
        if (_disposed ||
            !_foreground ||
            epoch != _epoch ||
            !_online ||
            !identical(store, _store)) {
          break;
        }
        PendingSyncItem? next;
        for (final item in items) {
          if (idleItems.contains(item.id) ||
              blockedDrafts.contains(item.draftId)) {
            continue;
          }
          if (item.status == DraftSyncStatus.queued ||
              item.status == DraftSyncStatus.waiting) {
            next = item;
            break;
          }
        }
        if (next == null) {
          break;
        }
        final now = DateTime.now().toUtc();
        if (next.status == DraftSyncStatus.waiting &&
            next.nextAttemptAt != null &&
            next.nextAttemptAt!.isAfter(now)) {
          _scheduleRetry(next.nextAttemptAt!.difference(now));
          break;
        }
        if (_isStaleAttempt(next.firstAttemptAt, now)) {
          await _safeNeedsReview(
            store,
            next.id,
            errorCode: 'IDEMPOTENCY_WINDOW_EXPIRED',
          );
          idleItems.add(next.id);
          continue;
        }

        DraftAttemptClaim claim;
        try {
          final result = await store.markAttemptStarted(next.id);
          if (result == null) {
            idleItems.add(next.id);
            continue;
          }
          claim = result;
        } on DraftAttemptNotAllowedException {
          idleItems.add(next.id);
          continue;
        } on DraftNeedsReviewException {
          idleItems.add(next.id);
          continue;
        } on DraftNotFoundException {
          idleItems.add(next.id);
          continue;
        } on DraftSubmitInProgressException {
          idleItems.add(next.id);
          continue;
        }
        if (_disposed ||
            !_foreground ||
            epoch != _epoch ||
            !_online ||
            !identical(store, _store)) {
          await _releaseUnsentAttempt(store, claim);
          break;
        }

        try {
          final entry = await _send(claim.started);
          await store.confirmSynced(
            draftId: claim.started.draftId,
            pendingItemId: claim.started.id,
            draftRevision: claim.started.draftRevision,
            serverEntry: entry,
          );
          if (_networkRetries > 0) {
            _cacheNeedsRefreshAfterReconnect = true;
          }
          _networkRetries = 0;
          if (epoch == _epoch && _online && !_disposed) {
            ref.read(diaryRevisionProvider.notifier).bump();
          }
        } on ApiException catch (error) {
          final stop = await _handleSyncError(
            store,
            claim.started,
            error,
            blockedDrafts,
          );
          if (stop) {
            break;
          }
        } on FormatException {
          await _safeBlock(
            store,
            claim.started,
            blockedDrafts,
            errorCode: 'INVALID_DRAFT_REQUEST',
          );
        } on DraftStoreException {
          break;
        }
      }
    } finally {
      _setSyncing(false);
      if (_cacheFuture == null) {
        await _closeRetired();
      }
      await _scheduleNextRetryFromStore(store, epoch);
    }
  }

  Future<void> _releaseUnsentAttempt(
    DraftStore store,
    DraftAttemptClaim claim,
  ) async {
    try {
      await store.releaseAttemptClaim(claim);
    } on Object {
      // A closing store recovers the leftover claim on next open; no HTTP
      // request was started for it.
    }
  }

  Future<Entry> _send(PendingSyncItem item) {
    final repository = ref.read(personalDiaryRepositoryProvider);
    final key = EntryIdempotencyKey.fromValue(item.idempotencyKey);
    if (item.operation == DraftSyncOperation.create) {
      return repository.createEntry(
        request: EntryCreateRequest(
          notebookId: item.notebookId,
          recordDate: IsoDate.parse(item.recordDate),
          title: item.title,
          body: item.body,
        ),
        idempotencyKey: key,
      );
    }
    final entryId = item.entryId;
    final baseVersion = item.baseVersion;
    if (entryId == null || baseVersion == null) {
      throw const FormatException('Update draft is missing its target.');
    }
    return repository.updateEntry(
      id: entryId,
      request: EntryUpdateRequest(
        recordDate: IsoDate.parse(item.recordDate),
        title: item.title,
        body: item.body,
        version: baseVersion,
      ),
      idempotencyKey: key,
    );
  }

  Future<bool> _handleSyncError(
    DraftStore store,
    PendingSyncItem item,
    ApiException error,
    Set<String> blockedDrafts,
  ) async {
    if (error.statusCode == 401 ||
        error.code == ApiErrorCode.unauthenticated ||
        error.code == ApiErrorCode.invalidRefreshToken) {
      await _safeWaiting(store, item.id, 0, error.code);
      return true;
    }
    if (error.code == ApiErrorCode.rateLimited ||
        error.code == ApiErrorCode.serviceUnavailable) {
      final seconds = error.retryAfterSeconds ?? 1;
      await _safeWaiting(store, item.id, seconds, error.code);
      _scheduleRetry(Duration(seconds: seconds));
      return true;
    }
    if (error.code == ApiErrorCode.versionConflict) {
      await _safeConflict(store, item.id, error.code);
      blockedDrafts.add(item.draftId);
      return false;
    }
    if (error.isNetwork) {
      _networkRetries++;
      if (_networkRetries <= _maxNetworkRetries) {
        await _safeWaiting(
          store,
          item.id,
          _networkRetryDelay.inSeconds,
          'NETWORK_ERROR',
        );
        _scheduleRetry(_networkRetryDelay);
      } else {
        await _safeWaiting(store, item.id, 60, 'NETWORK_ERROR');
      }
      return true;
    }
    if (error.statusCode == 500 ||
        error.statusCode == 502 ||
        error.statusCode == 504 ||
        error.code == ApiErrorCode.internalError) {
      await _safeUncertain(store, item.id, error.code);
      return true;
    }
    await _safeBlock(store, item, blockedDrafts, errorCode: error.code);
    return false;
  }

  bool _isStaleAttempt(DateTime? firstAttemptAt, DateTime now) {
    return firstAttemptAt != null &&
        !firstAttemptAt.isAfter(now.subtract(DraftStore.idempotencyWindow));
  }

  Future<void> _safeWaiting(
    DraftStore store,
    String itemId,
    int seconds,
    String code,
  ) async {
    try {
      await store.markWaiting(
        itemId,
        retryAfterSeconds: seconds,
        errorCode: code,
      );
    } on Object {
      // The store can close when the account changes; the next open recovers
      // an interrupted attempt as uncertain.
    }
  }

  Future<void> _safeUncertain(
    DraftStore store,
    String itemId,
    String code,
  ) async {
    try {
      await store.markUncertain(itemId, errorCode: code);
    } on Object {
      // See _safeWaiting.
    }
  }

  Future<void> _safeConflict(
    DraftStore store,
    String itemId,
    String code,
  ) async {
    try {
      await store.markConflict(itemId, errorCode: code);
    } on Object {
      // See _safeWaiting.
    }
  }

  Future<void> _safeBlock(
    DraftStore store,
    PendingSyncItem item,
    Set<String> blockedDrafts, {
    required String errorCode,
  }) async {
    blockedDrafts.add(item.draftId);
    try {
      await store.markBlocked(item.id, errorCode: errorCode);
    } on Object {
      // See _safeWaiting.
    }
  }

  Future<void> _safeNeedsReview(
    DraftStore store,
    String itemId, {
    required String errorCode,
  }) async {
    try {
      await store.markNeedsReview(itemId, errorCode: errorCode);
    } on Object {
      // See _safeWaiting.
    }
  }

  void _setSyncing(bool syncing) {
    if (_disposed) {
      return;
    }
    state = DraftSessionState(
      status: state.status,
      store: state.store,
      syncing: syncing,
      error: state.error,
    );
  }

  Future<void> _scheduleNextRetryFromStore(DraftStore store, int epoch) async {
    if (_disposed ||
        !_foreground ||
        !_online ||
        epoch != _epoch ||
        !identical(store, _store)) {
      return;
    }
    try {
      final items = await store.listPendingSyncItems();
      DateTime? earliest;
      for (final item in items) {
        if (item.status != DraftSyncStatus.waiting ||
            item.nextAttemptAt == null) {
          continue;
        }
        if (earliest == null || item.nextAttemptAt!.isBefore(earliest)) {
          earliest = item.nextAttemptAt;
        }
      }
      if (earliest == null) {
        return;
      }
      _scheduleRetry(earliest.difference(DateTime.now().toUtc()));
    } on Object {
      // Closing the account store cancels pending retry scheduling.
    }
  }

  void _scheduleRetry(Duration delay) {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed || !_foreground || !_online) {
      return;
    }
    final safeDelay = delay < const Duration(seconds: 1)
        ? const Duration(seconds: 1)
        : delay;
    _retryTimer = Timer(safeDelay, () {
      _retryTimer = null;
      if (_foreground && _online) {
        unawaited(syncNow());
      }
    });
  }

  void _handleResume() {
    _foreground = true;
    _networkRetries = 0;
    _retryTimer?.cancel();
    _retryTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (_online) {
      unawaited(_resumeAfterBackground());
    }
  }

  void _handlePause() {
    _foreground = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }
}
