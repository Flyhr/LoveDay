import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_repository.dart';
import 'diary_requests.dart';
import 'diary_signals.dart';

class DiaryEntryList extends ConsumerStatefulWidget {
  const DiaryEntryList({
    super.key,
    required this.notebookId,
    required this.emptyMessage,
    required this.onOpenEntry,
    this.date,
    this.groupByDate = false,
    this.emptyAction,
    this.bottomPadding = 24,
  });

  final String notebookId;
  final IsoDate? date;
  final bool groupByDate;
  final String emptyMessage;
  final Widget? emptyAction;
  final ValueChanged<EntrySummary> onOpenEntry;
  final double bottomPadding;

  @override
  ConsumerState<DiaryEntryList> createState() => _DiaryEntryListState();
}

class _DiaryEntryListState extends ConsumerState<DiaryEntryList> {
  final ScrollController _scrollController = ScrollController();

  List<EntrySummary> _entries = const [];
  String? _nextCursor;
  bool _initialLoading = true;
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
    ref.listen<int>(diaryRevisionProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _loadFirst(showInitial: false);
    });
    ref.listen<int>(diarySessionEpochProvider, (previous, next) {
      if (previous == next || !mounted) {
        return;
      }
      _requestGeneration++;
      setState(() {
        _entries = const [];
        _nextCursor = null;
        _initialLoading = true;
        _refreshing = false;
        _loadingMore = false;
        _error = null;
        _moreError = null;
      });
    });

    if (_initialLoading) {
      return const _LoadingView();
    }
    if (_entries.isEmpty && _error != null) {
      return _ErrorView(
        error: _error!,
        retryAfterSeconds: _retryAfterSeconds,
        retryAfterGeneration: _retryAfterGeneration,
        onRetry: () => _loadFirst(showInitial: true),
      );
    }
    if (_entries.isEmpty) {
      return _emptyView();
    }

    final rows = _buildRows();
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
              padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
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
                return _EntryCard(
                  entry: row.entry!,
                  onTap: () => widget.onOpenEntry(row.entry!),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  List<_EntryRow> _buildRows() {
    if (!widget.groupByDate) {
      return [for (final entry in _entries) _EntryRow.entry(entry)];
    }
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

  Future<void> _loadFirst({required bool showInitial}) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _error = null;
      _moreError = null;
      _loadingMore = false;
      _retryAfterSeconds = null;
      _moreRetryAfterSeconds = null;
      if (showInitial || _entries.isEmpty) {
        _initialLoading = true;
        _nextCursor = null;
      } else {
        _refreshing = true;
      }
    });

    try {
      final page = await ref
          .read(personalDiaryRepositoryProvider)
          .listEntries(
            EntryListQuery(
              notebookId: widget.notebookId,
              from: widget.date,
              to: widget.date,
            ),
          );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _entries = page.items;
        _nextCursor = page.nextCursor;
        _initialLoading = false;
        _refreshing = false;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _initialLoading = false;
        _refreshing = false;
        _error = error;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null ||
        _initialLoading ||
        _refreshing ||
        _loadingMore ||
        _error != null ||
        _moreError != null) {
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
          .listEntries(
            EntryListQuery(
              notebookId: widget.notebookId,
              from: widget.date,
              to: widget.date,
              cursor: cursor,
            ),
          );
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      final existingIds = _entries.map((entry) => entry.id).toSet();
      final newEntries = page.items
          .where((entry) => !existingIds.contains(entry.id))
          .toList();
      setState(() {
        _entries = [..._entries, ...newEntries];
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
      _loadMore();
    }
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.emptyMessage,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      if (widget.emptyAction != null) ...[
                        const SizedBox(height: 20),
                        widget.emptyAction!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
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

class _EntryCard extends StatelessWidget {
  const _EntryCard({required this.entry, required this.onTap});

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
              if (hasTitle) ...[
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
              ],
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

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        label: '正在加载日记',
        child: const CircularProgressIndicator(color: LoveDayColors.purple),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.error,
    required this.retryAfterSeconds,
    required this.retryAfterGeneration,
    required this.onRetry,
  });

  final ApiException error;
  final int? retryAfterSeconds;
  final int retryAfterGeneration;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
              RetryActionButton(
                label: '重试',
                primary: true,
                retryAfterSeconds: retryAfterSeconds,
                retryAfterGeneration: retryAfterGeneration,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
