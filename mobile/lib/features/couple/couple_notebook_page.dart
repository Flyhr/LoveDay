import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import '../diary/diary_repository.dart';
import '../diary/diary_requests.dart';
import '../diary/diary_signals.dart';

class CoupleNotebookPage extends ConsumerStatefulWidget {
  const CoupleNotebookPage({
    super.key,
    required this.notebookId,
    this.notebook,
  });

  final String notebookId;
  final Notebook? notebook;

  @override
  ConsumerState<CoupleNotebookPage> createState() => _CoupleNotebookPageState();
}

class _CoupleNotebookPageState extends ConsumerState<CoupleNotebookPage> {
  final ScrollController _scrollController = ScrollController();

  List<EntrySummary> _entries = const [];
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
  String? _openingEntryId;

  bool get _archived => widget.notebook?.status == NotebookStatus.archived;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadFirst(showInitial: true);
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
      _requestGeneration++;
      setState(() {
        _entries = const [];
        _nextCursor = null;
        _loading = true;
        _refreshing = false;
        _loadingMore = false;
        _error = null;
        _moreError = null;
        _retryAfterSeconds = null;
        _moreRetryAfterSeconds = null;
        _openingEntryId = null;
      });
      _loadFirst(showInitial: true, notify: false);
    });

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: Text(_archived ? '已归档情侣本' : '情侣本')),
      body: SafeArea(
        child: Column(
          children: [
            if (_archived)
              Container(
                width: double.infinity,
                color: LoveDayColors.fieldFill,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                  '已归档，只读',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: LoveDayColors.mutedInk),
                ),
              ),
            if (_refreshing)
              const LinearProgressIndicator(
                minHeight: 2,
                color: LoveDayColors.purple,
              ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: Semantics(
          label: '正在加载情侣日记',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      );
    }
    if (_entries.isEmpty && _error != null) {
      return _errorView();
    }
    if (_entries.isEmpty) {
      return _emptyView();
    }
    final rows = _buildRows();
    return Column(
      children: [
        if (_error != null) _errorBanner(_error!),
        Expanded(
          child: RefreshIndicator(
            color: LoveDayColors.purple,
            onRefresh: () => _loadFirst(showInitial: false),
            child: ListView.builder(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: rows.length + 1,
              itemBuilder: (context, index) {
                if (index == rows.length) {
                  return _buildFooter();
                }
                final row = rows[index];
                final date = row.date;
                if (date != null) {
                  return _DateHeader(index: index, date: date);
                }
                final entry = row.entry!;
                return _CoupleEntryCard(
                  entry: entry,
                  onTap: () => _openEntry(entry),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  List<_EntryRow> _buildRows() {
    final rows = <_EntryRow>[];
    String? lastDate;
    for (final entry in _entries) {
      if (entry.recordDate.value != lastDate) {
        rows.add(_EntryRow.header(entry.recordDate));
        lastDate = entry.recordDate.value;
      }
      rows.add(_EntryRow.entry(entry));
    }
    return rows;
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
                    '还没有日记',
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

  Widget _errorView() {
    final notFound = _error?.code == ApiErrorCode.notFound;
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
                  notFound ? '情侣本不存在或已不可访问' : _error?.message ?? '无法加载情侣日记',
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
          child: TextButton(
            onPressed: () => _loadMore(notify: true),
            child: const Text('加载更多'),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  Future<void> _loadFirst({
    required bool showInitial,
    bool notify = true,
  }) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _error = null;
      _moreError = null;
      _loadingMore = false;
      _retryAfterSeconds = null;
      _moreRetryAfterSeconds = null;
      if (showInitial || _entries.isEmpty) {
        _loading = true;
        _nextCursor = null;
      } else {
        _refreshing = true;
      }
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = _networkError();
      });
      return;
    }

    try {
      final page = await ref
          .read(personalDiaryRepositoryProvider)
          .listEntries(
            EntryListQuery(notebookId: widget.notebookId, limit: 20),
          );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _entries = page.items
            .where((entry) => entry.notebookId == widget.notebookId)
            .toList();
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
      setState(() {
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

  Future<void> _loadMore({bool notify = false}) async {
    final cursor = _nextCursor;
    if (cursor == null ||
        _loading ||
        _refreshing ||
        _loadingMore ||
        _error != null ||
        _moreError != null) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = _requestGeneration;
    if (!requireOnlineAction(context, ref, notify: notify)) {
      return;
    }
    setState(() {
      _loadingMore = true;
      _moreError = null;
      _moreRetryAfterSeconds = null;
    });

    try {
      final page = await ref
          .read(personalDiaryRepositoryProvider)
          .listEntries(
            EntryListQuery(
              notebookId: widget.notebookId,
              cursor: cursor,
              limit: 20,
            ),
          );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      final existingIds = _entries.map((entry) => entry.id).toSet();
      final newItems = page.items
          .where(
            (entry) =>
                entry.notebookId == widget.notebookId &&
                !existingIds.contains(entry.id),
          )
          .toList();
      setState(() {
        _entries = [..._entries, ...newItems];
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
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

  Future<void> _openEntry(EntrySummary entry) async {
    if (_openingEntryId != null) {
      return;
    }
    _openingEntryId = entry.id;
    try {
      await context.push(
        '/couple/${widget.notebookId}/entries/${entry.id}',
        extra: widget.notebook,
      );
    } finally {
      _openingEntryId = null;
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/notebooks');
    }
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: networkUnavailableMessage,
      isNetwork: true,
    );
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _retryLoadMore() {
    if (_moreError == null) {
      return;
    }
    setState(() {
      _moreError = null;
      _moreRetryAfterSeconds = null;
    });
    _loadMore(notify: true);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    if (_scrollController.position.extentAfter < 280) {
      _loadMore();
    }
  }
}

class _EntryRow {
  const _EntryRow.header(this.date) : entry = null;

  const _EntryRow.entry(this.entry) : date = null;

  final IsoDate? date;
  final EntrySummary? entry;
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.index, required this.date});

  final int index;
  final IsoDate date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: index == 0 ? 8 : 20, bottom: 8),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Container(
              width: 4,
              height: 22,
              decoration: BoxDecoration(
                color: LoveDayColors.purple,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                formatChineseDate(
                  date,
                  includeYear: date.year != DateTime.now().year,
                ),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoupleEntryCard extends StatelessWidget {
  const _CoupleEntryCard({required this.entry, required this.onTap});

  final EntrySummary entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasTitle = entry.title.isNotEmpty;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: LoveDayColors.warmWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: LoveDayColors.outline.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _authorLabel(entry),
                style: textTheme.bodySmall?.copyWith(
                  color: LoveDayColors.mutedInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (hasTitle) ...[
                const SizedBox(height: 6),
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                entry.bodyPreview,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: hasTitle
                    ? textTheme.bodyMedium?.copyWith(
                        color: LoveDayColors.mutedInk,
                        height: 1.45,
                      )
                    : textTheme.bodyLarge?.copyWith(height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _authorLabel(EntrySummary entry) {
  if (entry.isAuthor) {
    return '我';
  }
  final name = entry.authorDisplayName?.trim();
  if (name == null || name.isEmpty) {
    return '对方';
  }
  return name;
}
