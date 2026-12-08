import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:pointycastle/asymmetric/pkcs1.dart';
import 'package:pointycastle/asymmetric/rsa.dart';
import 'package:pointycastle/pointycastle.dart';
import 'package:qingzhou_campus/models/course_item.dart';

/// 正方教务学年学期选项
class ZhengfangSemesterOptions {
  final String selectedXnm;
  final String selectedXqm;
  final Map<String, String> xnmOptions; // label -> value (e.g. "2026-2027" -> "2026")
  final Map<String, String> xqmOptions; // label -> value (e.g. "第1学期" -> "3")

  const ZhengfangSemesterOptions({
    required this.selectedXnm,
    required this.selectedXqm,
    required this.xnmOptions,
    required this.xqmOptions,
  });

  static ZhengfangSemesterOptions fallback() {
    final now = DateTime.now();
    final currentAcademicYear = now.month >= 8 ? now.year : now.year - 1;
    final currentXqm = (now.month >= 2 && now.month <= 7) ? '12' : '3';
    final Map<String, String> years = {};
    for (int y = currentAcademicYear + 1; y >= currentAcademicYear - 4; y--) {
      years['$y-${y + 1}'] = '$y';
    }
    return ZhengfangSemesterOptions(
      selectedXnm: '$currentAcademicYear',
      selectedXqm: currentXqm,
      xnmOptions: years,
      xqmOptions: const {
        '第1学期': '3',
        '第2学期': '12',
        '第3学期': '16',
      },
    );
  }
}

/// 自研新版正方教务系统（jwglxt）客户端
class ZhengfangService {
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  final Dio _dio;

