import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/providers/app_state_provider.dart';
import 'package:qingzhou_campus/providers/schedule_provider.dart';
import 'package:qingzhou_campus/services/zhengfang_service.dart';

/// 正方教务课表导入页（双模式：学号密码一键直连 + 内置网页登录抓取）
class ZhengfangImportPage extends StatefulWidget {
  const ZhengfangImportPage({super.key});

  @override
  State<ZhengfangImportPage> createState() => _ZhengfangImportPageState();
}

class _ZhengfangImportPageState extends State<ZhengfangImportPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();

  bool _obscurePwd = true;
  bool _rememberPwd = true;
  bool _loading = false;
  String _statusText = '';

  // 学年学期选择（登录后可切换重新导入）
  ZhengfangSemesterOptions _semOptions = ZhengfangSemesterOptions.fallback();
  String _selectedXnm = '';
  String _selectedXqm = '';
  String _activeCookie = '';
  String _studentName = '';

  InAppWebViewController? _webCtrl;
  bool _webImporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _selectedXnm = _semOptions.selectedXnm;
    _selectedXqm = _semOptions.selectedXqm;
    _initFields();
  }

  Future<void> _initFields() async {
    _urlCtrl.text = context.read<AppStateProvider>().jwxtBaseUrl;
    final creds = await context.read<ScheduleProvider>().readSavedCredentials();
    if (!mounted) return;
    _userCtrl.text = creds.studentId;
    _pwdCtrl.text = creds.password;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<String> _saveAndGetNormalizedUrl() async {
    final normalized = AppStateProvider.normalizeJwxtUrl(_urlCtrl.text);
    _urlCtrl.text = normalized;
    await context.read<AppStateProvider>().setJwxtBaseUrl(normalized);
    return normalized;
  }

  /// 模式 1：学号 + 密码直连正方导入
  Future<void> _directImport() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _statusText = '正在连接学校正方教务系统...';
    });

    try {
      final baseUrl = await _saveAndGetNormalizedUrl();
      final svc = ZhengfangService();

      final loginRes = await svc.loginWithPassword(
        baseUrl: baseUrl,
        username: _userCtrl.text.trim(),
        password: _pwdCtrl.text,
      );
      _activeCookie = loginRes.cookie;
      _studentName = loginRes.studentName;

      if (!mounted) return;
      await context.read<ScheduleProvider>().saveCredentials(
            studentId: _userCtrl.text.trim(),
            password: _pwdCtrl.text,
            rememberPassword: _rememberPwd,
            studentName: _studentName,
          );

      setState(() => _statusText = '登录成功，正在读取当前学期...');
      final opts = await svc.fetchSemesterOptions(
        baseUrl: baseUrl,
        cookie: _activeCookie,
      );
      _semOptions = opts;
      _selectedXnm = opts.selectedXnm;
      _selectedXqm = opts.selectedXqm;

      setState(() => _statusText = '正在导入课表数据...');
      final res = await svc.fetchSchedule(
        baseUrl: baseUrl,
        cookie: _activeCookie,
        xnm: _selectedXnm,
        xqm: _selectedXqm,
      );

      if (!mounted) return;
      await context.read<ScheduleProvider>().replaceCourses(
            res.courses,
            semesterLabel: res.semesterLabel,
            studentName: _studentName,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导入成功：共 ${res.courses.length} 条课程安排（${res.semesterLabel}）'),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() => _statusText = '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('直连失败：$msg（可切换到上方「网页登录抓取」）')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusText = '';
        });
      }
    }
  }

  /// 模式 2：在已登录的内置浏览器上下文内直接 fetch 正方课表接口
  /// 优势：完全绕过 iOS WKWebView HttpOnly Cookie 限制、验证码、微信扫码和统一身份认证
  Future<void> _webFetchSchedule() async {
    final controller = _webCtrl;
    if (controller == null || _webImporting) return;

    setState(() => _webImporting = true);
    try {
      final baseUrl = await _saveAndGetNormalizedUrl();
      final xnm = _selectedXnm;
      final xqm = _selectedXqm;

      // 在当前 WebView 会话里先查默认学年学期，再 POST xskbcx_cxXsgrkb.html
      const jsBody = r'''
        const indexResp = await fetch(baseUrl + 'kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default', {
          credentials: 'include'
        });
        let targetXnm = fallbackXnm;
        let targetXqm = fallbackXqm;
        if (indexResp.ok) {
          const html = await indexResp.text();
          const doc = new DOMParser().parseFromString(html, 'text/html');
          const xnmEl = doc.getElementById('xnm');
          const xqmEl = doc.getElementById('xqm');
          if (xnmEl && xnmEl.value) targetXnm = xnmEl.value;
          if (xqmEl && xqmEl.value) targetXqm = xqmEl.value;
        }
        const kbResp = await fetch(baseUrl + 'kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151', {
          method: 'POST',
          credentials: 'include',
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'X-Requested-With': 'XMLHttpRequest'
          },
          body: 'xnm=' + encodeURIComponent(targetXnm) + '&xqm=' + encodeURIComponent(targetXqm) + '&kzlx=ck&xsdm=&kclbdm='
        });
        const text = await kbResp.text();
        return JSON.stringify({
          ok: kbResp.ok,
          status: kbResp.status,
          xnm: targetXnm,
          xqm: targetXqm,
          body: text
        });
      ''';

      final callResult = await controller.callAsyncJavaScript(
        functionBody: jsBody,
        arguments: {
          'baseUrl': baseUrl,
          'fallbackXnm': xnm,
          'fallbackXqm': xqm,
        },
      );

      if (callResult?.error != null) {
        throw Exception('页面脚本执行失败，请确认已进入教务系统主页：${callResult!.error}');
      }
      final rawStr = callResult?.value?.toString() ?? '';
      if (rawStr.isEmpty) {
        throw Exception('未获取到返回数据，请确认已在下方网页完成登录');
      }

      final envelope = jsonDecode(rawStr) as Map<String, dynamic>;
      final status = envelope['status'];
      final bodyText = (envelope['body'] ?? '').toString();
      if (status == 901 || !bodyText.trimLeft().startsWith('{')) {
        throw Exception('尚未检测到登录态，请先在下方网页完成登录并进入教务主页后再点击导入');
      }

      final parsedJson = jsonDecode(bodyText);
      final parsed = ZhengfangService.parseKbListPayload(
        parsedJson,
        fallbackXnm: (envelope['xnm'] ?? '').toString(),
        fallbackXqm: (envelope['xqm'] ?? '').toString(),
      );

      if (!mounted) return;
      await context.read<ScheduleProvider>().replaceCourses(
            parsed.courses,
            semesterLabel: parsed.semesterLabel,
          );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '网页导入成功：共 ${parsed.courses.length} 条课程（${parsed.semesterLabel}）'),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _webImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseUrl = context.watch<AppStateProvider>().jwxtBaseUrl;
    final loginUrl = '${baseUrl}xtgl/login_slogin.html';

    return Scaffold(
      appBar: AppBar(
        title: const Text('导入正方教务课表'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '学号密码直连'),
            Tab(text: '网页登录抓取'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildDirectTab(context),
          _buildWebTab(context, loginUrl),
        ],
      ),
    );
  }

  Widget _buildDirectTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '直连学校新版正方教务系统（jwglxt），账号密码仅保存在本机加密存储中。',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _urlCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '学校正方教务网址',
              hintText: 'https://jwglxt.xcu.edu.cn/jwglxt/',
              prefixIcon: Icon(Icons.link_outlined),
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? '请输入正方教务网址' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _userCtrl,
            decoration: const InputDecoration(
              labelText: '学号',
              prefixIcon: Icon(Icons.badge_outlined),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? '请输入学号' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _pwdCtrl,
            obscureText: _obscurePwd,
            decoration: InputDecoration(
              labelText: '教务密码',
              prefixIcon: const Icon(Icons.lock_outline),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscurePwd
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscurePwd = !_obscurePwd),
              ),
            ),
            validator: (v) => (v == null || v.isEmpty) ? '请输入教务密码' : null,
          ),
          const SizedBox(height: 6),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('在本机加密记住学号和密码'),
            value: _rememberPwd,
            onChanged: (v) => setState(() => _rememberPwd = v ?? true),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _directImport,
            icon: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
            label: Text(_loading ? (_statusText.isEmpty ? '正在导入...' : _statusText) : '一键登录并导入课表'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loading ? null : () => _tabController.animateTo(1),
            icon: const Icon(Icons.language_outlined),
            label: const Text('遇到验证码 / 统一认证？改用网页登录抓取'),
          ),
        ],
      ),
    );
  }

  Widget _buildWebTab(BuildContext context, String loginUrl) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: cs.surfaceContainerHighest.withOpacity(0.6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '1. 在下方网页正常登录进入教务主页\n2. 点击右侧「抓取课表」即可自动导入',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _webImporting ? null : _webFetchSchedule,
                child: _webImporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('抓取课表'),
              ),
            ],
          ),
        ),
        Expanded(
          child: InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(loginUrl)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
              thirdPartyCookiesEnabled: true,
              sharedCookiesEnabled: true,
              useHybridComposition: true,
            ),
            onWebViewCreated: (controller) => _webCtrl = controller,
          ),
        ),
      ],
    );
  }
}
