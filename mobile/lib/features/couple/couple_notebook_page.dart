import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_entry_list.dart';
import '../diary/diary_models.dart';
import '../diary/diary_signals.dart';
import '../notebooks/notebook_repository.dart';

enum _CoupleMenuAction { calendar, deleted }

class CoupleNotebookPage extends ConsumerStatefulWidget {
  const CoupleNotebookPage({super.key, required this.notebookId});

  final String notebookId;

  @override
  ConsumerState<CoupleNotebookPage> createState() => _CoupleNotebookPageState();
}

class _CoupleNotebookPageState extends ConsumerState<CoupleNotebookPage> {
  Notebook? _notebook;
  bool _loading = true;
  ApiException? _error;
  int _requestGeneration = 0;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;
  bool _navigating = false;

  bool get _archived => _notebook?.status == NotebookStatus.archived;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadNotebook();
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
      setState(() {
        _notebook = null;
        _loading = true;
        _error = null;
        _retryAfterSeconds = null;
        _navigating = false;
      });
      _loadNotebook(notify: false);
    });

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(
        title: Text(_archived ? '已归档情侣本' : '情侣本'),
        actions: [
          PopupMenuButton<_CoupleMenuAction>(
            tooltip: '更多',
            enabled: _notebook != null,
            onSelected: _handleMenu,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _CoupleMenuAction.calendar,
                child: Text('月历'),
              ),
              if (!_archived)
                const PopupMenuItem(
                  value: _CoupleMenuAction.deleted,
                  child: Text('最近删除'),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(child: _body()),
      floatingActionButton: _notebook == null || _archived
          ? null
          : FloatingActionButton.extended(
              onPressed: _createEntry,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('写日记'),
            ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: Semantics(
          label: '正在加载情侣本',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      );
    }
    final notebook = _notebook;
    if (notebook == null) {
      return _errorView();
    }
    return Column(
      children: [
        if (_archived)
          Container(
            width: double.infinity,
            color: LoveDayColors.fieldFill,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              '已归档，只读',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: LoveDayColors.mutedInk),
            ),
          ),
        Expanded(
          child: DiaryEntryList(
            key: ValueKey('${notebook.id}:${notebook.status.wireValue}'),
            notebookId: notebook.id,
            groupByDate: true,
            onlineOnly: true,
            showAuthor: true,
            emptyMessage: '还没有日记',
            emptyAction: _archived
                ? null
                : FilledButton(
                    onPressed: _createEntry,
                    child: const Text('写第一篇'),
                  ),
            onOpenEntry: _openEntry,
            bottomPadding: _archived ? 24 : 96,
          ),
        ),
      ],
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
                  onPressed: _loadNotebook,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadNotebook({bool notify = true}) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _notebook = null;
      _loading = true;
      _error = null;
      _retryAfterSeconds = null;
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _error = _networkError();
      });
      return;
    }

    try {
      final notebook = await ref
          .read(notebookRepositoryProvider)
          .findById(widget.notebookId);
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (notebook == null || notebook.kind != NotebookKind.couple) {
        setState(() {
          _loading = false;
          _notebook = null;
          _error = const ApiException(
            code: ApiErrorCode.notFound,
            message: '情侣本不存在或已不可访问',
          );
        });
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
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
        _notebook = null;
        _error = error;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: networkUnavailableMessage,
      isNetwork: true,
    );
  }

  Future<void> _handleMenu(_CoupleMenuAction action) async {
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    final location = switch (action) {
      _CoupleMenuAction.calendar => '/couple/${widget.notebookId}/calendar',
      _CoupleMenuAction.deleted => '/couple/${widget.notebookId}/deleted',
    };
    await _pushOnce(location);
  }

  Future<void> _createEntry() async {
    if (!requireOnlineAction(context, ref)) {
      return;
    }
    await _pushOnce('/couple/${widget.notebookId}/new');
  }

  Future<void> _openEntry(EntrySummary entry) {
    return _pushOnce('/couple/${widget.notebookId}/entries/${entry.id}');
  }

  Future<void> _pushOnce(String location) async {
    if (_navigating) {
      return;
    }
    _navigating = true;
    try {
      await context.push(location);
    } finally {
      _navigating = false;
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/notebooks');
    }
  }
}
