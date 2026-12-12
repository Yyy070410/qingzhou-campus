import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/zhengfang_service.dart';
import '../state/app_store.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _editJwxtUrl(BuildContext context, AppStore store) async {
    final ctrl = TextEditingController(text: store.jwxtUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('配置正方教务网址'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: '教务根地址或登录页地址',
            hintText: defaultXcuJwxtUrl,
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ctrl.text = defaultXcuJwxtUrl;
            },
            child: const Text('恢复许昌学院默认'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await store.setJwxtUrl(ctrl.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已更新教务地址为 ${store.jwxtUrl}')),
        );
      }
    }
  }

  Future<void> _pickSemesterStart(BuildContext context, AppStore store) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: store.semesterStartDate,
      firstDate: DateTime(2023),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      await store.setSemesterStartDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    final startStr =
        '${store.semesterStartDate.year}-${store.semesterStartDate.month.toString().padLeft(2, '0')}-${store.semesterStartDate.day.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(title: const Text('设置与账号')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.school_outlined),
                  title: const Text('正方教务系统地址'),
                  subtitle: Text(store.jwxtUrl),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _editJwxtUrl(context, store),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('开学第一周起始日期'),
                  subtitle: Text('$startStr（当前推算第 ${store.currentWeek} 周）'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pickSemesterStart(context, store),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: const Text('正方教务登录态'),
                  subtitle: Text(store.zhengfang.loggedIn ? '已连接' : '未登录'),
                  trailing: store.zhengfang.loggedIn
                      ? TextButton(
                          onPressed: store.logoutZhengfang,
                          child: const Text('退出'),
                        )
                      : null,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: const Text('超星学习通登录态'),
                  subtitle: Text(store.chaoxing.loggedIn
                      ? '已连接（${store.cxProfile?.name ?? ""}）'
                      : '未登录'),
                  trailing: store.chaoxing.loggedIn
                      ? TextButton(
                          onPressed: store.logoutChaoxing,
                          child: const Text('退出'),
                        )
                      : null,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: const Text('购物平台凭证（仅存本机加密区）'),
                  subtitle: Text(
                    '淘宝：${store.tbCookie.isNotEmpty ? "已绑定" : "未绑定"} · '
                    '拼多多：${store.pddCookie.isNotEmpty ? "已绑定" : "未绑定"} · '
                    '京东：${store.jdCookie.isNotEmpty ? "已绑定" : "未绑定"}',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.delete_forever, color: Colors.red),
              title: const Text('清除全部本地缓存与登录凭证',
                  style: TextStyle(color: Colors.red)),
              onTap: () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('确认清除？'),
                    content: const Text('将清空本地缓存的课表、成绩、作业与所有平台 Cookie。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('确认清除'),
                      ),
                    ],
                  ),
                );
                if (yes == true) {
                  await store.clearAllData();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已清空全部本地数据')),
                    );
                  }
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              '轻舟校园 v2.0 · 纯本地直连架构 · MIT 开源\n所有账号与 Cookie 仅保存在您的设备本地，不经过任何第三方服务器',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black45),
            ),
          ),
        ],
      ),
    );
  }
}
