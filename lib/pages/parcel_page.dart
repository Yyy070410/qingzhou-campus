import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/campus_models.dart';
import '../services/parcel_service.dart';
import '../state/app_store.dart';
import '../widgets/code128_widget.dart';
import '../widgets/webview_login_page.dart';

class ParcelPage extends StatefulWidget {
  const ParcelPage({super.key});

  @override
  State<ParcelPage> createState() => _ParcelPageState();
}

class _ParcelPageState extends State<ParcelPage> {
  bool _loadingTb = false;
  bool _loadingPdd = false;
  bool _loadingJd = false;
  final TextEditingController _smsCtrl = TextEditingController();

  @override
  void dispose() {
    _smsCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _loginWebViewAndSave({
    required String title,
    required String loginUrl,
    required List<String> domains,
    required Future<void> Function(String cookie) onSave,
    required Future<void> Function() onRefresh,
  }) async {
    final cookie = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => WebViewPortalPage(
          title: title,
          initialUrl: loginUrl,
          cookieDomains: domains,
          collectCookies: true,
          mobileUa: true,
          hintBanner: '在下方完成登录后，点击右上角「我已登录」，凭证将仅加密保存在本机并自动展示身份码。',
        ),
      ),
    );
    if (cookie == null || cookie.isEmpty) return;
    await onSave(cookie);
    await onRefresh();
  }

  Future<void> _pasteCookieDialog({
    required String title,
    required String current,
    required String hint,
    required Future<void> Function(String cookie) onSave,
    required Future<void> Function() onRefresh,
  }) async {
    final ctrl = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$title · 手动填写凭证'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存并刷新'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await onSave(ctrl.text.trim());
      await onRefresh();
    }
  }

  Future<void> _refreshTaobao() async {
    final store = context.read<AppStore>();
    if (store.tbCookie.isEmpty) {
      _toast('请先登录淘宝账号');
      return;
    }
    setState(() => _loadingTb = true);
    try {
      final res = await store.parcel.queryTaobaoCainiao(store.tbCookie);
      store.setTaobaoResult(res);
    } catch (e) {
      _toast('淘宝/菜鸟拉取失败: $e');
    } finally {
      if (mounted) setState(() => _loadingTb = false);
    }
  }

  Future<void> _refreshPdd() async {
    final store = context.read<AppStore>();
    if (store.pddCookie.isEmpty) {
      _toast('请先登录拼多多账号');
      return;
    }
    setState(() => _loadingPdd = true);
    try {
      final res = await store.parcel.queryPddAll(store.pddCookie);
      store.setPddResult(res);
    } catch (e) {
      _toast('拼多多拉取失败: $e');
    } finally {
      if (mounted) setState(() => _loadingPdd = false);
    }
  }

  Future<void> _refreshJd() async {
    final store = context.read<AppStore>();
    if (store.jdCookie.isEmpty) {
      _toast('请先登录京东账号');
      return;
    }
    setState(() => _loadingJd = true);
    try {
      final res = await store.parcel.queryJdIdentity(store.jdCookie);
      store.setJdResult(res);
    } catch (e) {
      _toast('京东拉取失败: $e');
    } finally {
      if (mounted) setState(() => _loadingJd = false);
    }
  }

  void _openEmbeddedH5(String title, String url, String cookie, String domain) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewPortalPage(
          title: title,
          initialUrl: url,
          collectCookies: false,
          initialCookieHeader: cookie,
          initialCookieDomain: domain,
          mobileUa: true,
        ),
      ),
    );
  }

  Future<void> _parseSmsAndAdd(AppStore store, {bool fromClipboard = false}) async {
    var text = _smsCtrl.text.trim();
    if (fromClipboard) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text?.trim() ?? '';
      _smsCtrl.text = text;
    }
    if (text.isEmpty) {
      _toast('请先粘贴或输入取件短信');
      return;
    }
    final parsed = ParcelService.parsePickupSms(text);
    if (parsed == null) {
      _toast('未能从文本中识别到取件码，请确认包含数字或货架号');
      return;
    }
    await store.addManualPickup(
      ManualPickupCode(
        id: 'pk_${DateTime.now().millisecondsSinceEpoch}',
        code: parsed.code,
        station: parsed.station,
        platform: parsed.platform,
        createdAt: DateTime.now().toString().substring(5, 16),
      ),
    );
    _smsCtrl.clear();
    _toast('已识别取件码 ${parsed.code}（${parsed.station}）');
  }

  Widget _buildPackageList(List<ParcelItem> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text(
          '待取包裹 (${items.length})',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (final p in items)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.pickupCode.isNotEmpty
                            ? '取件码：${p.pickupCode}'
                            : (p.status.isNotEmpty ? p.status : '运输中'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: p.pickupCode.isNotEmpty
                              ? Colors.deepOrange
                              : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${p.station.isNotEmpty ? p.station : p.company} · ${p.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                if (p.pickupCode.isNotEmpty)
                  IconButton(
                    tooltip: '复制取件码',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: p.pickupCode));
                      _toast('已复制取件码 ${p.pickupCode}');
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTaobaoCard(AppStore store) {
    final res = store.tbResult;
    final logged = store.tbCookie.isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.local_shipping, color: Color(0xFFFF6A00)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '淘宝 / 菜鸟身份码',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (logged)
                  IconButton(
                    tooltip: '刷新身份码',
                    onPressed: _loadingTb ? null : _refreshTaobao,
                    icon: _loadingTb
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                TextButton(
                  onPressed: () => _loginWebViewAndSave(
                    title: '淘宝 / 菜鸟登录',
                    loginUrl: VerifiedPlatformUrls.taobaoLogin,
                    domains: const ['taobao.com', 'm.taobao.com', 'h5api.m.taobao.com'],
                    onSave: store.saveTaobaoCookie,
                    onRefresh: _refreshTaobao,
                  ),
                  child: Text(logged ? '重新登录' : '登录'),
                ),
              ],
            ),
            if (!logged)
              const Text(
                '登录后直接在本页渲染菜鸟/淘宝高清条形码与待取包裹，无需跳转购物 App。',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              )
            else ...[
              if (res == null)
                FilledButton.tonalIcon(
                  onPressed: _loadingTb ? null : _refreshTaobao,
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('立即生成菜鸟/淘宝身份码'),
                ),
              if (res?.cainiaoCode != null) ...[
                const SizedBox(height: 8),
                IdentityBarcodeCard(
                  title: '菜鸟驿站身份码',
                  code: res!.cainiaoCode!,
                  subtitle: '官方 MTOP 直出 · 有效期约 ${(res.cainiaoTtlSec ?? 600) ~/ 60} 分钟',
                  accentColor: const Color(0xFF007AFF),
                ),
              ],
              if (res?.taobaoCode != null) ...[
                const SizedBox(height: 8),
                IdentityBarcodeCard(
                  title: '淘宝身份码',
                  code: res!.taobaoCode!,
                  subtitle: '官方 MTOP 直出',
                  accentColor: const Color(0xFFFF6A00),
                ),
              ],
              if (res != null &&
                  res.cainiaoCode == null &&
                  res.taobaoCode == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    res.cainiaoError ?? res.taobaoError ?? '未能获取身份码，请尝试重新登录',
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
              if (res != null) _buildPackageList(res.packages),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _pasteCookieDialog(
                  title: '淘宝/菜鸟',
                  current: store.tbCookie,
                  hint: '粘贴含 cookie2 / _m_h5_tk 的 Cookie',
                  onSave: store.saveTaobaoCookie,
                  onRefresh: _refreshTaobao,
                ),
                child: const Text('手动粘贴 Cookie', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPddCard(AppStore store) {
    final res = store.pddResult;
    final logged = store.pddCookie.isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.inventory_2, color: Color(0xFFE02E24)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '拼多多身份码',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (logged)
                  IconButton(
                    tooltip: '刷新身份码',
                    onPressed: _loadingPdd ? null : _refreshPdd,
                    icon: _loadingPdd
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                TextButton(
                  onPressed: () => _loginWebViewAndSave(
                    title: '拼多多登录',
                    loginUrl: VerifiedPlatformUrls.pddLogin,
                    domains: const ['pinduoduo.net', 'm.pinduoduo.net', 'pinduoduo.com'],
                    onSave: store.savePddCookie,
                    onRefresh: _refreshPdd,
                  ),
                  child: Text(logged ? '重新登录' : '登录'),
                ),
              ],
            ),
            if (!logged)
              const Text(
                '登录后直连拼多多官方接口生成多多驿站条形码与待取件列表，不跳转 App。',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              )
            else ...[
              if (res == null)
                FilledButton.tonalIcon(
                  onPressed: _loadingPdd ? null : _refreshPdd,
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('立即生成拼多多身份码'),
                ),
              if (res?.identityCode != null) ...[
                const SizedBox(height: 8),
                IdentityBarcodeCard(
                  title: '拼多多官方身份码',
                  code: res!.identityCode!,
                  subtitle: res.mobile.isNotEmpty ? '绑定手机：${res.mobile}' : '官方接口直出',
                  accentColor: const Color(0xFFE02E24),
                ),
              ] else if (res?.identityError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    res!.identityError!,
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
              if (res != null) _buildPackageList(res.packages),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _pasteCookieDialog(
                  title: '拼多多',
                  current: store.pddCookie,
                  hint: '粘贴含 PDDAccessToken 的 Cookie 或 Token',
                  onSave: store.savePddCookie,
                  onRefresh: _refreshPdd,
                ),
                child: const Text('手动粘贴 Cookie', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJdCard(AppStore store) {
    final res = store.jdResult;
    final logged = store.jdCookie.isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.local_mall, color: Color(0xFFD92B2B)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '京东快递与身份码',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                if (logged)
                  IconButton(
                    tooltip: '尝试直连刷新',
                    onPressed: _loadingJd ? null : _refreshJd,
                    icon: _loadingJd
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                  ),
                TextButton(
                  onPressed: () => _loginWebViewAndSave(
                    title: '京东登录',
                    loginUrl: VerifiedPlatformUrls.jdLogin,
                    domains: const ['jd.com', 'm.jd.com', 'convenient-h5.jd.com'],
                    onSave: store.saveJdCookie,
                    onRefresh: _refreshJd,
                  ),
                  child: Text(logged ? '重新登录' : '登录'),
                ),
              ],
            ),
            if (res?.ok == true && res?.identityCode != null) ...[
              const SizedBox(height: 8),
              IdentityBarcodeCard(
                title: '京东取件身份码',
                code: res!.identityCode!,
                subtitle: '直连获取',
                accentColor: const Color(0xFFD92B2B),
              ),
            ] else if (res?.message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  res!.message!,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openEmbeddedH5(
                    '京东取件身份码（应用内）',
                    VerifiedPlatformUrls.jdIdentityH5,
                    store.jdCookie,
                    'jd.com',
                  ),
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: const Text('应用内直显京东身份码'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openEmbeddedH5(
                    '京东待取快递（应用内）',
                    VerifiedPlatformUrls.jdParcelsH5,
                    store.jdCookie,
                    'jd.com',
                  ),
                  icon: const Icon(Icons.local_shipping_outlined, size: 16),
                  label: const Text('应用内查京东包裹'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmsCard(AppStore store) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '取件短信智能识别 & 取件码备忘',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _smsCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: '粘贴任意菜鸟/拼多多/京东/丰巢取件短信...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _parseSmsAndAdd(store, fromClipboard: true),
                    icon: const Icon(Icons.content_paste, size: 16),
                    label: const Text('从剪贴板识别'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _parseSmsAndAdd(store),
                    icon: const Icon(Icons.auto_fix_high, size: 16),
                    label: const Text('识别并保存'),
                  ),
                ),
              ],
            ),
            if (store.manualPickups.isNotEmpty) ...[
              const Divider(height: 20),
              for (final item in store.manualPickups)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Checkbox(
                    value: item.picked,
                    onChanged: (_) => store.toggleManualPickup(item.id),
                  ),
                  title: Text(
                    item.code,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      decoration:
                          item.picked ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  subtitle: Text('${item.station} · ${item.platform} · ${item.createdAt}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: item.code));
                          _toast('已复制 ${item.code}');
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () => store.removeManualPickup(item.id),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('快递与身份码'),
        actions: [
          IconButton(
            tooltip: '刷新已登录平台',
            onPressed: () async {
              if (store.tbCookie.isNotEmpty) await _refreshTaobao();
              if (store.pddCookie.isNotEmpty) await _refreshPdd();
              if (store.jdCookie.isNotEmpty) await _refreshJd();
            },
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
        children: [
          _buildTaobaoCard(store),
          const SizedBox(height: 8),
          _buildPddCard(store),
          const SizedBox(height: 8),
          _buildJdCard(store),
          const SizedBox(height: 8),
          _buildSmsCard(store),
        ],
      ),
    );
  }
}
