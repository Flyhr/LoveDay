import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../drafts/draft_presentation.dart';
import '../drafts/draft_sync_controller.dart';
import 'diary_entry_list.dart';
import 'diary_models.dart';
import 'diary_repository.dart';
import 'diary_signals.dart';

enum _DiaryMenuAction { drafts, calendar, deleted }

class DiaryPage extends ConsumerStatefulWidget {
  const DiaryPage({super.key});

  @override
  ConsumerState<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends ConsumerState<DiaryPage> {
  Notebook? _notebook;
  bool _loading = true;
  bool _unavailable = false;
  ApiException? _error;
  int _requestGeneration = 0;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;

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
        _unavailable = false;
        _error = null;
        _retryAfterSeconds = null;
      });
    });
    ref.listen<DraftAccessStatus>(
      draftSyncControllerProvider.select((session) => session.status),
      (previous, next) {
        if (previous == next || !mounted || _notebook != null) {
          return;
        }
        _loadNotebook();
      },
    );
    final online = ref.watch(
      draftSyncControllerProvider.select((session) => session.online),
    );

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(
        title: const Text('个人日记'),
        actions: [
          IconButton(
            tooltip: '账号',
            onPressed: () => context.push('/account'),
            icon: const Icon(Icons.account_circle_outlined),
          ),
          PopupMenuButton<_DiaryMenuAction>(
            tooltip: '更多',
            onSelected: _handleMenu,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _DiaryMenuAction.drafts,
                child: LocalDraftsButton(label: '本地草稿'),
              ),
              const PopupMenuItem(
                value: _DiaryMenuAction.calendar,
                child: Text('月历'),
              ),
              PopupMenuItem(
                value: _DiaryMenuAction.deleted,
                enabled: online,
                child: const Text('最近删除'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_notebook != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '个人本',
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: LoveDayColors.mutedInk),
                  ),
                ),
              ),
            Expanded(child: _body()),
          ],
        ),
      ),
      floatingActionButton: _notebook == null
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
          label: '正在加载个人日记',
          child: const CircularProgressIndicator(color: LoveDayColors.purple),
        ),
      );
    }
    if (_notebook == null) {
      return _notebookError();
    }
    return DiaryEntryList(
      key: ValueKey(_notebook!.id),
      notebookId: _notebook!.id,
      groupByDate: true,
      emptyMessage: '还没有日记',
      emptyAction: FilledButton(
        onPressed: _createEntry,
        child: const Text('写第一篇'),
      ),
      onOpenEntry: _openEntry,
      onOpenDraft: _openDraft,
      bottomPadding: 96,
    );
  }

  Widget _notebookError() {
    final message = _unavailable
        ? '没有可写的个人日记本'
        : _error?.message ?? '无法加载个人日记本';
    final session = ref.watch(draftSyncControllerProvider);
    final showDrafts = (_error?.isNetwork ?? false) && session.canOpenDrafts;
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
              RetryActionButton(
                label: '重试',
                primary: true,
                retryAfterSeconds: _retryAfterSeconds,
                retryAfterGeneration: _retryAfterGeneration,
                onPressed: _loadNotebook,
              ),
              if (showDrafts) ...[
                const SizedBox(height: 8),
                LocalDraftsButton(label: '查看本地草稿'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadNotebook() async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _unavailable = false;
      _error = null;
      _retryAfterSeconds = null;
    });

    final session = ref.read(draftSyncControllerProvider);
    if (!session.online) {
      final notebook = await _localNotebook();
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
        _error = notebook == null ? _networkError() : null;
      });
      return;
    }

    try {
      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
      });
      await ref
          .read(draftSyncControllerProvider.notifier)
          .rememberPersonalNotebook(notebook.id);
    } on PersonalNotebookUnavailable {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = null;
        _loading = false;
        _unavailable = true;
      });
    } on ApiException catch (error) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      if (error.isNetwork) {
        final notebook = await _localNotebook();
        if (!_isCurrent(epoch, generation)) {
          return;
        }
        if (notebook != null) {
          setState(() {
            _notebook = notebook;
            _loading = false;
          });
          return;
        }
      }
      setState(() {
        _notebook = null;
        _loading = false;
        _error = error;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  Future<Notebook?> _localNotebook() async {
    final store = ref.read(draftSyncControllerProvider).store;
    if (store == null) {
      return null;
    }
    try {
      final id = await store.readLastPersonalNotebookId();
      if (id == null) {
        return null;
      }
      return Notebook(
        id: id,
        kind: NotebookKind.personal,
        status: NotebookStatus.active,
      );
    } on Object {
      return null;
    }
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: '网络不可用，请检查连接后重试',
      isNetwork: true,
    );
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _handleMenu(_DiaryMenuAction action) {
    switch (action) {
      case _DiaryMenuAction.drafts:
        context.push('/drafts');
      case _DiaryMenuAction.calendar:
        context.push('/diary/calendar');
      case _DiaryMenuAction.deleted:
        context.push('/diary/deleted');
    }
  }

  void _createEntry() {
    context.push('/diary/new');
  }

  void _openEntry(EntrySummary entry) {
    context.push('/diary/${entry.id}');
  }

  void _openDraft(String draftId) {
    context.push('/drafts/$draftId');
  }
}
