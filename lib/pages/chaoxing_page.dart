import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_store.dart';
import '../widgets/webview_login_page.dart';

class ChaoxingPage extends StatefulWidget {
  const ChaoxingPage({super.key});

  @override
  State<ChaoxingPage> createState() => _ChaoxingPageState();
}

class _ChaoxingPageState extends State<ChaoxingPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = false;
  bool _onlyPendingHw = true;
  bool _onlyUnreadNotice = false;
  String _noticeKeyword = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openLoginSheet() async {
    final store = context.read<AppStore>();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    Uint8List? qrBytes;
    var qrStatus = '点击生成学习通 App 扫码二维码';
    var busy = false;
    Timer? pollTimer;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> startQr() async {
            pollTimer?.cancel();
            setSheetState(() {
              busy = true;
              qrStatus = '正在获取二维码...';
            });
            try {
              final init = await store.chaoxing.initQrLogin();
              setSheetState(() {
                qrBytes = init.qrBytes;
                qrStatus = '请用手机学习通扫码（自动检测登录状态）';
              });
              pollTimer = Timer.periodic(const Duration(seconds: 2), (t) async {
                try {
                  final res = await store.chaoxing.pollQrStatus();
                  if (!ctx.mounted) {
                    t.cancel();
                    return;
                  }
                  if (res.ok) {
                    t.cancel();
                    await store.persistChaoxingSession(res.profile);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    _toast('学习通扫码登录成功');
                    await _syncAll();
                  } else {
                    setSheetState(() => qrStatus = res.message);
                    if (res.state == 'expired') t.cancel();
                  }
                } catch (_) {}
              });
            } catch (e) {
              setSheetState(() => qrStatus = '获取二维码失败: $e');
            } finally {
              if (ctx.mounted) setSheetState(() => busy = false);
            }
          }

          Future<void> loginPassword() async {
            if (phoneCtrl.text.trim().isEmpty || passCtrl.text.isEmpty) {
              _toast('请输入手机号和密码');
              return;
            }
            pollTimer?.cancel();
            setSheetState(() => busy = true);
            try {
              final res = await store.chaoxing.loginWithPassword(
                phoneCtrl.text.trim(),
                passCtrl.text,
              );
              if (res.ok) {
                await store.persistChaoxingSession(res.profile);
                if (ctx.mounted) Navigator.of(ctx).pop();
                _toast('学习通密码登录成功');
                await _syncAll();
              } else {
                setSheetState(() => qrStatus = res.message);
              }
            } catch (e) {
              setSheetState(() => qrStatus = '登录异常: $e');
            } finally {
              if (ctx.mounted) setSheetState(() => busy = false);
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              18,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '登录超星学习通',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  // 方式 1：手机号 + 密码
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: '学习通手机号',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '密码',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: busy ? null : loginPassword,
                    child: const Text('手机号密码登录'),
                  ),
                  const Divider(height: 24),
                  // 方式 2：扫码登录（双机/平板友好）
                  Row(
                    children: [
                      const Text('方式二：学习通 App 扫码登录',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      OutlinedButton.icon(
                        onPressed: busy ? null : startQr,
                        icon: const Icon(Icons.qr_code, size: 16),
                        label: Text(qrBytes == null ? '生成二维码' : '刷新'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (qrBytes != null)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        color: Colors.white,
                        child: Image.memory(qrBytes!, width: 160, height: 160),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    qrStatus,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    pollTimer?.cancel();
  }

  Future<void> _syncAll() async {
    final store = context.read<AppStore>();
    if (!store.chaoxing.loggedIn) {
      await _openLoginSheet();
      return;
    }
    setState(() => _loading = true);
    try {
      final profile = await store.chaoxing.fetchProfile();
      await store.persistChaoxingSession(profile);
      final hw = await store.chaoxing.fetchAllHomework();
      await store.saveChaoxingHomeworks(hw.items);
      final notices = await store.chaoxing.fetchNotices(limit: 50);
      await store.saveChaoxingNotices(notices);
      _toast('同步完成：${hw.items.length} 项作业，${notices.length} 条通知');
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _toast(msg);
      if (msg.contains('未登录') || msg.contains('失效')) {
        await store.logoutChaoxing();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildHomeworkTab(AppStore store) {
    final list = _onlyPendingHw
        ? store.homeworks.where((h) => h.pending).toList()
        : store.homeworks;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              FilterChip(
                label: Text(
                    '仅看未完成 (${store.homeworks.where((h) => h.pending).length})'),
                selected: _onlyPendingHw,
                onSelected: (v) => setState(() => _onlyPendingHw = v),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _syncAll,
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('一键同步'),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text(store.homeworks.isEmpty
                      ? '登录后点击「一键同步」统筹全部课程作业 DDL'
                      : '当前没有未完成作业'),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final hw = list[i];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        title: Text(
                          hw.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${hw.courseName}'
                          '${hw.deadlineText != null ? '\n截止：${hw.deadlineText}' : ''}'
                          '${hw.score != null ? ' · 得分 ${hw.score}' : ''}',
                        ),
                        isThreeLine: hw.deadlineText != null,
                        trailing: Chip(
                          label: Text(
                            hw.status,
                            style: TextStyle(
                              fontSize: 11,
                              color: hw.pending ? Colors.white : Colors.black87,
                            ),
                          ),
                          backgroundColor: hw.pending
                              ? Colors.deepOrange
                              : Colors.grey.shade200,
                          visualDensity: VisualDensity.compact,
                        ),
                        onTap: hw.url.startsWith('http')
                            ? () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => WebViewPortalPage(
                                      title: hw.title,
                                      initialUrl: hw.url,
                                      mobileUa: false,
                                    ),
                                  ),
                                );
                              }
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildNoticesTab(AppStore store) {
    final kw = _noticeKeyword.trim().toLowerCase();
    final list = store.notices.where((n) {
      if (_onlyUnreadNotice && n.isRead) return false;
      if (kw.isNotEmpty &&
          !n.title.toLowerCase().contains(kw) &&
          !n.content.toLowerCase().contains(kw) &&
          !n.sender.toLowerCase().contains(kw)) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索通知标题 / 发送人 / 内容',
                    prefixIcon: Icon(Icons.search, size: 18),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _noticeKeyword = v),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('未读'),
                selected: _onlyUnreadNotice,
                onSelected: (v) => setState(() => _onlyUnreadNotice = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('暂无匹配通知'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final n = list[i];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(
                          n.isRead
                              ? Icons.mark_email_read_outlined
                              : Icons.mark_email_unread,
                          color: n.isRead ? Colors.black38 : Colors.blue,
                        ),
                        title: Text(
                          n.title,
                          style: TextStyle(
                            fontWeight:
                                n.isRead ? FontWeight.w500 : FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          '${n.sender} · ${n.sendTime}\n${n.content}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        isThreeLine: true,
                        onTap: () {
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(n.title),
                              content: SingleChildScrollView(
                                child: Text(
                                  '发送人：${n.sender}\n时间：${n.sendTime}\n\n${n.content}',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          store.cxProfile != null && store.cxProfile!.name.isNotEmpty
              ? '学习通 · ${store.cxProfile!.name}'
              : '超星学习通',
        ),
        actions: [
          TextButton.icon(
            onPressed: _openLoginSheet,
            icon: Icon(
              store.chaoxing.loggedIn ? Icons.verified_user : Icons.login,
              size: 18,
            ),
            label: Text(store.chaoxing.loggedIn ? '切换账号' : '登录'),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(text: '作业 DDL'),
            Tab(text: '通知中心'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildHomeworkTab(store),
                _buildNoticesTab(store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
