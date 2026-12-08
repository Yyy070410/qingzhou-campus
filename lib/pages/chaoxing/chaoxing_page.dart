import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/models/chaoxing_models.dart';
import 'package:qingzhou_campus/pages/chaoxing/chaoxing_login_page.dart';
import 'package:qingzhou_campus/providers/chaoxing_provider.dart';

/// 学习通聚合页面：作业 DDL 看板 / 通知中心 / 考试
class ChaoxingPage extends StatefulWidget {
  const ChaoxingPage({super.key});

  @override
  State<ChaoxingPage> createState() => _ChaoxingPageState();
}

class _ChaoxingPageState extends State<ChaoxingPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _onlyPending = true;
  bool _onlyUnread = false;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _openLogin() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ChaoxingLoginPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ChaoxingProvider>(
      builder: (context, provider, _) {
        final syncLabel = provider.lastSyncTime != null
            ? DateFormat('MM-dd HH:mm').format(provider.lastSyncTime!)
            : null;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('学习通'),
                if (provider.isLoggedIn && syncLabel != null)
                  Text(
                    '上次同步 $syncLabel',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
              ],
            ),
            actions: [
              if (provider.isLoggedIn) ...[
                IconButton(
                  tooltip: '同步学习通',
                  onPressed: provider.isSyncing ? null : provider.syncAll,
                  icon: provider.isSyncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_outlined),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'relogin') {
                      await _openLogin();
                    } else if (v == 'logout') {
                      await provider.logout();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'relogin', child: Text('重新登录 / 切换账号')),
                    PopupMenuItem(value: 'logout', child: Text('退出学习通')),
                  ],
                ),
              ],
            ],
            bottom: provider.isLoggedIn
                ? TabBar(
                    controller: _tabController,
                    tabs: [
                      Tab(text: '作业 (${provider.pendingHomeworkCount})'),
                      Tab(text: '通知 (${provider.unreadNoticeCount})'),
                      Tab(text: '考试 (${provider.exams.length})'),
                    ],
                  )
                : null,
          ),
          body: !provider.isLoggedIn
              ? _buildEmpty(context)
              : Column(
                  children: [
                    if (provider.isSyncing &&
                        provider.syncProgressText.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                provider.syncProgressText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (provider.errorMessage != null)
                      MaterialBanner(
                        content: Text(provider.errorMessage!),
                        actions: [
                          TextButton(
                            onPressed: _openLogin,
                            child: const Text('重新登录'),
                          ),
                          TextButton(
                            onPressed: provider.syncAll,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildHomeworkTab(context, provider),
                          _buildNoticesTab(context, provider),
                          _buildExamsTab(context, provider),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.assignment_outlined, size: 52, color: cs.primary),
            const SizedBox(height: 14),
            Text('统筹学习通作业与通知',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '登录后自动汇总各科未交作业截止时间、课程通知与考试安排。',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _openLogin,
              icon: const Icon(Icons.login_outlined),
              label: const Text('连接学习通账号'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeworkTab(BuildContext context, ChaoxingProvider provider) {
    final cs = Theme.of(context).colorScheme;
    final list = _onlyPending
        ? provider.homeworks.where((e) => e.isPending).toList()
        : provider.homeworks;

    return RefreshIndicator(
      onRefresh: provider.syncAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          Row(
            children: [
              FilterChip(
                label: Text('待完成 (${provider.pendingHomeworkCount})'),
                selected: _onlyPending,
                onSelected: (_) => setState(() => _onlyPending = true),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text('全部 (${provider.homeworks.length})'),
                selected: !_onlyPending,
                onSelected: (_) => setState(() => _onlyPending = false),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  provider.isSyncing ? '正在拉取作业...' : '暂无作业数据，下拉刷新同步',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            ...list.map((hw) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: hw.url.startsWith('http')
                        ? () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => _ChaoxingWebDetailPage(
                                  title: hw.title,
                                  url: hw.url,
                                  cookieHeader: provider.cookieHeader,
                                ),
                              ),
                            )
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  hw.courseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: cs.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _badge(context, hw),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(hw.title,
                              style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 12,
                            children: [
                              Text('状态：${hw.status}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant)),
                              if (hw.deadlineText != null)
                                Text('截止：${hw.deadlineText}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: cs.onSurfaceVariant)),
                              if (hw.score != null)
                                Text('得分：${hw.score}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: cs.tertiary)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _badge(BuildContext context, ChaoxingHomeworkItem hw) {
    final cs = Theme.of(context).colorScheme;
    String text;
    Color bg;
    Color fg;
    if (!hw.isPending) {
      text = hw.status;
      bg = cs.surfaceContainerHighest;
      fg = cs.onSurfaceVariant;
    } else if (hw.deadline == null) {
      text = '截止未知';
      bg = cs.surfaceContainerHighest;
      fg = cs.onSurfaceVariant;
    } else {
      final diff = hw.deadline!.difference(DateTime.now());
      if (diff.isNegative) {
        text = '已过期';
        bg = cs.errorContainer;
        fg = cs.onErrorContainer;
      } else if (diff.inHours < 24) {
        text = '剩 ${diff.inHours.clamp(1, 23)} 小时';
        bg = cs.errorContainer;
        fg = cs.onErrorContainer;
      } else if (diff.inDays <= 3) {
        text = '剩 ${diff.inDays} 天';
        bg = cs.tertiaryContainer;
        fg = cs.onTertiaryContainer;
      } else {
        text = '剩 ${diff.inDays} 天';
        bg = cs.secondaryContainer;
        fg = cs.onSecondaryContainer;
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }

  Widget _buildNoticesTab(BuildContext context, ChaoxingProvider provider) {
    final cs = Theme.of(context).colorScheme;
    final kw = _keyword.trim().toLowerCase();
    final list = provider.notices.where((n) {
      if (_onlyUnread && n.isRead) return false;
      if (kw.isNotEmpty) {
        return '${n.title} ${n.content} ${n.sender}'.toLowerCase().contains(kw);
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: provider.syncAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索通知...',
                    prefixIcon: Icon(Icons.search, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _keyword = v),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('未读'),
                selected: _onlyUnread,
                onSelected: (v) => setState(() => _onlyUnread = v),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  provider.isSyncing ? '正在拉取通知...' : '暂无符合条件的通知',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            ...list.map((n) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
                  ),
                  child: ListTile(
                    title: Row(
                      children: [
                        if (!n.isRead)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: cs.error,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            n.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (n.content.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              n.content,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (n.sender.isNotEmpty) n.sender,
                            if (n.sendTime.isNotEmpty) n.sendTime,
                          ].join(' · '),
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                    onTap: () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      builder: (ctx) => DraggableScrollableSheet(
                        expand: false,
                        initialChildSize: 0.6,
                        maxChildSize: 0.9,
                        builder: (_, ctrl) => ListView(
                          controller: ctrl,
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                          children: [
                            Text(n.title,
                                style: Theme.of(ctx).textTheme.titleMedium),
                            const SizedBox(height: 6),
                            Text(
                              [
                                if (n.sender.isNotEmpty) '发布人：${n.sender}',
                                if (n.sendTime.isNotEmpty) n.sendTime,
                              ].join('  |  '),
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                            const Divider(height: 24),
                            SelectableText(
                              n.content.isEmpty ? '（无正文）' : n.content,
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(height: 1.55),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildExamsTab(BuildContext context, ChaoxingProvider provider) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: provider.syncAll,
      child: provider.exams.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 64),
                Center(
                  child: Text(
                    '暂无考试安排，下拉可刷新',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              itemCount: provider.exams.length,
              itemBuilder: (_, i) {
                final ex = provider.exams[i];
                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
                  ),
                  child: ListTile(
                    title: Text(ex.name),
                    subtitle: Text(
                      '时间：${ex.timeRange}\n状态：${ex.status} · ${ex.answerStatus}'
                      '${ex.score.isNotEmpty ? ' · 成绩：${ex.score}' : ''}',
                    ),
                    isThreeLine: true,
                  ),
                );
              },
            ),
    );
  }
}

class _ChaoxingWebDetailPage extends StatefulWidget {
  final String title;
  final String url;
  final String cookieHeader;

  const _ChaoxingWebDetailPage({
    required this.title,
    required this.url,
    required this.cookieHeader,
  });

  @override
  State<_ChaoxingWebDetailPage> createState() => _ChaoxingWebDetailPageState();
}

class _ChaoxingWebDetailPageState extends State<_ChaoxingWebDetailPage> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  Future<void> _sync() async {
    if (widget.cookieHeader.isNotEmpty) {
      try {
        final cm = CookieManager.instance();
        final uri = WebUri(widget.url);
        for (final part in widget.cookieHeader.split(';')) {
          final idx = part.indexOf('=');
          if (idx <= 0) continue;
          final k = part.substring(0, idx).trim();
          final v = part.substring(idx + 1).trim();
          if (k.isNotEmpty) {
            await cm.setCookie(
              url: uri,
              name: k,
              value: v,
              domain: '.chaoxing.com',
            );
          }
        }
      } catch (_) {}
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _ready
          ? InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.url)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
                useHybridComposition: true,
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
