import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/cookie_jar.dart';

/// 通用应用内 WebView 页面：
/// 1. 登录采集模式（collectCookies=true）：用户在应用内登录后自动提取跨子域 Cookie 返回，全程无需手动复制。
/// 2. 身份码/物流直显模式（collectCookies=false）：屏蔽 taobao:// 等跳转外部 App 协议，直接留在应用内展示。
class WebViewPortalPage extends StatefulWidget {
  final String title;
  final String initialUrl;
  final List<String> cookieDomains;
  final bool collectCookies;
  final String? initialCookieHeader;
  final String? initialCookieDomain;
  final bool mobileUa;
  final String? hintBanner;

  const WebViewPortalPage({
    super.key,
    required this.title,
    required this.initialUrl,
    this.cookieDomains = const [],
    this.collectCookies = false,
    this.initialCookieHeader,
    this.initialCookieDomain,
    this.mobileUa = true,
    this.hintBanner,
  });

  @override
  State<WebViewPortalPage> createState() => _WebViewPortalPageState();
}

class _WebViewPortalPageState extends State<WebViewPortalPage> {
  InAppWebViewController? _controller;
  double _progress = 0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _seedCookies();
  }

  Future<void> _seedCookies() async {
    final raw = widget.initialCookieHeader?.trim() ?? '';
    final domain = widget.initialCookieDomain?.trim() ?? '';
    if (raw.isNotEmpty && domain.isNotEmpty) {
      final cm = CookieManager.instance();
      final url = WebUri('https://$domain/');
      for (final part in raw.split(';')) {
        final idx = part.indexOf('=');
        if (idx <= 0) continue;
        final name = part.substring(0, idx).trim();
        final value = part.substring(idx + 1).trim();
        if (name.isEmpty) continue;
        try {
          await cm.setCookie(
            url: url,
            name: name,
            value: value,
            domain: '.$domain',
            path: '/',
          );
        } catch (_) {}
      }
    }
    if (mounted) {
      setState(() => _ready = true);
    }
  }

  Future<void> _finishAndCollectCookies() async {
    final cm = CookieManager.instance();
    final map = <String, String>{};
    final urlsToRead = <String>[
      ...widget.cookieDomains.map((d) => 'https://$d/'),
    ];
    final current = await _controller?.getUrl();
    if (current != null && current.toString().startsWith('http')) {
      urlsToRead.add(current.toString());
    }

    for (final u in urlsToRead) {
      try {
        final cookies = await cm.getCookies(url: WebUri(u));
        for (final c in cookies) {
          if (c.name.isNotEmpty && c.value != null) {
            map[c.name] = c.value.toString();
          }
        }
      } catch (_) {}
    }

    // 同时读取 document.cookie 补充非 HttpOnly Cookie
    try {
      final jsCookie = await _controller?.evaluateJavascript(
        source: 'document.cookie || ""',
      );
      if (jsCookie is String && jsCookie.isNotEmpty) {
        for (final part in jsCookie.split(';')) {
          final idx = part.indexOf('=');
          if (idx <= 0) continue;
          final k = part.substring(0, idx).trim();
          final v = part.substring(idx + 1).trim();
          if (k.isNotEmpty && !map.containsKey(k)) {
            map[k] = v;
          }
        }
      }
    } catch (_) {}

    final cookieString =
        map.entries.map((e) => '${e.key}=${e.value}').join('; ');
    if (!mounted) return;
    if (cookieString.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('尚未检测到有效登录 Cookie，请先完成登录')),
      );
      return;
    }
    Navigator.of(context).pop(cookieString);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => _controller?.reload(),
            icon: const Icon(Icons.refresh),
          ),
          if (widget.collectCookies)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                onPressed: _finishAndCollectCookies,
                icon: const Icon(Icons.check, size: 18),
                label: const Text('我已登录'),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_progress < 1.0)
            LinearProgressIndicator(value: _progress, minHeight: 2.5),
          if (widget.hintBanner != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.5),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                widget.hintBanner!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          Expanded(
            child: !_ready
                ? const Center(child: CircularProgressIndicator())
                : InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: WebUri(widget.initialUrl),
                    ),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      userAgent: widget.mobileUa
                          ? HttpSessionClient.mobileUa
                          : HttpSessionClient.desktopUa,
                      useShouldOverrideUrlLoading: true,
                      mediaPlaybackRequiresUserGesture: false,
                    ),
                    onWebViewCreated: (ctrl) => _controller = ctrl,
                    onProgressChanged: (_, p) {
                      if (mounted) setState(() => _progress = p / 100.0);
                    },
                    shouldOverrideUrlLoading: (ctrl, action) async {
                      final uri = action.request.url;
                      if (uri == null) return NavigationActionPolicy.ALLOW;
                      final scheme = uri.scheme.toLowerCase();
                      // 屏蔽外部 App 唤起协议，始终留在轻舟校园内操作
                      if (scheme != 'http' &&
                          scheme != 'https' &&
                          scheme != 'about' &&
                          scheme != 'data') {
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.ALLOW;
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
