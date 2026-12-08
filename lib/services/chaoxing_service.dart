import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:pointycastle/export.dart';
import 'package:qingzhou_campus/models/chaoxing_models.dart';

/// 学习通（超星）只读接口客户端（直连官方接口，本地持久化会话）
class ChaoxingService {
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
  static const String _aesKeyStr = 'u2oh6Vu^HWe4_AES';

  static const String urlLogin = 'https://passport2.chaoxing.com/fanyalogin';
  static const String urlWebLogin =
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com';
  static const String urlBase = 'https://i.chaoxing.com/base';
  static const String urlCourseList =
      'https://mooc2-ans.chaoxing.com/mooc2-ans/visit/courselistdata';
  static const String urlStuMiddle =
      'https://mooc1.chaoxing.com/visit/stucoursemiddle';
  static const String urlWorkList =
      'https://mooc1.chaoxing.com/mooc2/work/list';
  static const String urlNoticeList =
      'https://notice.chaoxing.com/pc/notice/getNoticeList';
  static const String urlExamList =
      'https://mooc1-api.chaoxing.com/exam-ans/exam/test/examcode/examlist';

  final Dio _dio;
  final Map<String, String> _cookies = {};
  String? _cachedBaseHtml;

  ChaoxingService()
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            validateStatus: (_) => true,
            headers: {'User-Agent': _ua},
          ),
        );

  Map<String, String> get cookies => Map.unmodifiable(_cookies);

  String get cookieHeader =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  void setCookies(Map<String, String> map) {
    _cookies
      ..clear()
      ..addAll(map);
    _cachedBaseHtml = null;
  }

  void clearCookies() {
    _cookies.clear();
    _cachedBaseHtml = null;
  }

  static String aesEncrypt(String plainText) {
    final keyBytes = Uint8List.fromList(utf8.encode(_aesKeyStr));
    final params = PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>,
        CipherParameters?>(
      ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), keyBytes),
      null,
    );
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
    cipher.init(true, params);
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(plainText)));
    return base64Encode(encrypted);
  }

  void _captureCookies(Response resp) {
    final list = resp.headers['set-cookie'];
    if (list == null) return;
    for (final raw in list) {
      final kv = raw.split(';').first.trim();
      final idx = kv.indexOf('=');
      if (idx <= 0) continue;
      final name = kv.substring(0, idx).trim();
      final val = kv.substring(idx + 1).trim();
      if (val.isEmpty || val == 'deleteMe') {
        _cookies.remove(name);
      } else {
        _cookies[name] = val;
      }
    }
  }

  bool _isLoginRedirect(Response resp) {
    final realUrl = resp.realUri.toString();
    final body = resp.data?.toString() ?? '';
    return realUrl.contains('passport2.chaoxing.com/login') ||
        body.contains('passport2.chaoxing.com/login') ||
        (body.contains('用户登录') && body.contains('fanyalogin'));
  }

  Future<Response<dynamic>> _get(
    String url, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final resp = await _dio.get(
      url,
      queryParameters: queryParameters,
      options: Options(headers: {
        'User-Agent': _ua,
        if (_cookies.isNotEmpty) 'Cookie': cookieHeader,
      }),
    );
    _captureCookies(resp);
    return resp;
  }

  Future<Response<dynamic>> _post(
    String url, {
    Map<String, dynamic>? data,
  }) async {
    final resp = await _dio.post(
      url,
      data: data,
      options: Options(
        contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
        headers: {
          'User-Agent': _ua,
          if (_cookies.isNotEmpty) 'Cookie': cookieHeader,
        },
      ),
    );
    _captureCookies(resp);
    return resp;
  }

  Future<({bool ok, String message})> loginWithPassword({
    required String phone,
    required String password,
  }) async {
    try {
      final resp = await _post(
        urlLogin,
        data: {
          'fid': '-1',
          'uname': aesEncrypt(phone.trim()),
          'password': aesEncrypt(password),
          'refer': 'https%3A%2F%2Fi.chaoxing.com',
          't': 'true',
          'forbidotherlogin': '0',
          'validate': '',
          'doubleFactorLogin': '0',
          'independentId': '0',
        },
      );
      final raw = resp.data;
      final Map<String, dynamic> body = raw is Map
          ? Map<String, dynamic>.from(raw)
          : jsonDecode(raw.toString()) as Map<String, dynamic>;
      final ok = body['status'] == true;
      final msg = (body['msg2'] ?? '').toString().trim();
      if (ok) {
        _cachedBaseHtml = null;
        return (ok: true, message: msg.isNotEmpty ? msg : '登录成功');
      }
      return (
        ok: false,
        message: msg.isNotEmpty ? msg : '账号密码错误或触发验证码，请改用网页登录'
      );
    } catch (e) {
      return (ok: false, message: '登录请求异常: $e');
    }
  }

  Future<ChaoxingProfile> fetchProfile() async {
    final resp = await _get(urlBase);
    if (_isLoginRedirect(resp)) {
      throw Exception('学习通登录已过期，请重新登录');
    }
    final html = resp.data?.toString() ?? '';
    _cachedBaseHtml = html;

    final nameMatch =
        RegExp(r'aria-label="账号：([^"<]{1,20})"').firstMatch(html) ??
            RegExp(r'账号：([^<\s]{1,20})').firstMatch(html);
    final schoolMatch =
        RegExp(r'id="siteName"[^>]*title="([^"]+)"').firstMatch(html);
    final uidMatch = RegExp(r"var uid =\s*'?(\d+)'?").firstMatch(html);
    final fidMatch = RegExp(r'"fid"\s*:\s*"?(\d+)"?').firstMatch(html) ??
        RegExp(r"var fid = '(\d+)'").firstMatch(html);

    return ChaoxingProfile(
      name: nameMatch?.group(1)?.trim() ?? '学习通用户',
      school: schoolMatch?.group(1)?.trim() ?? '',
      uid: uidMatch?.group(1) ?? '',
      fid: fidMatch?.group(1) ?? '427',
    );
  }

  Future<List<ChaoxingCourse>> fetchCourses() async {
    String baseHtml = _cachedBaseHtml ?? '';
    if (baseHtml.isEmpty) {
      final resp = await _get(urlBase);
      if (_isLoginRedirect(resp)) throw Exception('学习通登录已过期，请重新登录');
      baseHtml = resp.data?.toString() ?? '';
      _cachedBaseHtml = baseHtml;
    }
    final fidMatch = RegExp(r'"fid"\s*:\s*"?(\d+)"?').firstMatch(baseHtml) ??
        RegExp(r"var fid = '(\d+)'").firstMatch(baseHtml);
    final fid = fidMatch?.group(1) ?? '427';

    final resp = await _get(
      urlCourseList,
      queryParameters: {
        'courseType': 1,
        'courseFid': fid,
        'courseTeacherid': 0,
        'courseOrderBy': 0,
      },
    );
    if (_isLoginRedirect(resp)) throw Exception('学习通登录已过期，请重新登录');

    final html = resp.data?.toString() ?? '';
    final List<ChaoxingCourse> courses = [];
    final Set<String> seen = {};
    final reg =
        RegExp(r'stucoursemiddle\?courseid=(\d+)&clazzid=(\d+)&cpi=(\d+)');

    for (final m in reg.allMatches(html)) {
      final cid = m.group(1)!;
      final clazz = m.group(2)!;
      final cpi = m.group(3)!;
      if (!seen.add('$cid-$clazz-$cpi')) continue;

      final seg = html.substring(m.end, (m.end + 2500).clamp(0, html.length));
      final nameMatch =
          RegExp(r'course-name[^>]*title="([^"]+)"').firstMatch(seg);
      final name = _decodeText(nameMatch?.group(1) ?? '未命名课程');
      final tp =
          RegExp(r'<p class="line2 color3"[^>]*title="([^"]+)"').firstMatch(seg);
      courses.add(ChaoxingCourse(
        name: name,
        teacher: _decodeText(tp?.group(1) ?? ''),
        courseId: cid,
        clazzId: clazz,
        cpi: cpi,
      ));
    }
    return courses;
  }

  Future<List<ChaoxingHomeworkItem>> fetchAllHomework({
    void Function(int current, int total, String courseName)? onProgress,
  }) async {
    final courses = await fetchCourses();
    final List<ChaoxingHomeworkItem> allItems = [];
    final now = DateTime.now();

    for (int i = 0; i < courses.length; i++) {
      final c = courses[i];
      onProgress?.call(i + 1, courses.length, c.name);
      try {
        final midResp = await _get(
          urlStuMiddle,
          queryParameters: {
            'courseid': c.courseId,
            'clazzid': c.clazzId,
            'cpi': c.cpi,
            'ismooc2': 1,
            'v': 2,
          },
        );
        if (_isLoginRedirect(midResp)) throw Exception('学习通登录已过期，请重新登录');
        final midHtml = midResp.data?.toString() ?? '';
        final workEnc = _hiddenValue(midHtml, 'workEnc');
        final openc = _hiddenValue(midHtml, 'openc');
        final pageEnc = _hiddenValue(midHtml, 'enc');
        if (workEnc.isEmpty) continue;

        final listResp = await _get(
          urlWorkList,
          queryParameters: {
            'courseId': c.courseId,
            'classId': c.clazzId,
            'cpi': c.cpi,
            'ut': 's',
            'openc': openc,
            'enc': workEnc,
            't': DateTime.now().millisecondsSinceEpoch,
            'stuenc': pageEnc,
            'isdisplaytable': 2,
          },
        );
        final listHtml = listResp.data?.toString() ?? '';
        final itemReg = RegExp(
          r'<li onclick="goTask\(this\);" data="([^"]+)"[\s\S]*?'
          r'<p class="overHidden2 fl">([^<]+)</p>[\s\S]*?'
          r'<p class="status fl">([^<]*)</p>',
        );

        for (final m in itemReg.allMatches(listHtml)) {
          final url = Uri.decodeFull(m.group(1) ?? '');
          final title = _decodeText((m.group(2) ?? '').trim());
          final status = _decodeText((m.group(3) ?? '').trim());
          var item = ChaoxingHomeworkItem(
            courseName: c.name,
            title: title,
            status: status.isEmpty ? '未知' : status,
            url: url,
          );
          if (item.isPending && url.startsWith('http')) {
            try {
              final dResp = await _get(url);
              final detail = _parseHomeworkDetail(
                dResp.data?.toString() ?? '',
                now,
              );
              item = ChaoxingHomeworkItem(
                courseName: item.courseName,
                title: detail.title ?? item.title,
                status: item.status,
                url: item.url,
                deadlineText: detail.deadlineText,
                deadline: detail.deadline,
                score: detail.score,
              );
            } catch (_) {}
          }
          allItems.add(item);
        }
      } catch (e) {
        if (e.toString().contains('过期')) rethrow;
      }
    }

    allItems.sort((a, b) {
      if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
      final da = a.deadline;
      final db = b.deadline;
      if (da == null && db == null) return a.courseName.compareTo(b.courseName);
      if (da == null) return 1;
      if (db == null) return -1;
      final aPast = da.isBefore(now);
      final bPast = db.isBefore(now);
      if (aPast != bPast) return aPast ? 1 : -1;
      return da.compareTo(db);
    });

    return allItems;
  }

  Future<List<ChaoxingNotice>> fetchNotices({int limit = 60}) async {
    final List<ChaoxingNotice> out = [];
    String lastId = '';

    for (int page = 0; page < 4; page++) {
      final resp = await _post(
        urlNoticeList,
        data: {
          'type': '0',
          'notice_type': '0',
          'lastValue': lastId,
          'sort': '0',
          'folderUUID': '',
          'kw': '',
          'startTime': '',
          'endTime': '',
          'gKw': '',
          'gName': '',
          'year': '',
          'tag': '',
          'fidsCode': '',
          'filterSenderPuids': '',
          'filterTags': '',
        },
      );
      if (_isLoginRedirect(resp)) throw Exception('学习通登录已过期，请重新登录');
      final raw = resp.data;
      final Map<String, dynamic> j = raw is Map
          ? Map<String, dynamic>.from(raw)
          : jsonDecode(raw.toString()) as Map<String, dynamic>;
      if (j['status'] != true) {
        throw Exception('通知拉取失败: ${j['msg'] ?? '接口异常'}');
      }
      final noticesMap = j['notices'] is Map
          ? Map<String, dynamic>.from(j['notices'] as Map)
          : <String, dynamic>{};
      final list = noticesMap['list'] is List ? noticesMap['list'] as List : [];
      for (final rawItem in list) {
        if (rawItem is! Map) continue;
        final it = Map<String, dynamic>.from(rawItem);
        final title = _stripTags((it['title'] ?? '').toString());
        final content = _stripTags((it['content'] ?? '').toString());
        final sender = (it['createrName'] ?? it['senderName'] ?? '').toString();
        final sendTime =
            (it['sendTime'] ?? it['completeTime'] ?? '').toString();
        final isRead = it['isread']?.toString() != '0';
        final id = (it['idCode'] ?? it['id'] ?? '$title-$sendTime').toString();
        out.add(ChaoxingNotice(
          id: id,
          title: title.isEmpty ? '无标题通知' : title,
          content: content,
          sender: sender,
          sendTime: sendTime,
          isRead: isRead,
        ));
      }
      lastId = (noticesMap['lastGetId'] ?? '').toString();
      if (list.isEmpty || noticesMap['lastPage'] == true || out.length >= limit) {
        break;
      }
    }
    return out.take(limit).toList();
  }

  Future<List<ChaoxingExamItem>> fetchExams() async {
    final resp = await _get(urlExamList);
    if (_isLoginRedirect(resp)) throw Exception('学习通登录已过期，请重新登录');
    final html = resp.data?.toString() ?? '';
    final List<ChaoxingExamItem> exams = [];
    final rowReg = RegExp(r'<tr[^>]*class="dataTr"[^>]*>([\s\S]*?)</tr>');
    final tdReg = RegExp(r'<td[^>]*>([\s\S]*?)</td>');

    for (final rm in rowReg.allMatches(html)) {
      final tds = tdReg
          .allMatches(rm.group(1) ?? '')
          .map((m) => _stripTags(m.group(1) ?? ''))
          .toList();
      if (tds.length >= 7 && tds[1].isNotEmpty) {
        exams.add(ChaoxingExamItem(
          name: tds[1],
          timeRange: tds[2],
          status: tds[4],
          answerStatus: tds[5],
          score: tds[6],
        ));
      }
    }
    return exams;
  }

  static ({String? title, String? deadlineText, DateTime? deadline, String? score})
      _parseHomeworkDetail(String html, DateTime ref) {
    final text = _stripTags(html);
    String? title;
    final qIdx = RegExp(r'题量[:：]').firstMatch(text);
    if (qIdx != null) {
      final head = text.substring(0, qIdx.start);
      final k = head.lastIndexOf('作业详情');
      if (k >= 0) {
        final t = head.substring(k + 4).trim();
        if (t.isNotEmpty) title = t;
      }
    }
    final timeMatch = RegExp(
      r'作答时间[:：]\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})\s*至\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})',
    ).firstMatch(text);
    final scoreMatch = RegExp(r'智能分析\s*(\d+(?:\.\d+)?)\s*分').firstMatch(text) ??
        RegExp(r'(?:得分|总评|成绩|批阅)[:：]?\s*(\d+(?:\.\d+)?)\s*分')
            .firstMatch(text);

    final deadlineText = timeMatch?.group(2);
    final deadline = deadlineText != null ? _nearestDate(deadlineText, ref) : null;
    return (
      title: title,
      deadlineText: deadlineText,
      deadline: deadline,
      score: scoreMatch?.group(1),
    );
  }

  static DateTime? _nearestDate(String mdHm, DateTime ref) {
    final m = RegExp(r'(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})')
        .firstMatch(mdHm.trim());
    if (m == null) return null;
    final mo = int.parse(m.group(1)!);
    final d = int.parse(m.group(2)!);
    final hh = int.parse(m.group(3)!);
    final mm = int.parse(m.group(4)!);
    DateTime? best;
    int? bestDiff;
    for (final y in [ref.year - 1, ref.year, ref.year + 1]) {
      final cand = DateTime(y, mo, d, hh, mm);
      if (cand.month != mo || cand.day != d) continue;
      final diff = cand.difference(ref).inDays.abs();
      if (best == null || diff < bestDiff!) {
        best = cand;
        bestDiff = diff;
      }
    }
    return best;
  }

  static String _hiddenValue(String html, String id) {
    final m1 = RegExp('id="$id"[^>]*value="([^"]*)"').firstMatch(html);
    if (m1 != null) return m1.group(1) ?? '';
    final m2 = RegExp('value="([^"]*)"[^>]*id="$id"').firstMatch(html);
    return m2?.group(1) ?? '';
  }

  static String _stripTags(String raw) {
    if (raw.isEmpty) return '';
    return (html_parser.parseFragment(raw).text ?? raw)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _decodeText(String raw) {
    if (raw.isEmpty) return '';
    return html_parser.parseFragment(raw).text ?? raw;
  }
}