  ZhengfangService()
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            validateStatus: (_) => true,
            followRedirects: false,
          ),
        );

  static String _originOf(String baseUrl) {
    final uri = Uri.parse(baseUrl);
    if (uri.hasPort &&
        !((uri.scheme == 'http' && uri.port == 80) ||
            (uri.scheme == 'https' && uri.port == 443))) {
      return '${uri.scheme}://${uri.host}:${uri.port}';
    }
    return '${uri.scheme}://${uri.host}';
  }

  static String _mergeCookies(
    Map<String, String> store,
    List<String>? setCookies,
  ) {
    if (setCookies != null) {
      for (final raw in setCookies) {
        final kv = raw.split(';').first.trim();
        final eq = kv.indexOf('=');
        if (eq <= 0) continue;
        final name = kv.substring(0, eq).trim();
        final value = kv.substring(eq + 1).trim();
        if (value.isEmpty || value == 'deleteMe') {
          store.remove(name);
        } else {
          store[name] = value;
        }
      }
    }
    return store.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// 使用正方下发的 Base64 RSA 公钥加密密码
  static String encryptPassword(
    String password,
    String modulusB64,
    String exponentB64,
  ) {
    String b64ToHex(String b64) => base64
        .decode(b64)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final modulus = BigInt.parse(b64ToHex(modulusB64), radix: 16);
    final exponent = BigInt.parse(b64ToHex(exponentB64), radix: 16);
    final pubKey = RSAPublicKey(modulus, exponent);
    final cipher = PKCS1Encoding(RSAEngine())
      ..init(true, PublicKeyParameter<RSAPublicKey>(pubKey));
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(password)));
    return base64.encode(encrypted);
  }

  /// 学号 + 密码直连正方教务系统，返回有效会话 Cookie 与学生姓名
  Future<({String cookie, String studentName})> loginWithPassword({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final origin = _originOf(baseUrl);
    final cookieMap = <String, String>{};

    // 1. 拉取登录页获取 csrftoken 与初始会话 Cookie
    final loginPageUrl = '${baseUrl}xtgl/login_slogin.html';
    final initResp = await _dio.get(
      loginPageUrl,
      options: Options(headers: {'User-Agent': _ua}),
    );
    if (initResp.statusCode != 200) {
      throw Exception('无法访问正方登录页 (HTTP ${initResp.statusCode})，请确认已连接校园网或网址正确');
    }
    final initHtml = initResp.data?.toString() ?? '';
    final doc = html_parser.parse(initHtml);
    final csrfToken = doc.getElementById('csrftoken')?.attributes['value'];
    if (csrfToken == null || csrfToken.isEmpty) {
      throw Exception('未能读取登录令牌（csrftoken），建议切换「网页登录抓取」模式');
    }
    String cookie = _mergeCookies(cookieMap, initResp.headers['set-cookie']);

    // 2. 获取 RSA 公钥
    final pkResp = await _dio.get(
      '${baseUrl}xtgl/login_getPublicKey.html',
      queryParameters: {'time': DateTime.now().millisecondsSinceEpoch},
      options: Options(headers: {
        'User-Agent': _ua,
        'Referer': loginPageUrl,
        'Cookie': cookie,
        'X-Requested-With': 'XMLHttpRequest',
      }),
    );
    if (pkResp.statusCode != 200) {
      throw Exception('获取加密公钥失败 (HTTP ${pkResp.statusCode})');
    }
    final pkData = pkResp.data is Map
        ? Map<String, dynamic>.from(pkResp.data as Map)
        : jsonDecode(pkResp.data.toString()) as Map<String, dynamic>;
    final modulus = pkData['modulus']?.toString() ?? '';
    final exponent = pkData['exponent']?.toString() ?? '';
    if (modulus.isEmpty || exponent.isEmpty) {
      throw Exception('教务公钥格式异常，建议切换「网页登录抓取」模式');
    }
    cookie = _mergeCookies(cookieMap, pkResp.headers['set-cookie']);

    // 3. 加密密码并提交登录表单
    final encryptedMm = encryptPassword(password, modulus, exponent);
    final formBody = [
      'csrftoken=${Uri.encodeQueryComponent(csrfToken)}',
      'language=zh_CN',
      'ydType=',
      'yhm=${Uri.encodeQueryComponent(username.trim())}',
      'mm=${Uri.encodeQueryComponent(encryptedMm)}',
      'mm=${Uri.encodeQueryComponent(encryptedMm)}',
    ].join('&');

    final postResp = await _dio.post(
      loginPageUrl,
      data: formBody,
      options: Options(
        contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
        headers: {
          'User-Agent': _ua,
          'Origin': origin,
          'Referer': loginPageUrl,
          'Cookie': cookie,
        },
      ),
    );

    if (postResp.statusCode == 200) {
      final errDoc = html_parser.parse(postResp.data?.toString() ?? '');
      final tips = errDoc.getElementById('tips')?.text.trim() ?? '';
      if (tips.isNotEmpty) {
        throw Exception(tips);
      }
      throw Exception('登录未通过，请检查学号密码或改用「网页登录抓取」模式');
    }
    if (postResp.statusCode != 302) {
      throw Exception('登录返回异常状态码 (HTTP ${postResp.statusCode})');
    }

    cookie = _mergeCookies(cookieMap, postResp.headers['set-cookie']);
    if (cookie.isEmpty) {
      throw Exception('未获取到有效登录 Cookie');
    }

    String studentName = '';
    try {
      studentName = await fetchStudentName(baseUrl: baseUrl, cookie: cookie);
    } catch (_) {}

    return (cookie: cookie, studentName: studentName);
  }

  /// 获取当前登录学生姓名
  Future<String> fetchStudentName({
    required String baseUrl,
    required String cookie,
  }) async {
    final resp = await _dio.get(
      '${baseUrl}xtgl/index_cxYhxxIndex.html',
      queryParameters: {
        'xt': 'jw',
        'localeKey': 'zh_CN',
        '_': DateTime.now().millisecondsSinceEpoch,
        'gnmkdm': 'index',
      },
      options: Options(headers: {
        'User-Agent': _ua,
        'Referer': '${baseUrl}xtgl/index_initMenu.html',
        'Cookie': cookie,
        'X-Requested-With': 'XMLHttpRequest',
      }),
    );
    if (resp.statusCode != 200) return '';
    final doc = html_parser.parse(resp.data?.toString() ?? '');
    final headings = doc.getElementsByClassName('media-heading');
    if (headings.isEmpty) return '';
    return headings.first.text.split('\u00A0').first.trim();
  }

  /// 拉取正方教务课表页的学年/学期下拉选项
  Future<ZhengfangSemesterOptions> fetchSemesterOptions({
    required String baseUrl,
    required String cookie,
  }) async {
    try {
      final resp = await _dio.get(
        '${baseUrl}kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default',
        options: Options(headers: {
          'User-Agent': _ua,
          'Cookie': cookie,
        }),
      );
      if (resp.statusCode != 200) {
        return ZhengfangSemesterOptions.fallback();
      }
      final doc = html_parser.parse(resp.data?.toString() ?? '');
      final xnmSelect = doc.getElementById('xnm');
      final xqmSelect = doc.getElementById('xqm');
      if (xnmSelect == null || xqmSelect == null) {
        return ZhengfangSemesterOptions.fallback();
      }

      final Map<String, String> xnmMap = {};
      String selectedXnm = '';
      for (final opt in xnmSelect.querySelectorAll('option')) {
        final val = opt.attributes['value']?.trim() ?? '';
        final label = opt.text.trim();
        if (val.isEmpty || label.isEmpty) continue;
        xnmMap[label] = val;
        if (opt.attributes.containsKey('selected')) {
          selectedXnm = val;
        }
      }

      final Map<String, String> xqmMap = {};
      String selectedXqm = '';
      for (final opt in xqmSelect.querySelectorAll('option')) {
        final val = opt.attributes['value']?.trim() ?? '';
        final label = opt.text.trim();
        if (val.isEmpty || label.isEmpty) continue;
        xqmMap[label] = val;
        if (opt.attributes.containsKey('selected')) {
          selectedXqm = val;
        }
      }

      if (xnmMap.isEmpty || xqmMap.isEmpty) {
        return ZhengfangSemesterOptions.fallback();
      }
      return ZhengfangSemesterOptions(
        selectedXnm: selectedXnm.isNotEmpty ? selectedXnm : xnmMap.values.first,
        selectedXqm: selectedXqm.isNotEmpty ? selectedXqm : xqmMap.values.first,
        xnmOptions: xnmMap,
        xqmOptions: xqmMap,
      );
    } catch (_) {
      return ZhengfangSemesterOptions.fallback();
    }
  }

  /// 拉取指定学年学期的个人课表
  Future<({List<CourseItem> courses, String semesterLabel})> fetchSchedule({
    required String baseUrl,
    required String cookie,
    required String xnm,
    required String xqm,
  }) async {
    final origin = _originOf(baseUrl);
    final resp = await _dio.post(
      '${baseUrl}kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151',
      data: 'xnm=$xnm&xqm=$xqm&kzlx=ck&xsdm=&kclbdm=',
      options: Options(
        contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
        headers: {
          'User-Agent': _ua,
          'Origin': origin,
          'Referer':
              '${baseUrl}kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default',
          'X-Requested-With': 'XMLHttpRequest',
          'Cookie': cookie,
        },
      ),
    );
    if (resp.statusCode == 901 || resp.statusCode == 302) {
      throw Exception('教务登录已过期，请重新登录');
    }
    if (resp.statusCode != 200) {
      throw Exception('获取课表失败 (HTTP ${resp.statusCode})');
    }
    final dynamic data =
        resp.data is Map ? resp.data : jsonDecode(resp.data.toString());
    return parseKbListPayload(data, fallbackXnm: xnm, fallbackXqm: xqm);
  }

  /// 通用正方 `xskbcx_cxXsgrkb.html` JSON 课表解析器（直连模式与网页抓取模式共用）
  static ({List<CourseItem> courses, String semesterLabel}) parseKbListPayload(
    dynamic payload, {
    String fallbackXnm = '',
    String fallbackXqm = '',
  }) {
    if (payload is! Map) {
      throw Exception('返回的课表数据不是有效的 JSON 对象');
    }
    final map = Map<String, dynamic>.from(payload);
    final rawList = map['kbList'];
    if (rawList is! List || rawList.isEmpty) {
      throw Exception('当前所选学年学期课表为空（请确认学年/学期是否选对）');
    }

    final xsxx = map['xsxx'] is Map
        ? Map<String, dynamic>.from(map['xsxx'] as Map)
        : <String, dynamic>{};
    final xnmc = (xsxx['XNMC'] ?? '').toString();
    final xqmmc = (xsxx['XQMMC'] ?? '').toString();
    final semesterLabel = (xnmc.isNotEmpty && xqmmc.isNotEmpty)
        ? '$xnmc 第$xqmmc学期'
        : (fallbackXnm.isNotEmpty
            ? '$fallbackXnm 学年 (${fallbackXqm == '12' ? '第2学期' : '第1学期'})'
            : '当前学期');

    final Map<String, int> colorByCourseName = {};
    final List<CourseItem> courses = [];

    for (int i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is! Map) continue;
      final e = Map<String, dynamic>.from(item);

      final name = (e['kcmc'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final teacher = (e['xm'] ?? '').toString().trim();
      final location = (e['cdmc'] ?? e['xqmc'] ?? '').toString().trim();
      final weekday = int.tryParse((e['xqj'] ?? '').toString().trim()) ?? 1;
      final jcRaw = (e['jc'] ?? e['jcs'] ?? '').toString().trim();
      final zcdRaw = (e['zcd'] ?? '').toString().trim();

      final sectionRange = parseSectionRange(jcRaw);
      final weeks = parseWeeks(zcdRaw);

      final colorIndex = colorByCourseName.putIfAbsent(
        name,
        () => colorByCourseName.length % kCoursePaletteColors.length,
      );

      courses.add(CourseItem(
        id: 'zf_${i}_${weekday}_${sectionRange.start}_${name.hashCode}',
        name: name,
        teacher: teacher,
        location: location,
        weekday: weekday.clamp(1, 7),
        startSection: sectionRange.start,
        endSection: sectionRange.end,
        weeks: weeks,
        colorIndex: colorIndex,
      ));
    }

    if (courses.isEmpty) {
      throw Exception('未能从课表数据中解析出有效课程');
    }
    return (courses: courses, semesterLabel: semesterLabel);
  }

  /// 解析节次字符串，如 "1-2节"、"3-4"、"9-11节"、"5节" -> (start, end)
  static ({int start, int end}) parseSectionRange(String raw) {
    final nums = RegExp(r'\d+')
        .allMatches(raw)
        .map((m) => int.tryParse(m.group(0)!))
        .whereType<int>()
        .toList();
    if (nums.isEmpty) return (start: 1, end: 2);
    final start = nums.first.clamp(1, 12);
    final end = (nums.length >= 2 ? nums.last : start).clamp(start, 12);
    return (start: start, end: end);
  }

  /// 解析周次字符串，如 "1-16周"、"1-15周(单)"、"2-16周(双)"、"1-5周,8-12周(双),14周"
  static List<int> parseWeeks(String raw) {
    if (raw.trim().isEmpty) {
      return List<int>.generate(16, (i) => i + 1);
    }
    final cleaned = raw.replaceAll(RegExp(r'周|\s'), '');
    final Set<int> result = {};
    for (final part in cleaned.split(',')) {
      if (part.isEmpty) continue;
      final isOdd = part.contains('单');
      final isEven = part.contains('双');
      final rangeMatch = RegExp(r'(\d+)-(\d+)').firstMatch(part);
      if (rangeMatch != null) {
        final s = int.tryParse(rangeMatch.group(1)!) ?? 1;
        final e = int.tryParse(rangeMatch.group(2)!) ?? s;
        for (int w = s; w <= e && w <= 30; w++) {
          if (w < 1) continue;
          if (isOdd && !w.isOdd) continue;
          if (isEven && !w.isEven) continue;
          result.add(w);
        }
      } else {
        final single = RegExp(r'\d+').firstMatch(part);
        final v = single != null ? int.tryParse(single.group(0)!) : null;
        if (v != null && v >= 1 && v <= 30) {
          result.add(v);
        }
      }
    }
    if (result.isEmpty) {
      return List<int>.generate(16, (i) => i + 1);
    }
    final sorted = result.toList()..sort();
    return sorted;
  }
}
