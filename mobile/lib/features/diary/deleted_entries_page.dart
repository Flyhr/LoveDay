import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../notebooks/notebook_repository.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_repository.dart';
import 'diary_requests.dart';
import 'diary_signals.dart';

class DeletedEntriesPage extends ConsumerStatefulWidget {
  const DeletedEntriesPage({super.key, this.notebookId});

  /// 传入时按该情侣本读取最近删除，并校验本子类型与活跃状态。
  final String? notebookId;

  @override
  ConsumerState<DeletedEntriesPage> createState() => _DeletedEntriesPageState();
}

class _DeletedEntriesPageState extends ConsumerState<DeletedEntriesPage> {
  final ScrollController _scrollController = ScrollController();

  Notebook? _notebook;
  bool _notebookLoading = true;
  bool _notebookUnavailable = false;
  ApiException? _notebookError;
  int _notebookGeneration = 0;
  int? _notebookRetryAfterSeconds;
  int _notebookRetryAfterGeneration = 0;

  List<DeletedEntrySummary> _items = const [];
  String? _nextCursor;
  bool _loading = true;
  bool _refreshing = false;
  bool _loadingMore = false;
  ApiException? _error;
  ApiException? _moreError;
  int _requestGeneration = 0;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;
  int? _moreRetryAfterSeconds;
  int _moreRetryAfterGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadNotebook();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _notebookGeneration++;
      _requestGeneration++;
      setState(() {
        _notebook = null;
        _notebookLoading = true;
        _notebookUnavailable = false;
        _notebookError = null;
        _notebookRetryAfterSeconds = null;
        _items = const [];
        _nextCursor = null;
        _loading = true;
        _refreshing = false;
        _loadingMore = false;
        _error = null;
        _moreError = null;
        _retryAfterSeconds = null;
        _moreRetryAfterSeconds = null;
      });
      _loadNotebook(notify: false);
    });
    ref.listen<int>(diaryRevisionProvider, (previous, next) {
      if (previous == next || !mounted || _notebook == null) {
        return;
      }
      _loadFirst(showInitial: false, notify: false);
    });

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('最近删除')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_notebookLoading) {
      return Center(
        child: Semantics(
          label: '正在加载个人日记本',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      );
    }
    if (_notebook == null) {
      return _notebookErrorView();
    }
    if (_loading) {
      return Center(
        child: Semantics(
          label: '正在加载最近删除',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      );
    }
    if (_items.isEmpty && _error != null) {
      return _errorView(_error!);
    }
    if (_items.isEmpty) {
      return _emptyView();
    }
    return Column(
      children: [
        if (_refreshing)
          const LinearProgressIndicator(
            minHeight: 2,
            color: LoveDayColors.purple,
          ),
        if (_error != null) _errorBanner(_error!),
        Expanded(
          child: RefreshIndicator(
            color: LoveDayColors.purple,
            onRefresh: () => _loadFirst(showInitial: false),
            child: ListView.builder(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: _items.length + 1,
              itemBuilder: (context, index) {
                if (index == _items.length) {
                  return _buildFooter();
                }
                final item = _items[index];
                return _DeletedEntryTile(
                  key: ValueKey('${item.id}:${item.version}'),
                  item: item,
                  onRestored: _removeItem,
                  onGone: _removeItem,
                  onReload: () => _loadFirst(showInitial: false),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyView() {
    return RefreshIndicator(
      color: LoveDayColors.purple,
      onRefresh: () => _loadFirst(showInitial: false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '没有可恢复的日记',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _errorView(ApiException error) {
    return Center(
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
                  error.message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 20),
              if (widget.notebookId != null &&
                  error.code == ApiErrorCode.notFound)
                FilledButton(onPressed: _goBack, child: const Text('返回'))
              else
                RetryActionButton(
                  label: '重试',
                  primary: true,
                  retryAfterSeconds: _retryAfterSeconds,
                  retryAfterGeneration: _retryAfterGeneration,
                  onPressed: () => _loadFirst(showInitial: true),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorBanner(ApiException error) {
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
              error.message,
              style: const TextStyle(color: LoveDayColors.error),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: RetryActionButton(
              label: '重试',
              retryAfterSeconds: _retryAfterSeconds,
              retryAfterGeneration: _retryAfterGeneration,
              onPressed: () => _loadFirst(showInitial: false),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notebookErrorView() {
    final notFound = _notebookError?.code == ApiErrorCode.notFound;
    final message = _notebookUnavailable
        ? '没有可写的个人日记本'
        : _notebookError?.message ?? '无法加载日记本';
    return Center(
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
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 20),
              if (notFound)
                FilledButton(onPressed: _goBack, child: const Text('返回'))
              else
                RetryActionButton(
                  label: '重试',
                  primary: true,
                  retryAfterSeconds: _notebookRetryAfterSeconds,
                  retryAfterGeneration: _notebookRetryAfterGeneration,
                  onPressed: _loadNotebook,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      final notebookId = widget.notebookId;
      context.go(notebookId == null ? '/notebooks' : '/couple/$notebookId');
    }
  }

  Widget _buildFooter() {
    if (_loadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Semantics(
            label: '正在加载更多日记',
            child: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: LoveDayColors.purple,
              ),
            ),
          ),
        ),
      );
    }
    if (_moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                _moreError!.message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: LoveDayColors.error),
              ),
            ),
            RetryActionButton(
              label: '重试',
              retryAfterSeconds: _moreRetryAfterSeconds,
              retryAfterGeneration: _moreRetryAfterGeneration,
              onPressed: _retryLoadMore,
            ),
          ],
        ),
      );
    }
    if (_nextCursor != null && _error == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton(onPressed: _loadMore, child: const Text('加载更多')),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  void _retryLoadMore() {
    if (_moreError == null) {
      return;
    }
    setState(() {
      _moreError = null;
      _moreRetryAfterSeconds = null;
    });
    _loadMore();
  }

  Future<void> _loadNotebook({bool notify = true}) async {
    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!mounted) {
        return;
      }
      setState(() {
        _notebook = null;
        _notebookLoading = false;
        _notebookUnavailable = false;
        _notebookError = const ApiException(
          code: ApiErrorCode.network,
          message: networkUnavailableMessage,
          isNetwork: true,
        );
      });
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_notebookGeneration;
    setState(() {
      _notebookLoading = true;
      _notebookUnavailable = false;
      _notebookError = null;
      _notebookRetryAfterSeconds = null;
    });

    try {
      final notebookId = widget.notebookId;
      if (notebookId != null) {
        final notebook = await ref
            .read(notebookRepositoryProvider)
            .findById(notebookId);
        if (!_isNotebookCurrent(epoch, generation)) {
          return;
        }
        if (notebook == null ||
            notebook.kind != NotebookKind.couple ||
            notebook.status != NotebookStatus.active) {
          setState(() {
            _notebook = null;
            _notebookLoading = false;
            _notebookError = const ApiException(
              code: ApiErrorCode.notFound,
              message: '情侣本不存在或不可恢复',
            );
          });
          return;
        }
        setState(() {
          _notebook = notebook;
          _notebookLoading = false;
        });
        _loadFirst(showInitial: true, notify: false);
        return;
      }

      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = notebook;
        _notebookLoading = false;
      });
      _loadFirst(showInitial: true, notify: false);
    } on PersonalNotebookUnavailable {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = null;
        _notebookLoading = false;
        _notebookUnavailable = true;
      });
    } on ApiException catch (error) {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      setState(() {
        _notebook = null;
        _notebookLoading = false;
        _notebookError = error;
        _notebookRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _notebookRetryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _loadFirst({
    required bool showInitial,
    bool notify = true,
  }) async {
    final notebook = _notebook;
    if (notebook == null) {
      return;
    }
    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (_loading) {
        setState(() {
          _loading = false;
          _error = const ApiException(
            code: ApiErrorCode.network,
            message: networkUnavailableMessage,
            isNetwork: true,
          );
        });
      }
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _error = null;
      _moreError = null;
      _loadingMore = false;
      _retryAfterSeconds = null;
      _moreRetryAfterSeconds = null;
      if (showInitial || _items.isEmpty) {
        _loading = true;
        _nextCursor = null;
      } else {
        _refreshing = true;
      }
    });

    try {
      final page = await ref
          .read(personalDiaryRepositoryProvider)
          .listDeletedEntries(DeletedEntryListQuery(notebookId: notebook.id));
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _items = page.items;
        _nextCursor = page.nextCursor;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      final notebookGone =
          widget.notebookId != null && error.code == ApiErrorCode.notFound;
      setState(() {
        if (notebookGone) {
          _items = const [];
          _nextCursor = null;
        }
        _loading = false;
        _refreshing = false;
        _error = error;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _loadMore({bool notify = true}) async {
    final notebook = _notebook;
    final cursor = _nextCursor;
    if (notebook == null ||
        cursor == null ||
        _loading ||
        _refreshing ||
        _loadingMore ||
        _error != null ||
        _moreError != null ||
        !requireOnlineAction(context, ref, notify: notify)) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    setState(() {
      _loadingMore = true;
      _moreError = null;
      _moreRetryAfterSeconds = null;
    });

    try {
      final page = await ref
          .read(personalDiaryRepositoryProvider)
          .listDeletedEntries(
            DeletedEntryListQuery(notebookId: notebook.id, cursor: cursor),
          );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      final existingIds = _items.map((item) => item.id).toSet();
      final newItems = page.items
          .where((item) => !existingIds.contains(item.id))
          .toList();
      setState(() {
        _items = [..._items, ...newItems];
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      if (error.code == ApiErrorCode.invalidCursor) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('列表已变化，已重新加载')));
        }
        await _loadFirst(showInitial: false);
        return;
      }
      setState(() {
        _loadingMore = false;
        _moreError = error;
        _moreRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _moreRetryAfterGeneration++;
        }
      });
    }
  }

  bool _isNotebookCurrent(int epoch, int generation) {
    return mounted &&
        generation == _notebookGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    if (_scrollController.position.extentAfter < 280) {
      _loadMore(notify: false);
    }
  }

  void _removeItem(DeletedEntrySummary item) {
    if (!mounted) {
      return;
    }
    setState(() {
      _items = _items.where((entry) => entry.id != item.id).toList();
    });
    if (_items.isEmpty) {
      _loadFirst(showInitial: false);
    }
  }
}

class _DeletedEntryTile extends ConsumerStatefulWidget {
  const _DeletedEntryTile({
    super.key,
    required this.item,
    required this.onRestored,
    required this.onGone,
    required this.onReload,
  });

  final DeletedEntrySummary item;
  final ValueChanged<DeletedEntrySummary> onRestored;
  final ValueChanged<DeletedEntrySummary> onGone;
  final VoidCallback onReload;

  @override
  ConsumerState<_DeletedEntryTile> createState() => _DeletedEntryTileState();
}

class _DeletedEntryTileState extends ConsumerState<_DeletedEntryTile> {
  bool _restoring = false;
  EntryIdempotencyKey? _key;
  int? _keyVersion;
  String? _message;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final textTheme = Theme.of(context).textTheme;
    final hasTitle = item.title.isNotEmpty;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: LoveDayColors.warmWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: LoveDayColors.outline.withValues(alpha: 0.38)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  formatChineseDate(item.recordDate),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  formatRemainingDays(item.purgeAfter),
                  style: textTheme.bodyMedium?.copyWith(
                    color: LoveDayColors.mutedInk,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (hasTitle) ...[
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              item.bodyPreview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: hasTitle
                  ? textTheme.bodyMedium?.copyWith(
                      color: LoveDayColors.mutedInk,
                    )
                  : textTheme.bodyLarge,
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _message!,
                  style: const TextStyle(color: LoveDayColors.error),
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: RetryActionButton(
                label: '恢复',
                busy: _restoring,
                retryAfterSeconds: _retryAfterSeconds,
                retryAfterGeneration: _retryAfterGeneration,
                onPressed: _restore,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restore() async {
    if (_restoring || !requireOnlineAction(context, ref)) {
      return;
    }
    final item = widget.item;
    if (_key == null || _keyVersion != item.version) {
      _key = EntryIdempotencyKey.generate();
      _keyVersion = item.version;
    }
    final key = _key!;
    final epoch = ref.read(diarySessionEpochProvider);
    setState(() {
      _restoring = true;
      _message = null;
      _retryAfterSeconds = null;
    });

    try {
      await ref
          .read(personalDiaryRepositoryProvider)
          .restoreEntry(
            id: item.id,
            version: item.version,
            idempotencyKey: key,
          );
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      ref.read(diaryRevisionProvider.notifier).bump();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('日记已恢复')));
      widget.onRestored(item);
    } on ApiException catch (error) {
      if (!mounted || epoch != ref.read(diarySessionEpochProvider)) {
        return;
      }
      _handleError(error);
    }
  }

  void _handleError(ApiException error) {
    final item = widget.item;
    if (error.code == ApiErrorCode.purgeExpired) {
      _finishGone(item, '日记已超过可恢复期限');
      return;
    }
    if (error.code == ApiErrorCode.notFound) {
      _finishGone(item, '日记不存在');
      return;
    }
    if (error.code == ApiErrorCode.entryNotDeleted) {
      _finishGone(item, '日记已恢复');
      return;
    }
    if (error.code == ApiErrorCode.versionConflict) {
      _key = null;
      _keyVersion = null;
      setState(() {
        _restoring = false;
        _message = '内容已更新，请重新加载后再试';
      });
      widget.onReload();
      return;
    }
    if (error.code == ApiErrorCode.idempotencyConflict) {
      _key = null;
      _keyVersion = null;
    }
    if (error.isNetwork) {
      showActionToast(context, networkUnavailableMessage);
    }
    setState(() {
      _restoring = false;
      _message = error.isNetwork
          ? '网络不可用，恢复结果未确认，请重试'
          : error.code == ApiErrorCode.internalError
          ? '服务出现异常，恢复结果未确认，请重试'
          : error.code == ApiErrorCode.idempotencyConflict
          ? '恢复请求已变化，请重新尝试'
          : error.message;
      _retryAfterSeconds = error.retryAfterSeconds;
      if (error.retryAfterSeconds != null) {
        _retryAfterGeneration++;
      }
    });
  }

  void _finishGone(DeletedEntrySummary item, String message) {
    setState(() {
      _restoring = false;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    widget.onGone(item);
  }
}
