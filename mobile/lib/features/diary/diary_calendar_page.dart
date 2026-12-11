import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../drafts/draft_sync_controller.dart';
import 'diary_entry_list.dart';
import 'diary_format.dart';
import 'diary_models.dart';
import 'diary_month_grid.dart';
import 'diary_repository.dart';
import 'diary_requests.dart';
import 'diary_signals.dart';
import 'offline_diary_view.dart';

class DiaryCalendarPage extends ConsumerStatefulWidget {
  const DiaryCalendarPage({super.key});

  @override
  ConsumerState<DiaryCalendarPage> createState() => _DiaryCalendarPageState();
}

class _DiaryCalendarPageState extends ConsumerState<DiaryCalendarPage> {
  Notebook? _notebook;
  bool _loading = true;
  bool _notebookUnavailable = false;
  ApiException? _notebookError;
  int _notebookGeneration = 0;
  int? _notebookRetryAfterSeconds;
  int _notebookRetryAfterGeneration = 0;

  IsoMonth _month = currentIsoMonth();
  IsoDate? _selectedDate;
  Calendar? _calendar;
  bool _calendarLoading = false;
  ApiException? _calendarError;
  int _calendarGeneration = 0;
  int? _calendarRetryAfterSeconds;
  int _calendarRetryAfterGeneration = 0;
  bool _initialTodaySelected = false;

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
      _notebookGeneration++;
      _calendarGeneration++;
      setState(() {
        _notebook = null;
        _loading = true;
        _notebookUnavailable = false;
        _notebookError = null;
        _notebookRetryAfterSeconds = null;
        _month = currentIsoMonth();
        _selectedDate = null;
        _calendar = null;
        _calendarLoading = false;
        _calendarError = null;
        _calendarRetryAfterSeconds = null;
        _initialTodaySelected = false;
      });
    });
    ref.listen<int>(diaryRevisionProvider, (previous, next) {
      if (previous == next || !mounted || _notebook == null) {
        return;
      }
      _loadCalendar();
    });
    ref.listen<DraftAccessStatus>(
      draftSyncControllerProvider.select((session) => session.status),
      (previous, next) {
        if (previous == next || !mounted) {
          return;
        }
        if (_notebook == null) {
          _loadNotebook();
        } else {
          _loadCalendar();
        }
      },
    );

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('月历')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_loading) {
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
    return Column(
      children: [
        _monthHeader(),
        if (_calendarLoading && _calendar != null)
          const LinearProgressIndicator(
            minHeight: 2,
            color: LoveDayColors.purple,
          ),
        if (_calendarError != null && _calendar != null)
          _calendarErrorBanner(_calendarError!),
        _calendarContent(),
        const Divider(height: 1),
        Expanded(child: _daySection()),
      ],
    );
  }

  Widget _monthHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: '上个月',
            onPressed: () => _changeMonth(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                formatChineseMonth(_month),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          IconButton(
            tooltip: '下个月',
            onPressed: () => _changeMonth(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _calendarContent() {
    if (_calendarLoading && _calendar == null) {
      return SizedBox(
        height: 360,
        child: Center(
          child: Semantics(
            label: '正在加载月历',
            child: const CircularProgressIndicator(color: LoveDayColors.purple),
          ),
        ),
      );
    }
    if (_calendar == null) {
      return SizedBox(height: 360, child: _calendarErrorView());
    }
    final counts = <IsoDate, int>{
      for (final day in _calendar!.days) day.date: day.count,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: DiaryMonthGrid(
        month: _month,
        counts: counts,
        selectedDate: _selectedDate,
        today: todayIsoDate(),
        onSelected: _selectDate,
      ),
    );
  }

  Widget _daySection() {
    final notebook = _notebook;
    final selectedDate = _selectedDate;
    if (notebook == null || selectedDate == null) {
      return Center(
        child: Text(
          '选择日期',
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: LoveDayColors.mutedInk),
        ),
      );
    }
    final count = _calendar == null ? null : _countFor(selectedDate);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    formatChineseDate(selectedDate),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (count != null)
                Text(
                  '$count 篇',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: LoveDayColors.mutedInk),
                ),
            ],
          ),
        ),
        Expanded(
          child: DiaryEntryList(
            key: ValueKey('${notebook.id}:${selectedDate.value}'),
            notebookId: notebook.id,
            date: selectedDate,
            emptyMessage: '这一天还没有日记',
            emptyAction: FilledButton(
              onPressed: () => _createForDate(selectedDate),
              child: const Text('写这一天'),
            ),
            onOpenEntry: _openEntry,
            onOpenDraft: _openDraft,
          ),
        ),
      ],
    );
  }

  int _countFor(IsoDate date) {
    final calendar = _calendar;
    if (calendar == null) {
      return 0;
    }
    for (final day in calendar.days) {
      if (day.date == date) {
        return day.count;
      }
    }
    return 0;
  }

  Widget _notebookErrorView() {
    final message = _notebookUnavailable
        ? '没有可写的个人日记本'
        : _notebookError?.message ?? '无法加载个人日记本';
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

  Widget _calendarErrorView() {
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
                  _calendarError?.message ?? '无法加载月历',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 16),
              RetryActionButton(
                label: '重试',
                primary: true,
                retryAfterSeconds: _calendarRetryAfterSeconds,
                retryAfterGeneration: _calendarRetryAfterGeneration,
                onPressed: _loadCalendar,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _calendarErrorBanner(ApiException error) {
    return Container(
      width: double.infinity,
      color: LoveDayColors.error.withValues(alpha: 0.08),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                error.message,
                style: const TextStyle(color: LoveDayColors.error),
              ),
            ),
          ),
          RetryActionButton(
            label: '重试',
            retryAfterSeconds: _calendarRetryAfterSeconds,
            retryAfterGeneration: _calendarRetryAfterGeneration,
            onPressed: _loadCalendar,
          ),
        ],
      ),
    );
  }

  Future<void> _loadNotebook() async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_notebookGeneration;
    setState(() {
      _loading = true;
      _notebookUnavailable = false;
      _notebookError = null;
      _notebookRetryAfterSeconds = null;
    });

    final session = ref.read(draftSyncControllerProvider);
    if (!session.online) {
      final notebook = await _localNotebook();
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
        _notebookError = notebook == null ? _networkError() : null;
      });
      if (notebook != null) {
        _loadCalendar();
      }
      return;
    }

    try {
      final notebook = await ref
          .read(personalDiaryRepositoryProvider)
          .findActivePersonalNotebook();
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
      });
      await ref
          .read(draftSyncControllerProvider.notifier)
          .rememberPersonalNotebook(notebook.id);
      _loadCalendar();
    } on PersonalNotebookUnavailable {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _notebook = null;
        _loading = false;
        _notebookUnavailable = true;
      });
    } on ApiException catch (error) {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      if (error.isNetwork) {
        final notebook = await _localNotebook();
        if (!_isNotebookCurrent(epoch, generation)) {
          return;
        }
        if (notebook != null) {
          setState(() {
            _notebook = notebook;
            _loading = false;
          });
          _loadCalendar();
          return;
        }
      }
      setState(() {
        _notebook = null;
        _loading = false;
        _notebookError = error;
        _notebookRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _notebookRetryAfterGeneration++;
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

  Future<void> _loadCalendar() async {
    final notebook = _notebook;
    if (notebook == null) {
      return;
    }
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_calendarGeneration;
    final month = _month;
    setState(() {
      _calendarLoading = true;
      _calendarError = null;
      _calendarRetryAfterSeconds = null;
    });

    final session = ref.read(draftSyncControllerProvider);
    try {
      Calendar calendar;
      if (!session.online) {
        final local = await _localCalendar(notebook.id);
        if (local == null) {
          throw _networkError();
        }
        calendar = local;
      } else {
        try {
          calendar = await ref
              .read(personalDiaryRepositoryProvider)
              .getCalendar(
                CalendarQuery(notebookId: notebook.id, month: month),
              );
        } on ApiException catch (error) {
          if (!error.isNetwork) {
            rethrow;
          }
          final local = await _localCalendar(notebook.id);
          if (local == null) {
            rethrow;
          }
          calendar = local;
        }
      }
      if (!_isCalendarCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _calendar = calendar;
        _calendarLoading = false;
        _calendarError = null;
        if (!_initialTodaySelected) {
          _initialTodaySelected = true;
          if (_selectedDate == null) {
            final today = todayIsoDate();
            if (today.year == _month.year && today.month == _month.month) {
              _selectedDate = today;
            }
          }
        }
      });
    } on ApiException catch (error) {
      if (!_isCalendarCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _calendarLoading = false;
        _calendarError = error;
        _calendarRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _calendarRetryAfterGeneration++;
        }
      });
    }
  }

  Future<Calendar?> _localCalendar(String notebookId) async {
    final store = ref.read(draftSyncControllerProvider).store;
    if (store == null) {
      return null;
    }
    try {
      final counts = await loadLocalCalendarCounts(
        store,
        notebookId: notebookId,
        month: _month,
      );
      if (counts.isEmpty && !await store.hasCompletedCacheScan(notebookId)) {
        return null;
      }
      final days = [
        for (final entry in counts.entries)
          CalendarDay(date: entry.key, count: entry.value),
      ]..sort((a, b) => a.date.value.compareTo(b.date.value));
      return Calendar(month: _month, days: days);
    } on Object {
      return null;
    }
  }

  bool _isNotebookCurrent(int epoch, int generation) {
    return mounted &&
        generation == _notebookGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  bool _isCalendarCurrent(int epoch, int generation) {
    return mounted &&
        generation == _calendarGeneration &&
        epoch == ref.read(diarySessionEpochProvider);
  }

  void _changeMonth(int offset) {
    setState(() {
      _month = shiftIsoMonth(_month, offset);
      _selectedDate = null;
      _calendar = null;
      _calendarError = null;
      _calendarRetryAfterSeconds = null;
    });
    _loadCalendar();
  }

  void _selectDate(IsoDate date) {
    setState(() {
      _selectedDate = date;
    });
  }

  void _openEntry(EntrySummary entry) {
    context.push('/diary/${entry.id}');
  }

  void _openDraft(String draftId) {
    context.push('/drafts/$draftId');
  }

  void _createForDate(IsoDate date) {
    final uri = Uri(path: '/diary/new', queryParameters: {'date': date.value});
    context.push(uri.toString());
  }
}
