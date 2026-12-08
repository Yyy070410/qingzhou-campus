import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:qingzhou_campus/models/parcel_models.dart';
import 'package:qingzhou_campus/providers/parcel_provider.dart';

/// 应用内打开淘宝 / 京东 / 拼多多官方身份码、待取包裹或登录页
class ParcelWebViewPage extends StatefulWidget {
  final ExpressPlatformConfig config;
  final String title;
  final String url;
  final List<String> fallbackDeepLinks;
  final bool isLoginMode;

  const ParcelWebViewPage({
    super.key,
    required this.config,
    required this.title,
    required this.url,
    this.fallbackDeepLinks = const [],
    this.isLoginMode = false,
  });

  @override
  State<ParcelWebViewPage> createState() => _ParcelWebViewPageState();
}

class _ParcelWebViewPageState extends State<ParcelWebViewPage> {
  InAppWebViewController? _ctrl;
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_outlined),
            onPressed: () => _ctrl?.reload(),
          ),
          if (widget.isLoginMode)
            TextButton(
              onPressed: () async {
                await context.read<ParcelProvider>().refreshAllLoginStates();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('完成'),
            )
          else if (widget.fallbackDeepLinks.isNotEmpty)
            IconButton(
              tooltip: '在官方 App 打开',
              icon: const Icon(Icons.open_in_new_outlined),
              onPressed: () async {
                final ok = await context
                    .read<ParcelProvider>()
                    .launchDeepLinks(widget.fallbackDeepLinks);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('未检测到 ${widget.config.name} App')),
                  );
                }
              },
            ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(widget.url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          thirdPartyCookiesEnabled: true,
          sharedCookiesEnabled: true,
          useHybridComposition: true,
          userAgent:
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) '
              'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
        ),
        onWebViewCreated: (c) => _ctrl = c,
        onProgressChanged: (_, p) {
          if (mounted) setState(() => _progress = p / 100.0);
        },
        onLoadStop: (_, __) {
          context.read<ParcelProvider>().refreshAllLoginStates();
        },
        shouldOverrideUrlLoading: (_, action) async {
          final scheme = action.request.url?.scheme.toLowerCase() ?? '';
          if (scheme != 'http' && scheme != 'https' && scheme != 'about') {
            return NavigationActionPolicy.CANCEL;
          }
          return NavigationActionPolicy.ALLOW;
        },
      ),
    );
  }
}
