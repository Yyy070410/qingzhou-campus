import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/campus_models.dart';
import '../state/app_store.dart';

const List<int> kCourseColorPalette = [
  0xFFE3F2FD, // 晴空蓝
  0xFFE8F5E9, // 薄荷绿
  0xFFFFF3E0, // 暖杏橙
  0xFFF3E5F5, // 雾紫罗兰
  0xFFE0F7FA, // 冰川青
  0xFFFCE4EC, // 樱花粉
  0xFFEDE7F6, // 薰衣草
  0xFFFFFDE7, // 柠檬黄
];

String _weekdayName(int wd) {
  const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return names[(wd - 1).clamp(0, 6)];
}

/// 打开「新建 / 编辑自定义课程」底部面板
Future<void> showCourseEditorSheet({
  required BuildContext context,
  required AppStore store,
  required int currentViewWeek,
  CourseItem? existing,
  int? initialWeekday,
  int? initialSection,
}) async {
  final schedule = store.activeSchedule;
  final maxSec = schedule.maxSections;
  final totalWeeks = schedule.totalWeeks;

  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final teacherCtrl = TextEditingController(text: existing?.teacher ?? '');
  final locCtrl = TextEditingController(text: existing?.location ?? '');
  final noteCtrl = TextEditingController(text: existing?.note ?? '');

  var weekday = (existing?.weekday ?? initialWeekday ?? DateTime.now().weekday)
      .clamp(1, 7);
  var startSec = (existing?.startSection ?? initialSection ?? 1).clamp(1, maxSec);
  var endSec = (existing?.endSection ??
          (initialSection != null
              ? (initialSection + 1).clamp(startSec, maxSec)
              : (startSec + 1).clamp(startSec, maxSec)))
      .clamp(startSec, maxSec);

  final selectedWeeks = <int>{
    if (existing != null && existing.weeks.isNotEmpty)
      ...existing.weeks.where((w) => w >= 1 && w <= totalWeeks)
    else
      for (var w = 1; w <= (totalWeeks >= 16 ? 16 : totalWeeks); w++) w,
  };

  int? pickedColor = existing?.colorValue ??
      kCourseColorPalette[
          (existing?.name.hashCode.abs() ?? DateTime.now().second) %
              kCourseColorPalette.length];

  String? errText;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        void selectPreset(String mode) {
          setSheet(() {
            selectedWeeks.clear();
            final cap16 = totalWeeks >= 16 ? 16 : totalWeeks;
            if (mode == '16') {
              for (var w = 1; w <= cap16; w++) {
                selectedWeeks.add(w);
              }
            } else if (mode == 'all') {
              for (var w = 1; w <= totalWeeks; w++) {
                selectedWeeks.add(w);
              }
            } else if (mode == 'odd') {
              for (var w = 1; w <= cap16; w += 2) {
                selectedWeeks.add(w);
              }
            } else if (mode == 'even') {
              for (var w = 2; w <= cap16; w += 2) {
                selectedWeeks.add(w);
              }
            } else if (mode == 'current') {
              selectedWeeks.add(currentViewWeek.clamp(1, totalWeeks));
            }
          });
        }

        Future<void> handleSave() async {
          final cleanName = nameCtrl.text.trim();
          if (cleanName.isEmpty) {
            setSheet(() => errText = '请填写课程名称');
            return;
          }
          if (selectedWeeks.isEmpty) {
            setSheet(() => errText = '请至少选择 1 个上课周次');
            return;
          }
          final sortedWeeks = selectedWeeks.toList()..sort();
          final item = CourseItem(
            id: existing?.id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
            name: cleanName,
            teacher: teacherCtrl.text.trim(),
            location: locCtrl.text.trim(),
            weekday: weekday,
            startSection: startSec,
            endSection: endSec,
            weeks: sortedWeeks,
            weeksRaw: CourseItem.formatWeeksLabel(sortedWeeks),
            jcRaw: '$startSec-$endSec节',
            isCustom: true,
            colorValue: pickedColor,
            note: noteCtrl.text.trim(),
          );
          await store.upsertCourse(item);
          if (ctx.mounted) Navigator.of(ctx).pop();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(existing == null ? '已添加课程「$cleanName」' : '已保存课程修改'),
              ),
            );
          }
        }

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.84,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          builder: (ctx, scrollCtrl) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
              children: [
                Row(
                  children: [
                    Text(
                      existing == null ? '添加自定义课程' : '编辑课程',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: handleSave,
                      child: const Text('保存'),
                    ),
                  ],
                ),
                if (errText != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    errText!,
                    style: const TextStyle(color: Colors.red, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '课程 / 事项名称 *',
                    hintText: '如：高等数学 / 考研自习 / 社团例会',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: locCtrl,
                        decoration: const InputDecoration(
                          labelText: '地点 / 教室',
                          hintText: '如：弘毅楼 302',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: teacherCtrl,
                        decoration: const InputDecoration(
                          labelText: '教师 / 负责人',
                          hintText: '选填',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: weekday,
                        decoration: const InputDecoration(
                          labelText: '星期',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (var d = 1; d <= 7; d++)
                            DropdownMenuItem(
                              value: d,
                              child: Text(_weekdayName(d)),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheet(() => weekday = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: startSec,
                        decoration: const InputDecoration(
                          labelText: '开始节',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (var s = 1; s <= maxSec; s++)
                            DropdownMenuItem(value: s, child: Text('第 $s 节')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setSheet(() {
                              startSec = v;
                              if (endSec < startSec) endSec = startSec;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: endSec,
                        decoration: const InputDecoration(
                          labelText: '结束节',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (var s = startSec; s <= maxSec; s++)
                            DropdownMenuItem(value: s, child: Text('第 $s 节')),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheet(() => endSec = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Text(
                      '上课周次',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        CourseItem.formatWeeksLabel(selectedWeeks.toList()),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ActionChip(
                      label: const Text('1-16周', style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => selectPreset('16'),
                    ),
                    ActionChip(
                      label: const Text('全部周', style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => selectPreset('all'),
                    ),
                    ActionChip(
                      label: const Text('单周', style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => selectPreset('odd'),
                    ),
                    ActionChip(
                      label: const Text('双周', style: TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => selectPreset('even'),
                    ),
                    ActionChip(
                      label: Text('仅第$currentViewWeek周',
                          style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => selectPreset('current'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var w = 1; w <= totalWeeks; w++)
                      InkWell(
                        onTap: () {
                          setSheet(() {
                            if (selectedWeeks.contains(w)) {
                              selectedWeeks.remove(w);
                            } else {
                              selectedWeeks.add(w);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 42,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selectedWeeks.contains(w)
                                ? Theme.of(ctx).colorScheme.primary
                                : Colors.grey.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$w',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: selectedWeeks.contains(w)
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  '卡片配色',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final hex in kCourseColorPalette)
                      InkWell(
                        onTap: () => setSheet(() => pickedColor = hex),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Color(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: pickedColor == hex
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Colors.black12,
                              width: pickedColor == hex ? 2.5 : 1,
                            ),
                          ),
                          child: pickedColor == hex
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: Theme.of(ctx).colorScheme.primary,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: '备注（选填）',
                    hintText: '如：带实验报告 / 线上会议号 / 教室变更说明',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// 打开「多课表切换 & 课表个性化设置 & 导入导出」管理面板
Future<void> showScheduleManagerSheet({
  required BuildContext context,
  required AppStore store,
}) async {
  Future<void> promptScheduleName({
    required String title,
    String initial = '',
    required Future<void> Function(String name) onConfirm,
  }) async {
    final ctrl = TextEditingController(text: initial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '课表名称',
            hintText: '如：2026秋主课表 / 考研计划 / 室友课表',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await onConfirm(ctrl.text.trim());
    }
  }

  Future<void> promptImportJson() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('导入分享课表（JSON）'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '粘贴由轻舟校园导出的课表 JSON 文本...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final clip = await Clipboard.getData(Clipboard.kTextPlain);
              if (clip?.text != null) ctrl.text = clip!.text!;
            },
            child: const Text('粘贴剪贴板'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      try {
        final imported = await store.importScheduleFromJson(ctrl.text);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  '已导入课表「${imported.name}」（共 ${imported.courses.length} 门课）'),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('导入失败：$e')),
          );
        }
      }
    }
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (ctx, scrollCtrl) => AnimatedBuilder(
        animation: store,
        builder: (ctx, _) {
          final active = store.activeSchedule;
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                children: [
                  const Text(
                    '自定义课表管理',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () => promptScheduleName(
                      title: '新建空白自定义课表',
                      onConfirm: (name) async {
                        await store.createSchedule(name: name);
                      },
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('新建课表'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final s in store.schedules)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      s.id == active.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: s.id == active.id
                          ? Theme.of(ctx).colorScheme.primary
                          : Colors.black38,
                    ),
                    title: Text(
                      s.name,
                      style: TextStyle(
                        fontWeight: s.id == active.id
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '${s.courses.length} 门课程 · 共 ${s.totalWeeks} 周 · 每天 ${s.maxSections} 节',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => store.switchSchedule(s.id),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '重命名',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => promptScheduleName(
                            title: '重命名课表',
                            initial: s.name,
                            onConfirm: (newName) async {
                              await store.switchSchedule(s.id);
                              await store.updateActiveScheduleConfig(
                                  name: newName);
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: '删除此课表',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () async {
                            final yes = await showDialog<bool>(
                              context: context,
                              builder: (dCtx) => AlertDialog(
                                title: const Text('删除课表？'),
                                content: Text('确定删除「${s.name}」吗？此操作不可撤销。'),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(dCtx).pop(false),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(dCtx).pop(true),
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            );
                            if (yes == true) {
                              await store.deleteSchedule(s.id);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                '当前课表显示与布局',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    SwitchListTile(
                      dense: true,
                      title: const Text('显示周末（周六 / 周日）'),
                      value: active.showWeekend,
                      onChanged: (v) =>
                          store.updateActiveScheduleConfig(showWeekend: v),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      dense: true,
                      title: const Text('叠加显示非本周课程（浅灰提示）'),
                      value: active.showNonCurrentWeek,
                      onChanged: (v) => store.updateActiveScheduleConfig(
                          showNonCurrentWeek: v),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      dense: true,
                      title: const Text('学期总周数'),
                      trailing: DropdownButton<int>(
                        value: active.totalWeeks,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final w in [16, 18, 20, 22, 24, 25, 30])
                            DropdownMenuItem(value: w, child: Text('$w 周')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            store.updateActiveScheduleConfig(totalWeeks: v);
                          }
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      dense: true,
                      title: const Text('每天最大节次数'),
                      trailing: DropdownButton<int>(
                        value: active.maxSections,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final s in [8, 10, 11, 12, 13, 14])
                            DropdownMenuItem(value: s, child: Text('$s 节')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            store.updateActiveScheduleConfig(maxSections: v);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '复制、分享与清空',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => promptScheduleName(
                      title: '复制当前课表为新副本',
                      initial: '${active.name}（副本）',
                      onConfirm: (name) async {
                        await store.createSchedule(
                            name: name, copyCurrent: true);
                      },
                    ),
                    icon: const Icon(Icons.copy_all_outlined, size: 16),
                    label: const Text('复制当前课表'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final jsonStr = store.exportActiveScheduleJson();
                      Clipboard.setData(ClipboardData(text: jsonStr));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('已复制课表分享 JSON，可发给同学直接导入')),
                      );
                    },
                    icon: const Icon(Icons.ios_share, size: 16),
                    label: const Text('导出分享码'),
                  ),
                  OutlinedButton.icon(
                    onPressed: promptImportJson,
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('导入分享课表'),
                  ),
                  if (active.courses.isNotEmpty)
                    TextButton.icon(
                      onPressed: () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('清空当前课表？'),
                            content: Text('将清空「${active.name}」中的全部课程。'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(dCtx).pop(false),
                                child: const Text('取消'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.of(dCtx).pop(true),
                                child: const Text('清空'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true) {
                          await store.clearActiveScheduleCourses();
                        }
                      },
                      icon: const Icon(Icons.cleaning_services_outlined,
                          size: 16, color: Colors.red),
                      label: const Text('清空课程',
                          style: TextStyle(color: Colors.red)),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}
