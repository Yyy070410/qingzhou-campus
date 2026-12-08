import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/pages/chaoxing/chaoxing_login_page.dart';
import 'package:qingzhou_campus/pages/schedule/zhengfang_import_page.dart';
import 'package:qingzhou_campus/providers/app_state_provider.dart';
import 'package:qingzhou_campus/providers/chaoxing_provider.dart';
import 'package:qingzhou_campus/providers/schedule_provider.dart';

/// 极简「我的」与设置页面
class MinePage extends StatelessWidget {
  const MinePage({super.key});

  Future<void> _editJwxtUrl(BuildContext context) async {
    final appState = context.read<AppStateProvider>();
    final ctrl = TextEditingController(text: appState.jwxtBaseUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('配置正方教务网址'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://jwglxt.xcu.edu.cn/jwglxt/',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null && context.mounted) {
      await appState.setJwxtBaseUrl(saved);
    }
  }

  Future<void> _pickSemesterStart(BuildContext context) async {
    final appState = context.read<AppStateProvider>();
    final picked = await showDatePicker(
      context: context,
      initialDate: appState.semesterStartDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      helpText: '选择本学期第一周的任意一天（自动对齐周一）',
    );
    if (picked != null && context.mounted) {
      await appState.setSemesterStartDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppStateProvider>();
    final schedule = context.watch<ScheduleProvider>();
    final chaoxing = context.watch<ChaoxingProvider>();
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        children: [
          _sectionTitle(context, '教务与课表'),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: Text(
              schedule.studentName.isNotEmpty
                  ? '${schedule.studentName}（${schedule.studentId}）'
                  : '导入正方教务课表',
            ),
            subtitle: Text(
              schedule.courses.isNotEmpty
                  ? '已保存 ${schedule.courses.length} 节课程 · ${schedule.semesterLabel}'
                  : '支持许昌学院等新版正方教务直连与网页抓取',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ZhengfangImportPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.link_outlined),
            title: const Text('正方教务网址'),
            subtitle: Text(
              appState.jwxtBaseUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.edit_outlined, size: 20),
            onTap: () => _editJwxtUrl(context),
          ),
          ListTile(
            leading: const Icon(Icons.event_outlined),
            title: const Text('开学日期（第一周周一）'),
            subtitle: Text(
              '${DateFormat('yyyy-MM-dd').format(appState.semesterStartDate)}（当前第 ${appState.currentWeek} 周）',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickSemesterStart(context),
          ),
          if (schedule.courses.isNotEmpty)
            ListTile(
              leading: Icon(Icons.delete_sweep_outlined, color: cs.error),
              title: Text('清空本地课表', style: TextStyle(color: cs.error)),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空本地课表？'),
                    content: const Text('清空后可随时重新从正方教务导入。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('确认清空'),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  await schedule.clearAll();
                }
              },
            ),
          const Divider(indent: 16, endIndent: 16),
          _sectionTitle(context, '超星学习通'),
          ListTile(
            leading: const Icon(Icons.assignment_outlined),
            title: Text(
              chaoxing.isLoggedIn
                  ? (chaoxing.profile?.name ?? '学习通已连接')
                  : '未连接学习通',
            ),
            subtitle: Text(
              chaoxing.isLoggedIn
                  ? '待交作业 ${chaoxing.pendingHomeworkCount} · 未读通知 ${chaoxing.unreadNoticeCount}'
                  : '点击登录以同步学习通作业 DDL 与通知',
            ),
            trailing: chaoxing.isLoggedIn
                ? IconButton(
                    tooltip: '退出学习通',
                    icon: const Icon(Icons.logout_outlined),
                    onPressed: chaoxing.logout,
                  )
                : const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChaoxingLoginPage()),
            ),
          ),
          const Divider(indent: 16, endIndent: 16),
          _sectionTitle(context, '外观'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('跟随系统'),
                  icon: Icon(Icons.brightness_auto_outlined),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('浅色'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('深色'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
              ],
              selected: {appState.themeMode},
              onSelectionChanged: (set) {
                if (set.isNotEmpty) {
                  appState.setThemeMode(set.first);
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              '轻舟校园 v1.0.0 · 纯本地运行，不收集任何个人数据',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
      ),
    );
  }
}
