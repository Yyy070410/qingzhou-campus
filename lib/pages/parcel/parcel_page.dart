import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/models/parcel_models.dart';
import 'package:qingzhou_campus/pages/parcel/parcel_webview_page.dart';
import 'package:qingzhou_campus/providers/parcel_provider.dart';

/// 快递聚合与身份码页面（淘宝 / 京东 / 拼多多 / 菜鸟）
class ParcelPage extends StatefulWidget {
  const ParcelPage({super.key});

  @override
  State<ParcelPage> createState() => _ParcelPageState();
}

class _ParcelPageState extends State<ParcelPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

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

  Future<void> _openIdentity(
    BuildContext context,
    ExpressPlatformConfig cfg, {
    bool forceNative = false,
    bool forceInApp = false,
  }) async {
    final provider = context.read<ParcelProvider>();
    final useNative = forceNative ||
        (!forceInApp &&
            provider.openModeOf(cfg.id) == ParcelOpenMode.nativeApp);

    if (useNative) {
      final ok = await provider.launchDeepLinks(cfg.identityDeepLinks);
      if (ok) return;
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未检测到 ${cfg.name} App，已改用应用内打开')),
      );
    }

    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ParcelWebViewPage(
          config: cfg,
          title: '${cfg.name} · 身份码',
          url: cfg.identityWebUrl,
          fallbackDeepLinks: cfg.identityDeepLinks,
        ),
      ),
    );
  }

  Future<void> _openPending(
    BuildContext context,
    ExpressPlatformConfig cfg, {
    bool forceNative = false,
  }) async {
    final provider = context.read<ParcelProvider>();
    if (forceNative) {
      final ok = await provider.launchDeepLinks(cfg.pendingDeepLinks);
      if (ok) return;
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未检测到 ${cfg.name} App，已改用应用内打开')),
      );
    }

    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ParcelWebViewPage(
          config: cfg,
          title: '${cfg.name} · 待取包裹',
          url: cfg.pendingWebUrl,
          fallbackDeepLinks: cfg.pendingDeepLinks,
        ),
      ),
    );
  }

  Future<void> _importFromClipboard(BuildContext context) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (!context.mounted) return;
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('剪贴板为空，请先复制一条取件短信')),
      );
      return;
    }
    final parsed = ParcelProvider.parsePickupSms(raw);
    if (parsed == null) {
      await _showAddDialog(context, initialNote: raw);
      return;
    }
    await context.read<ParcelProvider>().addRecord(
          LocalPickupRecord(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            code: parsed.code,
            station: parsed.station,
            platformLabel: parsed.platform,
            note: raw,
            createdAt: DateTime.now(),
          ),
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已识别取件码：${parsed.code}（${parsed.station}）')),
    );
  }

  Future<void> _showAddDialog(
    BuildContext context, {
    String initialNote = '',
  }) async {
    final codeCtrl = TextEditingController();
    final stationCtrl = TextEditingController();
    final noteCtrl = TextEditingController(text: initialNote);
    String platform = '淘宝';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('添加取件码'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                    labelText: '取件码',
                    hintText: '例如 12-3-4567',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: stationCtrl,
                  decoration: const InputDecoration(
                    labelText: '驿站 / 快递柜',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: platform,
                  decoration: const InputDecoration(
                    labelText: '平台',
                    border: OutlineInputBorder(),
                  ),
                  items: const ['淘宝', '京东', '拼多多', '菜鸟驿站', '其他']
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setModalState(() => platform = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: '备注（可选）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (codeCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && context.mounted) {
      await context.read<ParcelProvider>().addRecord(
            LocalPickupRecord(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              code: codeCtrl.text.trim(),
              station: stationCtrl.text.trim().isEmpty
                  ? platform
                  : stationCtrl.text.trim(),
              platformLabel: platform,
              note: noteCtrl.text.trim(),
              createdAt: DateTime.now(),
            ),
          );
    }
    codeCtrl.dispose();
    stationCtrl.dispose();
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ParcelProvider>(
      builder: (context, provider, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('快递与身份码'),
            bottom: TabBar(
              controller: _tabController,
              tabs: [
                const Tab(text: '身份码'),
                Tab(text: '待取 (${provider.pendingRecords.length})'),
                const Tab(text: '账号管理'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              _buildIdentityTab(context, provider),
              _buildPendingTab(context, provider),
              _buildAccountsTab(context, provider),
            ],
          ),
        );
      },
    );
  }

  Widget _buildIdentityTab(BuildContext context, ParcelProvider provider) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        ...ExpressPlatformConfig.all.map((cfg) {
          final loggedIn = provider.isPlatformLoggedIn(cfg.id);
          final mode = provider.openModeOf(cfg.id);
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: Color(cfg.colorValue),
                        foregroundColor: Colors.white,
                        child: Text(cfg.monogram),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(cfg.name,
                                    style:
                                        Theme.of(context).textTheme.titleMedium),
                                if (loggedIn) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: cs.secondaryContainer,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '已登录',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                              color: cs.onSecondaryContainer),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              cfg.identityHint,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => provider.toggleOpenMode(cfg.id),
                        child: Text(mode == ParcelOpenMode.nativeApp
                            ? '默认:App'
                            : '默认:内嵌'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () =>
                              _openIdentity(context, cfg, forceInApp: true),
                          icon: const Icon(Icons.qr_code_2_outlined, size: 18),
                          label: const Text('应用内亮码'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              _openIdentity(context, cfg, forceNative: true),
                          icon: const Icon(Icons.open_in_new_outlined, size: 18),
                          label: const Text('唤起 App'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPendingTab(BuildContext context, ParcelProvider provider) {
    final cs = Theme.of(context).colorScheme;
    final platforms = ExpressPlatformConfig.all
        .where((e) => e.platform != ExpressPlatform.cainiao)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Text('电商平台待取快递（点按内嵌查看，长按唤起 App）',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        Row(
          children: platforms.map((cfg) {
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: cfg == platforms.last ? 0 : 8),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _openPending(context, cfg),
                    onLongPress: () =>
                        _openPending(context, cfg, forceNative: true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: Color(cfg.colorValue),
                            foregroundColor: Colors.white,
                            child: Text(cfg.monogram),
                          ),
                          const SizedBox(height: 6),
                          Text(cfg.name),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text('本地取件码清单',
                  style: Theme.of(context).textTheme.titleSmall),
            ),
            TextButton.icon(
              onPressed: () => _importFromClipboard(context),
              icon: const Icon(Icons.content_paste_go_outlined, size: 18),
              label: const Text('剪贴板识别'),
            ),
            IconButton(
              tooltip: '手动添加',
              onPressed: () => _showAddDialog(context),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        if (provider.records.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                '复制快递短信后点「剪贴板识别」，自动提取取件码',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          ...provider.records.map((rec) => Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
                ),
                child: ListTile(
                  leading: Checkbox(
                    value: rec.pickedUp,
                    onChanged: (_) => provider.togglePickedUp(rec.id),
                  ),
                  title: Text(
                    rec.code,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      decoration:
                          rec.pickedUp ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  subtitle: Text('${rec.station} · ${rec.platformLabel}'
                      '${rec.note.isNotEmpty ? '\n${rec.note}' : ''}'),
                  isThreeLine: rec.note.isNotEmpty,
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => provider.deleteRecord(rec.id),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildAccountsTab(BuildContext context, ParcelProvider provider) {
    final cs = Theme.of(context).colorScheme;
    final list = ExpressPlatformConfig.all
        .where((e) => e.platform != ExpressPlatform.cainiao)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Text(
          '登录仅在本机内置浏览器直连三平台官方页面完成，不上传任何隐私数据。',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        ...list.map((cfg) {
          final loggedIn = provider.isPlatformLoggedIn(cfg.id);
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: cs.outlineVariant.withOpacity(0.6)),
            ),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Color(cfg.colorValue),
                foregroundColor: Colors.white,
                child: Text(cfg.monogram),
              ),
              title: Text(cfg.name),
              subtitle: Text(loggedIn ? '本机已登录' : '未登录'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loggedIn)
                    TextButton(
                      onPressed: () => provider.clearPlatformCookies(cfg),
                      child: const Text('退出'),
                    ),
                  FilledButton.tonal(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ParcelWebViewPage(
                          config: cfg,
                          title: '登录 ${cfg.name}',
                          url: cfg.loginUrl,
                          isLoginMode: true,
                        ),
                      ),
                    ),
                    child: Text(loggedIn ? '重登' : '登录'),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
