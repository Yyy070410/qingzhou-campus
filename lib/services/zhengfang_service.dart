import 'dart:convert';
import 'dart:typed_data';

import '../core/cookie_jar.dart';
import '../core/crypto_utils.dart';
import '../models/campus_models.dart';

const String defaultXcuJwxtUrl = 'https://jwglxt.xcu.edu.cn/jwglxt/';

String normalizeJwxtUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return defaultXcuJwxtUrl;
  final withScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)
      ? trimmed
      : 'https://$trimmed';
  final uri = Uri.parse(withScheme);
  var p = uri.path;
  for (final m in const ['/xtgl/', '/kbcx/', '/cjcx/', '/kwgl/', '/cdjy/']) {
    final idx = p.indexOf(m);
    if (idx >= 0) {
      p = p.substring(0, idx + 1);
      break;
    }
  }
  if (!p.endsWith('/')) p = '$p/';
  final portPart = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$portPart$p';
}

({int start, int end}) parseSectionRange(String? raw) {
  final matches = RegExp(r'\d+').allMatches(raw ?? '');
  final nums = matches.map((m) => int.parse(m.group(0)!)).toList();
  if (nums.isEmpty) return (start: 1, end: 2);
  final start = nums.first.clamp(1, 12);
  final end = nums.last.clamp(start, 12);
  return (start: start, end: end);
}

List<int> parseWeeks(String? raw) {
  final cleaned = (raw ?? '').replaceAll(RegExp(r'周|\s'), '');
  if (cleaned.isEmpty) return List<int>.generate(16, (i) => i + 1);
  final set = <int>{};
  for (final part in cleaned.split(',')) {
    if (part.isEmpty) continue;
    final isOdd = part.contains('单');
    final isEven = part.contains('双');
    final rangeMatch = RegExp(r'(\d+)-(\d+)').firstMatch(part);
    if (rangeMatch != null) {
      final s = int.parse(rangeMatch.group(1)!);
      final e = int.parse(rangeMatch.group(2)!);
      for (var w = s; w <= e && w <= 30; w++) {
        if (w < 1) continue;
        if (isOdd && w % 2 == 0) continue;
        if (isEven && w % 2 != 0) continue;
        set.add(w);
      }
    } else {
      final single = RegExp(r'\d+').firstMatch(part);
      if (single != null) {
        final w = int.parse(single.group(0)!);
        if (w >= 1 && w <= 30) set.add(w);
      }
    }
  }
  final list = set.toList()..sort();
  return list;
}

