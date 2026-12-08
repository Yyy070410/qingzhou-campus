import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/providers/chaoxing_provider.dart';
import 'package:qingzhou_campus/services/chaoxing_service.dart';

/// 学习通账号登录页（支持手机号密码直连 + 网页/机构账号登录）
class ChaoxingLoginPage extends StatefulWidget {
  const ChaoxingLoginPage({super.key});

  @override
  State<ChaoxingLoginPage> createState() => _ChaoxingLoginPageState();
}

class _ChaoxingLoginPageState extends State<ChaoxingLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  bool _obscure = true;
  bool _remember = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final saved = await context.read<ChaoxingProvider>().readSavedCredentials();
    if (!mounted) return;
    _phoneCtrl.text = saved.phone;
    _pwdCtrl.text = saved.password;
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    final provider = context.read<ChaoxingProvider>();
    final res = await provider.loginWithPassword(
      phone: _phoneCtrl.text.trim(),
      password: _pwdCtrl.text,
      rememberPassword: _remember,
    );
    if (!mounted) return;
    setState(() => _submitting = false);

    if (res.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('登录成功：${res.message}')),
      );
      provider.syncAll();
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    }
  }

  Future<void> _openWebLogin() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const _ChaoxingWebLoginPage()),
    );
    if (ok == true && mounted) {
      context.read<ChaoxingProvider>().syncAll();
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('连接学习通')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '账号凭据与 Cookie 仅保存在本机安全存储中，直连超星学习通官方接口。',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: '手机号',
                prefixIcon: Icon(Icons.phone_android_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入学习通手机号' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _pwdCtrl,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: '密码',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => (v == null || v.isEmpty) ? '请输入密码' : null,
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('在本机加密记住密码'),
              value: _remember,
              onChanged: (v) => setState(() => _remember = v ?? true),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _submitting ? null : _login,
              child: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('登录并同步作业与通知'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _submitting ? null : _openWebLogin,
              icon: const Icon(Icons.language_outlined),
              label: const Text('网页登录（支持学校机构账号 / 滑块验证）'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChaoxingWebLoginPage extends StatefulWidget {
  const _ChaoxingWebLoginPage();

  @override
  State<_ChaoxingWebLoginPage> createState() => _ChaoxingWebLoginPageState();
}

class _ChaoxingWebLoginPageState extends State<_ChaoxingWebLoginPage> {
  final CookieManager _cm = CookieManager.instance();
  InAppWebViewController? _ctrl;
  bool _checking = false;

  Future<void> _capture() async {
    if (_checking || _ctrl == null) return;
    setState(() => _checking = true);
    try {
      final Map<String, String> merged = {};
      for (final target in const [
        'https://i.chaoxing.com',
        'https://passport2.chaoxing.com',
        'https://mooc1.chaoxing.com',
        'https://notice.chaoxing.com',
      ]) {
        final list = await _cm.getCookies(
          url: WebUri(target),
          webViewController: _ctrl,
        );
        for (final c in list) {
          if (c.value != null && c.value.toString().isNotEmpty) {
            merged[c.name] = c.value.toString();
          }
        }
      }
      if (!mounted) return;
      final res =
          await context.read<ChaoxingProvider>().loginWithCookies(merged);
      if (!mounted) return;
      if (res.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('登录成功：${res.message}')),
        );
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习通网页登录'),
        actions: [
          TextButton(
            onPressed: _checking ? null : _capture,
            child: _checking
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('已完成登录'),
          ),
        ],
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(ChaoxingService.urlWebLogin)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          thirdPartyCookiesEnabled: true,
          sharedCookiesEnabled: true,
          useHybridComposition: true,
        ),
        onLoadStop: (controller, url) async {
          _ctrl = controller;
          final raw = url?.rawValue ?? '';
          if (raw.contains('i.chaoxing.com/base') ||
              raw.contains('i.chaoxing.com/space')) {
            await _capture();
          }
        },
      ),
    );
  }
}
