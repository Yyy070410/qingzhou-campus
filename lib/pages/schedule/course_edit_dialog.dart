import 'package:flutter/material.dart';
import 'package:qingzhou_campus/models/course_item.dart';
import 'package:qingzhou_campus/services/zhengfang_service.dart';

/// 添加 / 编辑单门课程的弹窗
Future<CourseItem?> showCourseEditDialog(
  BuildContext context, {
  CourseItem? initial,
}) async {
  final nameCtrl = TextEditingController(text: initial?.name ?? '');
  final teacherCtrl = TextEditingController(text: initial?.teacher ?? '');
  final locCtrl = TextEditingController(text: initial?.location ?? '');
  final weeksCtrl = TextEditingController(
    text: initial != null ? initial.weeksLabel : '1-16周',
  );

  int weekday = initial?.weekday ?? 1;
  int startSec = initial?.startSection ?? 1;
  int endSec = initial?.endSection ?? 2;
  int colorIndex = initial?.colorIndex ?? 0;

  final result = await showDialog<CourseItem>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        title: Text(initial == null ? '手动添加课程' : '编辑课程'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '课程名称 *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: locCtrl,
                decoration: const InputDecoration(
                  labelText: '上课地点',
                  hintText: '例如 教A-203',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: teacherCtrl,
                decoration: const InputDecoration(
                  labelText: '授课教师',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                value: weekday,
                decoration: const InputDecoration(
                  labelText: '星期',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('周一')),
                  DropdownMenuItem(value: 2, child: Text('周二')),
                  DropdownMenuItem(value: 3, child: Text('周三')),
                  DropdownMenuItem(value: 4, child: Text('周四')),
                  DropdownMenuItem(value: 5, child: Text('周五')),
                  DropdownMenuItem(value: 6, child: Text('周六')),
                  DropdownMenuItem(value: 7, child: Text('周日')),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => weekday = v);
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: startSec,
                      decoration: const InputDecoration(
                        labelText: '开始节次',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(
                        12,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('第${i + 1}节'),
                        ),
                      ),
                      onChanged: (v) {
                        if (v == null) return;
                        setModalState(() {
                          startSec = v;
                          if (endSec < startSec) endSec = startSec;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: endSec,
                      decoration: const InputDecoration(
                        labelText: '结束节次',
                        border: OutlineInputBorder(),
                      ),
                      items: List.generate(
                        12 - startSec + 1,
                        (i) => DropdownMenuItem(
                          value: startSec + i,
                          child: Text('第${startSec + i}节'),
                        ),
                      ),
                      onChanged: (v) {
                        if (v != null) setModalState(() => endSec = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: weeksCtrl,
                decoration: const InputDecoration(
                  labelText: '上课周次',
                  hintText: '例如 1-16周 或 1-15周(单)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(kCoursePaletteColors.length, (i) {
                  final selected = i == colorIndex;
                  return GestureDetector(
                    onTap: () => setModalState(() => colorIndex = i),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Color(kCoursePaletteColors[i]),
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(
                                color: Theme.of(ctx).colorScheme.onSurface,
                                width: 2.5,
                              )
                            : null,
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              final weeks = ZhengfangService.parseWeeks(weeksCtrl.text);
              Navigator.pop(
                ctx,
                CourseItem(
                  id: initial?.id ??
                      'manual_${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  teacher: teacherCtrl.text.trim(),
                  location: locCtrl.text.trim(),
                  weekday: weekday,
                  startSection: startSec,
                  endSection: endSec,
                  weeks: weeks,
                  colorIndex: colorIndex,
                ),
              );
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );

  nameCtrl.dispose();
  teacherCtrl.dispose();
  locCtrl.dispose();
  weeksCtrl.dispose();
  return result;
}
