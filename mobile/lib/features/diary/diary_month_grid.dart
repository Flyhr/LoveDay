import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'diary_format.dart';
import 'diary_models.dart';

class DiaryMonthGrid extends StatelessWidget {
  const DiaryMonthGrid({
    super.key,
    required this.month,
    required this.counts,
    required this.onSelected,
    this.selectedDate,
    this.today,
    this.showCounts = true,
  });

  final IsoMonth month;
  final Map<IsoDate, int> counts;
  final ValueChanged<IsoDate> onSelected;
  final IsoDate? selectedDate;
  final IsoDate? today;
  final bool showCounts;

  @override
  Widget build(BuildContext context) {
    final dayCount = daysInIsoMonth(month);
    final leading = firstWeekdayOfIsoMonth(month) - 1;
    final totalCells = leading + dayCount;
    final rowCount = (totalCells + 6) ~/ 7;
    const minimumCellWidth = 48.0;
    const cellHeight = 50.0;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.maxWidth;
          final cellWidth = availableWidth / 7 >= minimumCellWidth
              ? availableWidth / 7
              : minimumCellWidth;
          final gridWidth = cellWidth * 7;
          final grid = SizedBox(
            width: gridWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _WeekdayHeader(cellWidth: cellWidth),
                for (var row = 0; row < rowCount; row++)
                  Row(
                    children: [
                      for (var column = 0; column < 7; column++)
                        SizedBox(
                          width: cellWidth,
                          height: cellHeight,
                          child: _buildDayCell(
                            context,
                            row * 7 + column - leading,
                            dayCount,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          );
          if (gridWidth <= availableWidth) {
            return grid;
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: grid,
          );
        },
      ),
    );
  }

  Widget _buildDayCell(BuildContext context, int day, int dayCount) {
    if (day < 1 || day > dayCount) {
      return const SizedBox.shrink();
    }
    final date = isoDateFromParts(month.year, month.month, day);
    final count = showCounts ? counts[date] ?? 0 : 0;
    final isSelected = date == selectedDate;
    final isToday = date == today;
    final countLabel = !showCounts
        ? null
        : count == 0
        ? '无日记'
        : '$count 篇日记';
    final semanticsLabel =
        '${month.month}月$day日${countLabel == null ? '' : '，$countLabel'}'
        '${isToday ? '，今天' : ''}';

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticsLabel,
      onTap: () => onSelected(date),
      child: ExcludeSemantics(
        child: Material(
          color: isSelected
              ? LoveDayColors.purple.withValues(alpha: 0.14)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: isSelected
                  ? LoveDayColors.purpleStrong
                  : isToday
                  ? LoveDayColors.purple
                  : Colors.transparent,
              width: isSelected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelected(date),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$day',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: LoveDayColors.ink,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (showCounts && count > 0)
                  Text(
                    '$count',
                    style: const TextStyle(
                      color: LoveDayColors.purpleStrong,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader({required this.cellWidth});

  final double cellWidth;

  static const _labels = ['一', '二', '三', '四', '五', '六', '日'];
  static const _semantics = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: LoveDayColors.mutedInk, fontWeight: FontWeight.w600);
    return Row(
      children: [
        for (var index = 0; index < 7; index++)
          SizedBox(
            width: cellWidth,
            height: 24,
            child: Semantics(
              label: _semantics[index],
              child: ExcludeSemantics(
                child: Center(child: Text(_labels[index], style: style)),
              ),
            ),
          ),
      ],
    );
  }
}

class DiaryDatePickerDialog extends StatefulWidget {
  const DiaryDatePickerDialog({super.key, required this.initialDate});

  final IsoDate initialDate;

  @override
  State<DiaryDatePickerDialog> createState() => _DiaryDatePickerDialogState();
}

class _DiaryDatePickerDialogState extends State<DiaryDatePickerDialog> {
  late IsoMonth _month;
  IsoDate? _selectedDate;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate;
    _selectedDate = initial;
    _month = isoMonthFromParts(initial.year, initial.month);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '选择日期',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    tooltip: '上个月',
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      formatChineseMonth(_month),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '下个月',
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              DiaryMonthGrid(
                month: _month,
                counts: const {},
                showCounts: false,
                selectedDate: _selectedDate,
                today: todayIsoDate(),
                onSelected: (date) {
                  setState(() {
                    _selectedDate = date;
                  });
                },
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(88, 48),
                    ),
                    onPressed: _selectedDate == null
                        ? null
                        : () => Navigator.of(context).pop(_selectedDate),
                    child: const Text('确定'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _shiftMonth(int offset) {
    setState(() {
      _month = shiftIsoMonth(_month, offset);
      final selected = _selectedDate;
      if (selected != null &&
          (selected.year != _month.year || selected.month != _month.month)) {
        _selectedDate = null;
      }
    });
  }
}
