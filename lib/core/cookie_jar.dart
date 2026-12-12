import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

class StoredCookie {
  final String name;
  final String value;
  final String domain;
  final String path;

  const StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        'domain': domain,
        'path': path,
      };

  factory StoredCookie.fromJson(Map<String, dynamic> json) => StoredCookie(
        name: (json['name'] ?? '').toString(),
        value: (json['value'] ?? '').toString(),
        domain: (json['domain'] ?? '').toString(),
        path: (json['path'] ?? '/').toString(),
      );
}

/// 轻量域名/路径 CookieJar，手动跟踪 301/302/303/307/308 跳转，
/// 确保每一跳的 Set-Cookie 完整入库，避免跨子域重定向丢失登录态。
class AppCookieJar {
  final Map<String, StoredCookie> _store = {};

  void clear() => _store.clear();

  bool get isEmpty => _store.isEmpty;

  void set(String name, String value, String domain, [String path = '/']) {
    final cleanDomain = domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final key = '$cleanDomain|$path|$name';
    if (value.isEmpty || value == 'deleteMe') {
      _store.remove(key);
    } else {
      _store[key] = StoredCookie(
        name: name,
        value: value,
        domain: cleanDomain,
        path: path,
      );
    }
  }

  /// 导入 `a=1; b=2` 格式的 Cookie 字符串
  void importHeaderString(String cookieStr, String domain) {
    final cleanDomain = domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    for (final part in cookieStr.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final name = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (name.isEmpty) continue;
      set(name, value, cleanDomain, '/');
    }
  }

  void captureFromHeaders(List<String>? setCookies, Uri requestUri) {
    if (setCookies == null || setCookies.isEmpty) return;
    final reqHost = requestUri.host.toLowerCase();

    for (final raw in setCookies) {
      final segments = raw.split(';').map((s) => s.trim()).toList();
      if (segments.isEmpty) continue;
      final first = segments.first;
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final name = first.substring(0, eq).trim();
      final value = first.substring(eq + 1).trim();
      var domain = reqHost;
      var path = '/';
      int? maxAge;

      for (var i = 1; i < segments.length; i++) {
        final seg = segments[i];
        final eq2 = seg.indexOf('=');
        if (eq2 <= 0) continue;
        final k = seg.substring(0, eq2).trim().toLowerCase();
        final v = seg.substring(eq2 + 1).trim();
        if (k == 'domain' && v.isNotEmpty) {
          domain = v.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
        } else if (k == 'path' && v.isNotEmpty) {
          path = v;
        } else if (k == 'max-age') {
          maxAge = int.tryParse(v);
        }
      }

      if (maxAge != null && maxAge <= 0) {
        _store.remove('$domain|$path|$name');
      } else {
        set(name, value, domain, path);
      }
    }
  }

  String getHeaderForUri(Uri uri) {
    final host = uri.host.toLowerCase();
    final reqPath = uri.path.isEmpty ? '/' : uri.path;
    final matched = <StoredCookie>[];

    for (final c in _store.values) {
      final domainMatch = host == c.domain || host.endsWith('.${c.domain}');
      final pathMatch = reqPath.startsWith(c.path);
      if (domainMatch && pathMatch) {
        matched.add(c);
      }
    }

    matched.sort((a, b) {
      final d = a.domain.length.compareTo(b.domain.length);
      return d != 0 ? d : a.path.length.compareTo(b.path.length);
    });

    final dedup = <String, String>{};
    for (final c in matched) {
      dedup[c.name] = c.value;
    }
    return dedup.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String getCookieValue(String name, [String domainSuffix = '']) {
    final suffix = domainSuffix.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    for (final c in _store.values) {
      if (c.name != name) continue;
      if (suffix.isEmpty ||
          c.domain == suffix ||
          c.domain.endsWith('.$suffix')) {
        return c.value;
      }
    }
    return '';
  }

  String serialize() =>
      jsonEncode(_store.values.map((e) => e.toJson()).toList());

  void deserialize(String? rawJson) {
    _store.clear();
    if (rawJson == null || rawJson.trim().isEmpty) return;
    try {
      final list = jsonDecode(rawJson);
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            final c = StoredCookie.fromJson(Map<String, dynamic>.from(item));
            if (c.name.isNotEmpty && c.domain.isNotEmpty) {
              set(c.name, c.value, c.domain, c.path);
            }
          }
        }
      }
    } catch (_) {
      // 忽略损坏的持久化数据
    }
  }
}

class HttpSessionResponse {
  final int statusCode;
  final String text;
  final Uint8List bytes;
  final String finalUrl;
  final Headers headers;

  const HttpSessionResponse({
    required this.statusCode,
    required this.text,
    required this.bytes,
    required this.finalUrl,
    required this.headers,
  });
}

/// 统一带 AppCookieJar 与手动 302 追踪的 HTTP 客户端
class HttpSessionClient {
  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const String mobileUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';

  final Dio _dio;

  HttpSessionClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 25),
                sendTimeout: const Duration(seconds: 20),
                followRedirects: false,
                validateStatus: (_) => true,
              ),
            );

  Future<HttpSessionResponse> request(
    AppCookieJar jar,
    String url, {
    String method = 'GET',
    Map<String, String>? headers,
    String? body,
    bool followRedirects = true,
    int maxRedirects = 8,
    bool binary = false,
  }) async {
    var currentUrl = url;
    var currentMethod = method.toUpperCase();
    var currentBody = body;
    final workHeaders = Map<String, String>.from(headers ?? const {});

    for (var hop = 0; hop <= maxRedirects; hop++) {
      final uri = Uri.parse(currentUrl);
      final reqHeaders = <String, dynamic>{
        'User-Agent': desktopUa,
        ...workHeaders,
      };
      final cookieHeader = jar.getHeaderForUri(uri);
      if (cookieHeader.isNotEmpty) {
        reqHeaders['Cookie'] = cookieHeader;
      }

      final resp = await _dio.request<dynamic>(
        currentUrl,
        data: currentBody,
        options: Options(
          method: currentMethod,
          headers: reqHeaders,
          responseType: binary ? ResponseType.bytes : ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );

      final status = resp.statusCode ?? 0;
      jar.captureFromHeaders(resp.headers['set-cookie'], uri);
      final location = resp.headers.value('location');

      if (followRedirects &&
          location != null &&
          location.isNotEmpty &&
          const [301, 302, 303, 307, 308].contains(status)) {
        final nextUri = uri.resolve(location);
        if (const [301, 302, 303].contains(status) && currentMethod == 'POST') {
          currentMethod = 'GET';
          currentBody = null;
          workHeaders.remove('Content-Type');
          workHeaders.remove('content-type');
        }
        currentUrl = nextUri.toString();
        continue;
      }

      if (binary) {
        final rawBytes = resp.data is Uint8List
            ? resp.data as Uint8List
            : (resp.data is List<int>
                ? Uint8List.fromList(resp.data as List<int>)
                : Uint8List(0));
        return HttpSessionResponse(
          statusCode: status,
          text: '',
          bytes: rawBytes,
          finalUrl: currentUrl,
          headers: resp.headers,
        );
      } else {
        final rawText = resp.data?.toString() ?? '';
        return HttpSessionResponse(
          statusCode: status,
          text: rawText,
          bytes: Uint8List(0),
          finalUrl: currentUrl,
          headers: resp.headers,
        );
      }
    }

    throw Exception('重定向次数超过上限 ($maxRedirects)');
  }
}