({List<SelectOption> options, String selected}) parseSelectFromHtml(
  String html,
  String id,
) {
  final m = RegExp(
    '<select[^>]*id="$id"[^>]*>([\\s\\S]*?)</select>',
    caseSensitive: false,
  ).firstMatch(html);
  if (m == null) return (options: <SelectOption>[], selected: '');
  final body = m.group(1) ?? '';
  final options = <SelectOption>[];
  var selected = '';
  for (final om in RegExp(
    r'<option([^>]*)>([\s\S]*?)</option>',
    caseSensitive: false,
  ).allMatches(body)) {
    final attrs = om.group(1) ?? '';
    final label = (om.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
    final vm = RegExp(r'value="([^"]*)"', caseSensitive: false).firstMatch(attrs);
    final value = vm?.group(1)?.trim() ?? '';
    if (label.isEmpty) continue;
    options.add(SelectOption(label: label, value: value));
    if (RegExp(r'selected', caseSensitive: false).hasMatch(attrs)) {
      selected = value;
    }
  }
  if (selected.isEmpty && options.isNotEmpty) {
    selected = options.first.value;
  }
  return (options: options, selected: selected);
}

class ZhengfangPrepareResult {
  final bool ok;
  final String baseUrl;
  final bool needCaptcha;
  final Uint8List? captchaBytes;

  const ZhengfangPrepareResult({
    required this.ok,
    required this.baseUrl,
    required this.needCaptcha,
    this.captchaBytes,
  });
}

class ZhengfangSemestersResult {
  final bool verified;
  final List<SelectOption> xnmOptions;
  final String selectedXnm;
  final List<SelectOption> xqmOptions;
  final String selectedXqm;

  const ZhengfangSemestersResult({
    required this.verified,
    required this.xnmOptions,
    required this.selectedXnm,
    required this.xqmOptions,
    required this.selectedXqm,
  });
}

class ZhengfangLoginResult {
  final bool ok;
  final String message;
  final bool needCaptcha;
  final Uint8List? captchaBytes;
  final ZhengfangSemestersResult? semesters;

  const ZhengfangLoginResult({
    required this.ok,
    required this.message,
    this.needCaptcha = false,
    this.captchaBytes,
    this.semesters,
  });
}

class ZhengfangScheduleResult {
  final String studentName;
  final String studentId;
  final String semesterLabel;
  final List<CourseItem> courses;

  const ZhengfangScheduleResult({
    required this.studentName,
    required this.studentId,
    required this.semesterLabel,
    required this.courses,
  });
}

class ZhengfangGradesResult {
  final GradeSummary summary;
  final List<GradeItem> grades;

  const ZhengfangGradesResult({
    required this.summary,
    required this.grades,
  });
}

class FreeClassroomOptions {
  final List<SelectOption> campuses;
  final List<SelectOption> buildings;
  final String selectedCampus;
  final String selectedBuilding;

  const FreeClassroomOptions({
    required this.campuses,
    required this.buildings,
    this.selectedCampus = '',
    this.selectedBuilding = '',
  });
}

/// 正方教务 5 合一客户端（与 lab-web/zhengfang.mjs 完全一致）
class ZhengfangService {
  final AppCookieJar jar;
  final HttpSessionClient client;

  String baseUrl = defaultXcuJwxtUrl;
  String _csrftoken = '';
  bool needCaptcha = false;
  bool loggedIn = false;
  String studentName = '';

  ZhengfangService({AppCookieJar? jar, HttpSessionClient? client})
      : jar = jar ?? AppCookieJar(),
        client = client ?? HttpSessionClient();

  String _origin() {
    final u = Uri.parse(baseUrl);
    final portPart = u.hasPort ? ':${u.port}' : '';
    return '${u.scheme}://${u.host}$portPart';
  }

  Future<ZhengfangPrepareResult> prepare([String? rawUrl]) async {
    baseUrl = normalizeJwxtUrl(rawUrl ?? baseUrl);
    jar.clear();
    final loginUrl = '${baseUrl}xtgl/login_slogin.html';
    final resp = await client.request(jar, loginUrl);
    final html = resp.text;

    final csrfMatch = RegExp(
          r'id="csrftoken"[^>]*value="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'name="csrftoken"[^>]*value="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(html);
    _csrftoken = csrfMatch?.group(1) ?? '';

    needCaptcha = RegExp(
          r'id="yzmDiv"[^>]*style="[^"]*display\s*:\s*block',
          caseSensitive: false,
        ).hasMatch(html) ||
        (RegExp(r'id="yzm"', caseSensitive: false).hasMatch(html) &&
            !RegExp(
              r'id="yzmDiv"[^>]*display\s*:\s*none',
              caseSensitive: false,
            ).hasMatch(html));

    Uint8List? capBytes;
    if (needCaptcha) {
      capBytes = await fetchCaptchaBytes();
    }
    return ZhengfangPrepareResult(
      ok: resp.statusCode == 200 && _csrftoken.isNotEmpty,
      baseUrl: baseUrl,
      needCaptcha: needCaptcha,
      captchaBytes: capBytes,
    );
  }

  Future<Uint8List> fetchCaptchaBytes() async {
    final capUrl = '${baseUrl}kaptcha?time=${DateTime.now().millisecondsSinceEpoch}';
    final resp = await client.request(
      jar,
      capUrl,
      headers: {'Referer': '${baseUrl}xtgl/login_slogin.html'},
      binary: true,
    );
    return resp.bytes;
  }

  Future<ZhengfangLoginResult> login({
    String? rawUrl,
    required String username,
    required String password,
    String yzm = '',
  }) async {
    final norm = normalizeJwxtUrl(rawUrl ?? baseUrl);
    if (_csrftoken.isEmpty || norm != baseUrl) {
      await prepare(norm);
    }
    final loginUrl = '${baseUrl}xtgl/login_slogin.html';
    final pkResp = await client.request(
      jar,
      '${baseUrl}xtgl/login_getPublicKey.html?time=${DateTime.now().millisecondsSinceEpoch}',
      headers: {
        'Referer': loginUrl,
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
    final pkJson = Map<String, dynamic>.from(jsonDecode(pkResp.text) as Map);
    final modulus = (pkJson['modulus'] ?? '').toString();
    final exponent = (pkJson['exponent'] ?? '').toString();
    if (modulus.isEmpty || exponent.isEmpty) {
      throw Exception('获取正方 RSA 公钥失败');
    }

    final enMm = encryptZhengfangPassword(password, modulus, exponent);
    final bodyParts = <String>[
      'csrftoken=${Uri.encodeQueryComponent(_csrftoken)}',
      'language=zh_CN',
      'ydType=',
      'yhm=${Uri.encodeQueryComponent(username.trim())}',
      'mm=${Uri.encodeQueryComponent(enMm)}',
      'mm=${Uri.encodeQueryComponent(enMm)}',
    ];
    if (yzm.trim().isNotEmpty) {
      bodyParts.add('yzm=${Uri.encodeQueryComponent(yzm.trim())}');
    }

    final postResp = await client.request(
      jar,
      loginUrl,
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Origin': _origin(),
        'Referer': loginUrl,
      },
      body: bodyParts.join('&'),
      followRedirects: true,
    );

    if (postResp.finalUrl.contains('login_slogin')) {
      final tipsMatch = RegExp(
        r'id="tips"[^>]*>([\s\S]*?)</p>',
        caseSensitive: false,
      ).firstMatch(postResp.text);
      final tips = tipsMatch != null
          ? (tipsMatch.group(1) ?? '')
              .replaceAll(RegExp(r'<[^>]+>'), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim()
          : '登录未通过（请检查学号密码或验证码）';
      final newCsrf = RegExp(
        r'id="csrftoken"[^>]*value="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(postResp.text);
      if (newCsrf != null) {
        _csrftoken = newCsrf.group(1) ?? _csrftoken;
      }
      final showCaptcha =
          RegExp(r'id="yzm"', caseSensitive: false).hasMatch(postResp.text);
      Uint8List? capBytes;
      if (showCaptcha) {
        needCaptcha = true;
        capBytes = await fetchCaptchaBytes();
      }
      return ZhengfangLoginResult(
        ok: false,
        message: tips.isEmpty ? '登录未通过' : tips,
        needCaptcha: showCaptcha,
        captchaBytes: capBytes,
      );
    }

    loggedIn = true;
    final semesters = await fetchSemesters();
    return ZhengfangLoginResult(
      ok: true,
      message: '正方教务登录成功',
      semesters: semesters,
    );
  }

  Future<ZhengfangLoginResult> loginWithCookie(
    String? rawUrl,
    String cookieHeader,
  ) async {
    baseUrl = normalizeJwxtUrl(rawUrl ?? baseUrl);
    jar.clear();
    final host = Uri.parse(baseUrl).host;
    jar.importHeaderString(cookieHeader, host);
    final semesters = await fetchSemesters();
    if (!semesters.verified) {
      return const ZhengfangLoginResult(
        ok: false,
        message: 'Cookie 无效或已过期，未能访问课表页面',
      );
    }
    loggedIn = true;
    return ZhengfangLoginResult(
      ok: true,
      message: 'Cookie 校验通过',
      semesters: semesters,
    );
  }

  Future<ZhengfangSemestersResult> fetchSemesters() async {
    final idxUrl = '${baseUrl}kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default';
    final resp = await client.request(jar, idxUrl);
    final html = resp.text;
    final verified = resp.statusCode == 200 &&
        !resp.finalUrl.contains('login_slogin') &&
        RegExp(r'id="xnm"', caseSensitive: false).hasMatch(html);
    final xnm = parseSelectFromHtml(html, 'xnm');
    final xqm = parseSelectFromHtml(html, 'xqm');
    final xnmOpts = xnm.options.where((o) => o.value.isNotEmpty).toList();
    final xqmOpts = xqm.options.where((o) => o.value.isNotEmpty).toList();
    return ZhengfangSemestersResult(
      verified: verified,
      xnmOptions: xnmOpts,
      selectedXnm: xnm.selected.isNotEmpty
          ? xnm.selected
          : (xnmOpts.isNotEmpty ? xnmOpts.first.value : ''),
      xqmOptions: xqmOpts,
      selectedXqm: xqm.selected.isNotEmpty
          ? xqm.selected
          : (xqmOpts.isNotEmpty ? xqmOpts.first.value : ''),
    );
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    String refererPath,
    Map<String, String> form,
  ) async {
    final body = form.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final resp = await client.request(
      jar,
      '$baseUrl$path',
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Origin': _origin(),
        'Referer': '$baseUrl$refererPath',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body,
    );
    if (resp.statusCode == 901 || resp.finalUrl.contains('login_slogin')) {
      loggedIn = false;
      throw Exception('正方会话已过期，请重新登录');
    }
    try {
      final decoded = jsonDecode(resp.text);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      throw const FormatException('Not JSON object');
    } catch (_) {
      final preview =
          resp.text.length > 140 ? resp.text.substring(0, 140) : resp.text;
      throw Exception('教务返回非 JSON (HTTP ${resp.statusCode}): $preview');
    }
  }

  /// 1. 课表查询
  Future<ZhengfangScheduleResult> fetchSchedule(String xnm, String xqm) async {
    final json = await _postJson(
      'kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151',
      'kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default',
      {
        'xnm': xnm,
        'xqm': xqm,
        'kzlx': 'ck',
        'xsdm': '',
        'kclbdm': '',
      },
    );
    final rawKb = json['kbList'] is List ? json['kbList'] as List : const [];
    final xsxx = json['xsxx'] is Map
        ? Map<String, dynamic>.from(json['xsxx'] as Map)
        : <String, dynamic>{};
    final xnmc = (xsxx['XNMC'] ?? '').toString();
    final xqmmc = (xsxx['XQMMC'] ?? '').toString();
    final semesterLabel =
        xnmc.isNotEmpty && xqmmc.isNotEmpty ? '$xnmc 第$xqmmc学期' : '';

    final courses = <CourseItem>[];
    for (var i = 0; i < rawKb.length; i++) {
      if (rawKb[i] is! Map) continue;
      final e = Map<String, dynamic>.from(rawKb[i] as Map);
      final name = (e['kcmc'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final jcRaw = (e['jc'] ?? e['jcs'] ?? '').toString();
      final sec = parseSectionRange(jcRaw);
      final weeksRaw = (e['zcd'] ?? '').toString();
      courses.add(
        CourseItem(
          id: 'zf_$i',
          name: name,
          teacher: (e['xm'] ?? '').toString().trim(),
          location: (e['cdmc'] ?? e['xqmc'] ?? '').toString().trim(),
          weekday: (int.tryParse((e['xqj'] ?? 1).toString()) ?? 1).clamp(1, 7),
          startSection: sec.start,
          endSection: sec.end,
          weeks: parseWeeks(weeksRaw),
          weeksRaw: weeksRaw,
          jcRaw: jcRaw,
        ),
      );
    }

    final xm = (xsxx['XM'] ?? '').toString().trim();
    if (xm.isNotEmpty) studentName = xm;
    return ZhengfangScheduleResult(
      studentName: xm,
      studentId: (xsxx['XH'] ?? '').toString().trim(),
      semesterLabel: semesterLabel,
      courses: courses,
    );
  }

  /// 2. 成绩与 GPA 统计（xnm/xqm 为空字符串时查询全部历史成绩）
  Future<ZhengfangGradesResult> fetchGrades({
    String xnm = '',
    String xqm = '',
  }) async {
    final json = await _postJson(
      'cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005',
      'cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default',
      {
        'xnm': xnm,
        'xqm': xqm,
        '_search': 'false',
        'nd': DateTime.now().millisecondsSinceEpoch.toString(),
        'queryModel.showCount': '200',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        'time': '0',
      },
    );
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    var totalCredit = 0.0;
    var gpaCreditSum = 0.0;
    var weightedGpaSum = 0.0;
    var failedCount = 0;

    final grades = <GradeItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final it = Map<String, dynamic>.from(raw);
      final credit = double.tryParse((it['xf'] ?? '').toString()) ?? 0.0;
      final gpaStr = (it['jd'] ?? '').toString().trim();
      final gpaVal = gpaStr.isNotEmpty ? double.tryParse(gpaStr) : null;
      final score = (it['cj'] ?? it['bfzcj'] ?? '').toString().trim();
      final scoreNum = double.tryParse(score);
      final isFailed = (scoreNum != null && scoreNum < 60) ||
          score.contains('不及格') ||
          score.contains('缺考') ||
          (gpaVal != null && gpaVal == 0 && credit > 0);
      if (isFailed) failedCount++;
      totalCredit += credit;
      if (gpaVal != null && credit > 0) {
        gpaCreditSum += credit;
        weightedGpaSum += gpaVal * credit;
      }

      final xnmmc = (it['xnmmc'] ?? it['xnm'] ?? '').toString();
      final xqmmc = (it['xqmmc'] ?? '').toString();
      grades.add(
        GradeItem(
          courseName: (it['kcmc'] ?? '').toString().trim(),
          credit: (it['xf'] ?? '').toString(),
          score: score,
          gpa: gpaStr,
          courseType: (it['kcxzmc'] ?? it['kclbmc'] ?? '').toString().trim(),
          examNature: (it['ksxz'] ?? '').toString().trim(),
          term: '$xnmmc 第$xqmmc学期'.trim(),
          teacher: (it['jsxname'] ?? it['jsxm'] ?? '').toString().trim(),
          college: (it['kkbmmc'] ?? it['jgmc'] ?? '').toString().trim(),
          isFailed: isFailed,
        ),
      );
    }

    final avgGpa = gpaCreditSum > 0
        ? (weightedGpaSum / gpaCreditSum).toStringAsFixed(3)
        : '—';
    return ZhengfangGradesResult(
      summary: GradeSummary(
        count: grades.length,
        totalCredit: double.parse(totalCredit.toStringAsFixed(1)),
        avgGpa: avgGpa,
        failedCount: failedCount,
      ),
      grades: grades,
    );
  }

  /// 3. 考试安排与开考倒计时
  Future<List<ExamItem>> fetchExams({String xnm = '', String xqm = ''}) async {
    final json = await _postJson(
      'kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105',
      'kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105&layout=default',
      {
        'xnm': xnm,
        'xqm': xqm,
        'ksmcdmb_id': '',
        'kch': '',
        'kc': '',
        'ksrq': '',
        'kkbm_id': '',
        '_search': 'false',
        'nd': DateTime.now().millisecondsSinceEpoch.toString(),
        'queryModel.showCount': '100',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        'time': '0',
      },
    );
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    final now = DateTime.now();
    final exams = <ExamItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final it = Map<String, dynamic>.from(raw);
      final timeStr = (it['kssj'] ?? '').toString().trim();
      int? daysLeft;
      final dm = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(timeStr);
      if (dm != null) {
        final dt = DateTime(
          int.parse(dm.group(1)!),
          int.parse(dm.group(2)!),
          int.parse(dm.group(3)!),
        );
        daysLeft = (dt.difference(DateTime(now.year, now.month, now.day)).inDays);
      }
      exams.add(
        ExamItem(
          courseName: (it['kcmc'] ?? '').toString().trim(),
          time: timeStr,
          room: (it['cdmc'] ?? '').toString().trim(),
          seat: (it['zwh'] ?? '').toString().trim(),
          campus: (it['xqmc'] ?? it['cdxqmc'] ?? '').toString().trim(),
          examName: (it['ksmc'] ?? '').toString().trim(),
          credit: (it['xf'] ?? '').toString().trim(),
          daysLeft: daysLeft,
        ),
      );
    }
    return exams;
  }

  /// 4. 空闲教室筛选项
  Future<FreeClassroomOptions> fetchFreeClassroomOptions() async {
    final resp = await client.request(
      jar,
      '${baseUrl}cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default',
    );
    if (resp.finalUrl.contains('login_slogin')) {
      loggedIn = false;
      throw Exception('正方会话已过期，请重新登录');
    }
    final campuses = parseSelectFromHtml(resp.text, 'xqh_id');
    final buildings = parseSelectFromHtml(resp.text, 'lh');
    return FreeClassroomOptions(
      campuses: campuses.options,
      buildings: buildings.options,
      selectedCampus: campuses.selected,
      selectedBuilding: buildings.selected,
    );
  }

  /// 5. 空闲教室查询（周次/节次位掩码）
  Future<List<FreeClassroomItem>> fetchFreeClassrooms({
    required String xnm,
    required String xqm,
    String xqhId = '',
    String lh = '',
    int week = 1,
    int weekday = 1,
    int startSec = 1,
    int endSec = 2,
  }) async {
    final w = week.clamp(1, 25);
    final wd = weekday.clamp(1, 7);
    final s1 = startSec.clamp(1, 12);
    final s2 = endSec.clamp(s1, 12);
    final zcdMask = 1 << (w - 1);
    var jcdMask = 0;
    for (var s = s1; s <= s2; s++) {
      jcdMask |= 1 << (s - 1);
    }

    final json = await _postJson(
      'cdjy/cdjy_cxKxcdlb.html?doType=query&gnmkdm=N2155',
      'cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default',
      {
        'fwzt': 'cx',
        'xqh_id': xqhId,
        'xnm': xnm,
        'xqm': xqm,
        'cdlb_id': '',
        'cdejlb_id': '',
        'qszws': '',
        'jszws': '',
        'cdmc': '',
        'lh': lh,
        'jyfs': '0',
        'cdjylx': '',
        'sfbhkc': '',
        'zcd': zcdMask.toString(),
        'xqj': wd.toString(),
        'jcd': jcdMask.toString(),
        '_search': 'false',
        'nd': DateTime.now().millisecondsSinceEpoch.toString(),
        'queryModel.showCount': '60',
        'queryModel.currentPage': '1',
        'queryModel.sortName': 'cdbh',
        'queryModel.sortOrder': 'asc',
        'time': '0',
      },
    );
    final items = json['items'] is List ? json['items'] as List : const [];
    final rooms = <FreeClassroomItem>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final it = Map<String, dynamic>.from(raw);
      rooms.add(
        FreeClassroomItem(
          name: (it['cdmc'] ?? it['cdbh'] ?? '').toString().trim(),
          seats: (it['zws'] ?? '').toString().trim(),
          type: (it['cdlbmc'] ?? '').toString().trim(),
          building: (it['jxlmc'] ?? '').toString().trim(),
          campus: (it['xqmc'] ?? '').toString().trim(),
        ),
      );
    }
    return rooms;
  }

  /// 6. 个人学籍与教务公告
  Future<({StudentProfile profile, List<AcademicNewsItem> news})>
      fetchProfileAndNews() async {
    var profile = StudentProfile(name: studentName);
    final news = <AcademicNewsItem>[];

    try {
      final pResp = await client.request(
        jar,
        '${baseUrl}xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801&layout=default',
      );
      final html = pResp.text;
      String pick(String label) {
        final m = RegExp(
          '$label[：:]*</label>[\\s\\S]{0,160}?<p[^>]*>([\\s\\S]*?)</p>',
          caseSensitive: false,
        ).firstMatch(html);
        return m == null
            ? ''
            : (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
      }

      profile = StudentProfile(
        name: pick('姓名').isNotEmpty ? pick('姓名') : studentName,
        studentId: pick('学号'),
        college: pick('学院名称').isNotEmpty ? pick('学院名称') : pick('院系'),
        major: pick('专业名称').isNotEmpty ? pick('专业名称') : pick('专业'),
        className: pick('班级名称').isNotEmpty ? pick('班级名称') : pick('班级'),
        grade: pick('年级'),
      );
    } catch (_) {}

    try {
      final nResp = await client.request(
        jar,
        '${baseUrl}xtgl/index_cxNews.html?localeKey=zh_CN&gnmkdm=index',
        headers: {'X-Requested-With': 'XMLHttpRequest'},
      );
      for (final m in RegExp(
        r'<a[^>]*>([\s\S]*?)</a>[\s\S]{0,120}?(\d{4}-\d{2}-\d{2})',
        caseSensitive: false,
      ).allMatches(nResp.text)) {
        final title = (m.group(1) ?? '')
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (title.length > 2) {
          news.add(AcademicNewsItem(title: title, date: m.group(2) ?? ''));
        }
      }
    } catch (_) {}

    return (profile: profile, news: news);
  }
}
