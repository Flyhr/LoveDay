import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/online_action.dart';
import '../../app/retry_action_button.dart';
import '../../app/theme.dart';
import '../../core/network/api_exception.dart';
import '../diary/diary_entry_list.dart';
import '../diary/diary_format.dart';
import '../diary/diary_models.dart';
import '../diary/diary_month_grid.dart';
import '../diary/diary_repository.dart';
import '../diary/diary_requests.dart';
import '../diary/diary_signals.dart';
import '../notebooks/notebook_repository.dart';

class CoupleCalendarPage extends ConsumerStatefulWidget {
  const CoupleCalendarPage({super.key, required this.notebookId});

  final String notebookId;

  @override
  ConsumerState<CoupleCalendarPage> createState() => _CoupleCalendarPageState();
}

class _CoupleCalendarPageState extends ConsumerState<CoupleCalendarPage> {
  Notebook? _notebook;
  bool _loading = true;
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
  String? _openingEntryId;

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
      _notebookGeneration++;
      _calendarGeneration++;
      setState(() {
        _notebook = null;
        _loading = true;
        _notebookError = null;
        _notebookRetryAfterSeconds = null;
        _month = currentIsoMonth();
        _selectedDate = null;
        _calendar = null;
        _calendarLoading = false;
        _calendarError = null;
        _calendarRetryAfterSeconds = null;
        _initialTodaySelected = false;
        _openingEntryId = null;
      });
      _loadNotebook(notify: false);
    });
    ref.listen<int>(diaryRevisionProvider, (previous, next) {
      if (previous == next || !mounted || _notebook == null) {
        return;
      }
      _loadCalendar(notify: false);
    });

    return Scaffold(
      backgroundColor: LoveDayColors.warmWhite,
      appBar: AppBar(title: const Text('情侣月历')),
      body: SafeArea(child: _body()),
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
      return _notebookErrorView();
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
            key: ValueKey(
              '${notebook.id}:${notebook.status.wireValue}:${selectedDate.value}',
            ),
            notebookId: notebook.id,
            date: selectedDate,
            onlineOnly: true,
            showAuthor: true,
            emptyMessage: '这一天还没有日记',
            onOpenEntry: _openEntry,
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
    final notFound = _notebookError?.code == ApiErrorCode.notFound;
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
                  notFound
                      ? '情侣本不存在或已不可访问'
                      : _notebookError?.message ?? '无法加载情侣本',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 20),
              if (notFound)
                FilledButton(
                  onPressed: _returnToNotebook,
                  child: const Text('返回'),
                )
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

  Future<void> _loadNotebook({bool notify = true}) async {
    final epoch = ref.read(diarySessionEpochProvider);
    final generation = ++_notebookGeneration;
    setState(() {
      _loading = true;
      _notebookError = null;
      _notebookRetryAfterSeconds = null;
    });

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _loading = false;
        _notebook = null;
        _notebookError = _networkError();
      });
      return;
    }

    try {
      final notebook = await ref
          .read(notebookRepositoryProvider)
          .findById(widget.notebookId);
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      if (notebook == null || notebook.kind != NotebookKind.couple) {
        setState(() {
          _loading = false;
          _notebook = null;
          _notebookError = const ApiException(
            code: ApiErrorCode.notFound,
            message: '情侣本不存在或已不可访问',
          );
        });
        return;
      }
      setState(() {
        _notebook = notebook;
        _loading = false;
      });
      _loadCalendar(notify: false);
    } on ApiException catch (error) {
      if (!_isNotebookCurrent(epoch, generation)) {
        return;
      }
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
      }
      setState(() {
        _loading = false;
        _notebook = null;
        _notebookError = error;
        _notebookRetryAfterSeconds = error.retryAfterSeconds;
        if (error.retryAfterSeconds != null) {
          _notebookRetryAfterGeneration++;
        }
      });
    }
  }

  Future<void> _loadCalendar({bool notify = true}) async {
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

    if (!requireOnlineAction(context, ref, notify: notify)) {
      if (!_isCalendarCurrent(epoch, generation)) {
        return;
      }
      setState(() {
        _calendarLoading = false;
        _calendarError = _networkError();
      });
      return;
    }

    try {
      final calendar = await ref
          .read(personalDiaryRepositoryProvider)
          .getCalendar(CalendarQuery(notebookId: notebook.id, month: month));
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
      if (mounted && notify && error.isNetwork) {
        showActionToast(context, networkUnavailableMessage);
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

  Future<void> _openEntry(EntrySummary entry) async {
    if (_openingEntryId != null) {
      return;
    }
    _openingEntryId = entry.id;
    try {
      await context.push('/couple/${widget.notebookId}/entries/${entry.id}');
    } finally {
      _openingEntryId = null;
    }
  }

  void _returnToNotebook() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/couple/${widget.notebookId}');
    }
  }

  ApiException _networkError() {
    return const ApiException(
      code: ApiErrorCode.network,
      message: networkUnavailableMessage,
      isNetwork: true,
    );
  }
}
