import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/models/course_item.dart';
import 'package:qingzhou_campus/pages/schedule/course_edit_dialog.dart';
import 'package:qingzhou_campus/pages/schedule/zhengfang_import_page.dart';
import 'package:qingzhou_campus/providers/app_state_provider.dart';
import 'package:qingzhou_campus/providers/schedule_provider.dart';

/// 极简周课表页面（支持 1..12 节网格、手势/按钮切周、正方导入、手动增删改）
class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  static const double _sectionHeight = 60.0;
  static const double _timeColWidth = 42.0;
  static const List<String> _weekdayLabels = [
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  int? _selectedWeek;

  int _effectiveWeek(AppStateProvider appState) {
    final w = _selectedWeek ?? appState.currentWeek;
    return w.clamp(1, appState.totalWeeks);
  }

  Future<void> _openImport() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ZhengfangImportPage()),
    );
  }

  Future<void> _addManualCourse() async {
    final created = await showCourseEditDialog(context);
    if (created != null && mounted) {
      await context.read<ScheduleProvider>().addOrUpdateCourse(created);
    }
  }

  Future<void> _showWeekPicker(AppStateProvider appState) async {
    final current = appState.currentWeek;
    final viewing = _effectiveWeek(appState);

    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('切换周次', style: Theme.of(ctx).textTheme.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    setState(() => _selectedWeek = current);
                    Navigator.pop(ctx);
                  },
                  child: Text('回到本周 (第$current周)'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(appState.totalWeeks, (i) {
                final w = i + 1;
                final isSelected = w == viewing;
                final isThisWeek = w == current;
                return ChoiceChip(
                  label: Text(isThisWeek ? '$w(本周)' : '第$w周'),
                  selected: isSelected,
                  onSelected: (_) {
                    setState(() => _selectedWeek = w);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  void _showCourseDetail(CourseItem course) {
    final cs = Theme.of(context).colorScheme;
    final startStr = kDefaultSectionTimes[course.startSection - 1].start;
    final endStr = kDefaultSectionTimes[course.endSection - 1].end;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(course.name, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            _detailRow(
              Icons.schedule_outlined,
              '周${_weekdayLabels[course.weekday - 1]} 第${course.startSection}-${course.endSection}节 ($startStr - $endStr)',
            ),
            _detailRow(Icons.date_range_outlined, '周次：${course.weeksLabel}'),
            if (course.location.isNotEmpty)
              _detailRow(Icons.location_on_outlined, '地点：${course.location}'),
            if (course.teacher.isNotEmpty)
              _detailRow(Icons.person_outline, '教师：${course.teacher}'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final edited =
                          await showCourseEditDialog(context, initial: course);
                      if (edited != null && mounted) {
                        await context
                            .read<ScheduleProvider>()
                            .addOrUpdateCourse(edited);
                      }
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('编辑'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: cs.error,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await context
                          .read<ScheduleProvider>()
                          .deleteCourse(course.id);
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppStateProvider>();
    final schedule = context.watch<ScheduleProvider>();
    final week = _effectiveWeek(appState);
    final isCurrentWeek = week == appState.currentWeek;
    final weekMonday =
        appState.semesterStartDate.add(Duration(days: (week - 1) * 7));
    final weekCourses = schedule.coursesForWeek(week);
    final cs = Theme.of(context).colorScheme;
    final today = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showWeekPicker(appState),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('第 $week 周'),
                    const Icon(Icons.arrow_drop_down, size: 20),
                    if (!isCurrentWeek)
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '非本周',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: cs.onSecondaryContainer),
                        ),
                      ),
                  ],
                ),
                if (schedule.semesterLabel.isNotEmpty)
                  Text(
                    schedule.semesterLabel,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: '上一周',
            onPressed: week > 1
                ? () => setState(() => _selectedWeek = week - 1)
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: '下一周',
            onPressed: week < appState.totalWeeks
                ? () => setState(() => _selectedWeek = week + 1)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: '从正方教务导入课表',
            onPressed: _openImport,
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            tooltip: '手动添加课程',
            onPressed: _addManualCourse,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          if (schedule.courses.isEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withOpacity(0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '还没有课表数据，可直接连接许昌学院正方教务一键导入。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _openImport,
                    child: const Text('去导入'),
                  ),
                ],
              ),
            ),
          // 星期标题行
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withOpacity(0.5),
                ),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: _timeColWidth,
                  child: Center(
                    child: Text(
                      '${weekMonday.month}月',
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
                ...List.generate(7, (i) {
                  final dayDate = weekMonday.add(Duration(days: i));
                  final isToday = dayDate.year == today.year &&
                      dayDate.month == today.month &&
                      dayDate.day == today.day;
                  return Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      decoration: isToday
                          ? BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            )
                          : null,
                      child: Column(
                        children: [
                          Text(
                            _weekdayLabels[i],
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  fontWeight: isToday
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isToday
                                      ? cs.onPrimaryContainer
                                      : cs.onSurface,
                                ),
                          ),
                          Text(
                            DateFormat('d').format(dayDate),
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: isToday
                                      ? cs.onPrimaryContainer
                                      : cs.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          // 12 节次课表网格
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 20),
              child: SizedBox(
                height: _sectionHeight * 12,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 左侧节次与时间轴
                    SizedBox(
                      width: _timeColWidth,
                      child: Column(
                        children: List.generate(12, (idx) {
                          final t = kDefaultSectionTimes[idx];
                          return Container(
                            height: _sectionHeight,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: cs.outlineVariant.withOpacity(0.25),
                                ),
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${idx + 1}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  t.start,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        fontSize: 9,
                                        color: cs.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ),
                    ),
                    // 右侧 7 列课程区域
                    Expanded(
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          final colWidth = constraints.maxWidth / 7;
                          return Stack(
                            children: [
                              // 背景网格线
                              ...List.generate(
                                12,
                                (idx) => Positioned(
                                  top: idx * _sectionHeight,
                                  left: 0,
                                  right: 0,
                                  height: _sectionHeight,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: cs.outlineVariant
                                              .withOpacity(0.25),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // 课程卡片
                              ...weekCourses.map((course) {
                                final left = (course.weekday - 1) * colWidth;
                                final top =
                                    (course.startSection - 1) * _sectionHeight;
                                final height = course.span * _sectionHeight;
                                final bgColor = Color(
                                  kCoursePaletteColors[course.colorIndex %
                                      kCoursePaletteColors.length],
                                );
                                return Positioned(
                                  left: left + 1.5,
                                  top: top + 1.5,
                                  width: colWidth - 3,
                                  height: height - 3,
                                  child: Material(
                                    color: bgColor.withOpacity(0.9),
                                    borderRadius: BorderRadius.circular(7),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(7),
                                      onTap: () => _showCourseDetail(course),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              course.name,
                                              maxLines: course.span >= 2 ? 3 : 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                height: 1.2,
                                              ),
                                            ),
                                            if (course.location.isNotEmpty &&
                                                course.span >= 2) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                '@${course.location}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withOpacity(0.92),
                                                  fontSize: 9.5,
                                                  height: 1.15,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
