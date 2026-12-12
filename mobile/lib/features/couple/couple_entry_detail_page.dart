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
import '../diary/diary_signals.dart';

class CoupleEntryDetailPage extends ConsumerStatefulWidget {
  const CoupleEntryDetailPage({
    super.key,
    required this.notebookId,
    required this.entryId,
    this.notebook,
  });

  final String notebookId;
  final String entryId;
  final Notebook? notebook;

  @override
  ConsumerState<CoupleEntryDetailPage> createState() =>
      _CoupleEntryDetailPageState();
}

class _CoupleEntryDetailPageState extends ConsumerState<CoupleEntryDetailPage> {
  Entry? _entry;
  bool _loading = true;
  ApiException? _error;
  int _requestGeneration = 0;
  int? _retryAfterSeconds;
  int _retryAfterGeneration = 0;

  bool get _archived => widget.notebook?.status == NotebookStatus.archived;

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
      setState(() {
        _entry = null;
        _loading = true;
        _error = null;
        _retryAfterSeconds = null;
      });
      _loadEntry(showLoading: true, notify: false);
    });

    if (_loading && _entry == null) {
      return Scaffold(
        backgroundColor: LoveDayColors.warmWhite,
        appBar: AppBar(title: const Text('情侣日记')),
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

    final entry = _entry;
    if (entry == null) {
      return _buildErrorScaffold();
    }

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: Text(_archived ? '已归档情侣日记' : '情侣日记')),
      body: SafeArea(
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
                  if (_archived)
                    Text(
                      '只读',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: LoveDayColors.mutedInk),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _authorLabel(entry),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: LoveDayColors.mutedInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
    );
  }

  Widget _buildErrorScaffold() {
    final notFound = _error?.code == ApiErrorCode.notFound;
    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('情侣日记')),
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
                    FilledButton(onPressed: _goBack, child: const Text('返回'))
                  else
                    RetryActionButton(
                      label: '重试',
                      primary: true,
                      retryAfterSeconds: _retryAfterSeconds,
                      retryAfterGeneration: _retryAfterGeneration,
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

  Future<void> _loadEntry({
    required bool showLoading,
    bool notify = true,
  }) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_requestGeneration;
    setState(() {
      if (showLoading) {
        _loading = true;
        _error = null;
        _retryAfterSeconds = null;
      }
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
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
      if (entry.notebookId != widget.notebookId) {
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
        _entry = null;
        _error = error;
        _retryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _retryAfterGeneration++;
        }
      });
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/notebooks');
    }
  }

  bool _isCurrent(int epoch, int generation) {
    return mounted &&
        generation == _requestGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }
}

String _authorLabel(Entry entry) {
  if (entry.isAuthor) {
    return '我';
  }
  final name = entry.authorDisplayName?.trim();
  if (name == null || name.isEmpty) {
    return '对方';
  }
  return name;
}
