import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../drafts/draft_presentation.dart';
import '../drafts/draft_store.dart';
import '../drafts/draft_sync_controller.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_repository.dart';
import 'diary_requests.dart';
import 'diary_signals.dart';
import 'offline_diary_view.dart';

class DiaryDetailPage extends ConsumerStatefulWidget {
  const DiaryDetailPage({super.key, required this.entryId});

  final String entryId;

  @override
  ConsumerState<DiaryDetailPage> createState() => _DiaryDetailPageState();
}

class _DiaryDetailPageState extends ConsumerState<DiaryDetailPage> {
  Entry? _entry;
  PendingSyncItem? _pending;
  bool _hasLocalDraft = false;
  bool _offline = false;
  bool _loading = true;
  ApiException? _error;
  int _requestGeneration = 0;
  int? _loadRetryAfterSeconds;
  int _loadRetryAfterGeneration = 0;

  bool _deleting = false;
  EntryIdempotencyKey? _pendingDeleteKey;
  int? _pendingDeleteVersion;
  String? _actionError;
  int? _actionRetryAfterSeconds;
  int _actionRetryAfterGeneration = 0;
  DateTime? _actionBlockedUntil;
  Future<void> Function()? _actionRetry;
  String _actionRetryLabel = '重试';
  bool _ignoreRevision = false;
  bool _skipNextRevision = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadEntry(showLoading: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _requestGeneration++;
      _ignoreRevision = true;
      setState(() {
        _entry = null;
        _pending = null;
        _hasLocalDraft = false;
        _offline = false;
        _loading = true;
        _error = null;
        _loadRetryAfterSeconds = null;
        _deleting = false;
        _pendingDeleteKey = null;
        _pendingDeleteVersion = null;
        _actionError = null;
        _actionRetryAfterSeconds = null;
        _actionBlockedUntil = null;
        _actionRetry = null;
      });
    });
    ref.listen<int>(diaryRevisionProvider, (previous, next) {
      if (previous == next || !mounted || _ignoreRevision) {
        return;
      }
      if (_skipNextRevision) {
        _skipNextRevision = false;
        return;
      }
      _loadEntry(showLoading: _entry == null);
    });
    ref.listen<DraftAccessStatus>(
      draftSyncControllerProvider.select((session) => session.status),
      (previous, next) {
        if (previous == next || !mounted) {
          return;
        }
        _loadEntry(showLoading: _entry == null);
      },
    );

    final entry = _entry;
    if (_loading && entry == null) {
      return Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(title: const Text('日记')),
        body: SafeArea(
          child: Center(
            child: Semantics(
              label: '正在加载日记',
              child: const CircularProgressIndicator(
                color: LoveDayColors.purple,
              ),
            ),
          ),
        ),
      );
    }

    if (entry == null) {
      return _buildErrorScaffold();
    }

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(
        title: const Text('日记'),
        actions: [
          if (entry.isAuthor)
            IconButton(
              tooltip: '编辑',
              onPressed: _deleting ? null : _editEntry,
              icon: const Icon(Icons.edit_outlined),
            ),
          if (entry.isAuthor)
            IconButton(
              tooltip: '删除',
              onPressed: _deleting ? null : _confirmDelete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_deleting)
              const LinearProgressIndicator(
                minHeight: 2,
                color: LoveDayColors.purple,
              ),
            if (_actionError != null) _actionErrorBanner(_actionError!),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              formatChineseDate(entry.recordDate),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        if (_offline)
                          Text(
                            '离线',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: LoveDayColors.mutedInk),
                          ),
                      ],
                    ),
                    if (_hasLocalDraft) ...[
                      const SizedBox(height: 6),
                      Text(
                        draftStatusLabel(_pending),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: draftStatusColor(
                            _pending,
                            LoveDayColors.mutedInk,
                            LoveDayColors.error,
                          ),
                        ),
                      ),
                    ],
                    if (entry.title.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      SelectableText(
                        entry.title,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SelectableText(
                      entry.body,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(height: 1.6),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorScaffold() {
    final notFound = _error?.code == ApiErrorCode.notFound;
    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('日记')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      notFound ? '日记不存在' : _error?.message ?? '无法加载日记',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (notFound)
                    FilledButton(
                      onPressed: () => context.pop(),
                      child: const Text('返回'),
                    )
                  else
                    RetryActionButton(
                      label: '重试',
                      primary: true,
                      retryAfterSeconds: _loadRetryAfterSeconds,
                      retryAfterGeneration: _loadRetryAfterGeneration,
                      onPressed: () => _loadEntry(showLoading: true),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionErrorBanner(String message) {
    final retry = _actionRetry;
    return Container(
      width: double.infinity,
      color: LoveDayColors.error.withValues(alpha: 0.08),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: const TextStyle(color: LoveDayColors.error),
            ),
          ),
          if (retry != null)
            Align(
              alignment: Alignment.centerLeft,
              child: RetryActionButton(
                label: _actionRetryLabel,
                retryAfterSeconds: _actionRetryAfterSeconds,
                retryAfterGeneration: _actionRetryAfterGeneration,
                onPressed: retry,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _loadEntry({required bool showLoading}) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      if (showLoading) {
        _loading = true;
        _error = null;
        _loadRetryAfterSeconds = null;
      } else {
        _actionError = null;
        _actionRetry = null;
      }
    });

    final session = ref.read(draftSyncControllerProvider);
    if (!session.online) {
      if (await _loadLocalEntry(epoch, generation) ||
          !_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _offline = true;
        _error = const ApiException(
          code: ApiErrorCode.network,
          message: networkUnavailableMessage,
          isNetwork: true,
        );
      });
      return;
    }

    try {
      final entry = await ref
          .read(personalDiaryRepositoryProvider)
          .getEntry(widget.entryId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (notebook.id != entry.notebookId) {
        setState(() {
          _loading = false;
          _entry = null;
          _error = const ApiException(
            code: ApiErrorCode.notFound,
            message: '日记不存在',
          );
        });
        return;
      }
      setState(() {
        _entry = entry;
        _pending = null;
        _hasLocalDraft = false;
        _offline = false;
        _loading = false;
        _error = null;
        _actionError = null;
        _actionRetry = null;
        _actionRetryAfterSeconds = null;
        _actionBlockedUntil = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (error.isNetwork && await _loadLocalEntry(epoch, generation)) {
        return;
      }
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (showLoading) {
        setState(() {
          _loading = false;
          _entry = null;
          _error = error;
          _loadRetryAfterSeconds = error.retryAfterSeconds;
          if (error.retryAfterSeconds != null) {
            _loadRetryAfterGeneration++;
          }
        });
        return;
      }
      _setActionError(
        error.message,
        retryAfterSeconds: error.retryAfterSeconds,
        retry: () => _loadEntry(showLoading: false),
        retryLabel: '重新加载',
      );
    } on PersonalNotebookUnavailable {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _entry = null;
        _error = const ApiException(
          code: ApiErrorCode.notFound,
          message: '日记不存在',
        );
      });
    }
  }

  Future<bool> _loadLocalEntry(int epoch, int generation) async {
    final store = ref.read(draftSyncControllerProvider).store;
    if (store == null) {
      return false;
    }
    try {
      final local = await loadLocalEntryDetail(store, widget.entryId);
      if (local == null) {
        return false;
      }
      if (!_isCurrent(epoch, generation)) {
        return true;
      }
      setState(() {
        _entry = local.entry;
        _pending = local.pending;
        _hasLocalDraft = local.hasDraft;
        _offline = true;
        _loading = false;
        _error = null;
        _actionError = null;
        _actionRetry = null;
        _actionBlockedUntil = null;
      });
      return true;
    } on Object {
      return false;
    }
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _editEntry() {
    final entry = _entry;
    if (entry == null) {
      return;
    }
    context.push('/diary/${entry.id}/edit');
  }

  Future<void> _confirmDelete() async {
    if (_deleting || !requireOnlineAction(context, ref) || _isActionBlocked()) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这篇日记？'),
        content: const Text('删除后 30 天内可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: LoveDayColors.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        epoch != ref.read(diarySessionEpochProvider)) {
      return;
    }
    _performDelete();
  }

  Future<void> _performDelete() async {
    final entry = _entry;
    if (entry == null ||
        _deleting ||
        !requireOnlineAction(context, ref) ||
        _isActionBlocked()) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    if (_pendingDeleteKey == null || _pendingDeleteVersion != entry.version) {
      _pendingDeleteKey = EntryIdempotencyKey.generate();
      _pendingDeleteVersion = entry.version;
    }
    final key = _pendingDeleteKey!;
    setState(() {
      _deleting = true;
      _actionError = null;
      _actionRetry = null;
      _actionRetryAfterSeconds = null;
    });

    try {
      await ref
          .read(personalDiaryRepositoryProvider)
          .deleteEntry(
            id: entry.id,
            version: entry.version,
            idempotencyKey: key,
          );
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _pendingDeleteKey = null;
      _ignoreRevision = true;
      ref.read(diaryRevisionProvider.notifier).bump();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('日记已删除')));
      _popIfCurrent();
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _handleDeleteError(error, entry);
    }
  }

  void _handleDeleteError(ApiException error, Entry entry) {
    if (error.code == ApiErrorCode.notFound) {
      _pendingDeleteKey = null;
      _ignoreRevision = true;
      ref.read(diaryRevisionProvider.notifier).bump();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('日记已删除')));
      _popIfCurrent();
      return;
    }
    setState(() {
      _deleting = false;
    });
    if (error.code == ApiErrorCode.versionConflict) {
      _pendingDeleteKey = null;
      _pendingDeleteVersion = null;
      _setActionError(
        '内容已更新，请重新加载后再试',
        retry: () => _loadEntry(showLoading: false),
        retryLabel: '重新加载',
      );
      return;
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      _pendingDeleteKey = null;
      _pendingDeleteVersion = null;
      _setActionError(
        '请求状态已变化，请重试删除',
        retry: _performDelete,
        retryLabel: '重试删除',
      );
      return;
    }
    if (error.code == ApiErrorCode.entryNotDeleted) {
      _pendingDeleteKey = null;
      _pendingDeleteVersion = null;
      _setActionError(
        '日记状态已变化，请重新加载',
        retry: () => _loadEntry(showLoading: false),
        retryLabel: '重新加载',
      );
      return;
    }
    if (error.isNetwork || error.statusCode == 500) {
      if (error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      _skipNextRevision = true;
      ref.read(diaryRevisionProvider.notifier).bump();
      _setActionError(
        error.isNetwork ? '网络不可用，删除结果未确认，请重试' : '服务出现异常，删除结果未确认，请重试',
        retryAfterSeconds: error.retryAfterSeconds,
        retry: _performDelete,
        retryLabel: '重试删除',
      );
      return;
    }
    _setActionError(
      error.message,
      retryAfterSeconds: error.retryAfterSeconds,
      retry: _performDelete,
      retryLabel: '重试删除',
    );
  }

  void _popIfCurrent() {
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) {
      context.pop();
    }
  }

  void _setActionError(
    String message, {
    int? retryAfterSeconds,
    Future<void> Function()? retry,
    String retryLabel = '重试',
  }) {
    setState(() {
      _actionError = message;
      _actionRetryAfterSeconds = retryAfterSeconds;
      _actionBlockedUntil = retryAfterSeconds == null
          ? null
          : DateTime.now().add(Duration(seconds: retryAfterSeconds));
      if (retryAfterSeconds != null) {
        _actionRetryAfterGeneration++;
      }
      _actionRetry = retry;
      _actionRetryLabel = retryLabel;
    });
  }

  bool _isActionBlocked() {
    final blockedUntil = _actionBlockedUntil;
    if (blockedUntil == null || !DateTime.now().isBefore(blockedUntil)) {
      return false;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('请稍后重试')));
    return true;
  }
}
