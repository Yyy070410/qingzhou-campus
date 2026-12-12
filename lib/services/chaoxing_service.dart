import 'dart:convert';
import 'dart:typed_data';

import '../core/cookie_jar.dart';
import '../core/crypto_utils.dart';
import '../models/campus_models.dart';

String _stripTags(String raw) {
  return raw
      .replaceAll(
        RegExp(r'<script[\s\S]*?</script>|<style[\s\S]*?</style>',
            caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _hiddenValue(String html, String id) {
  final m1 = RegExp('id="$id"[^>]*value="([^"]*)"', caseSensitive: false)
      .firstMatch(html);
  if (m1 != null) return m1.group(1) ?? '';
  final m2 = RegExp('value="([^"]*)"[^>]*id="$id"', caseSensitive: false)
      .firstMatch(html);
  return m2?.group(1) ?? '';
}

DateTime? _nearestDate(String mdHm) {
  final m = RegExp(r'(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})').firstMatch(mdHm);
  if (m == null) return null;
  final now = DateTime.now();
  final mo = int.parse(m.group(1)!);
  final d = int.parse(m.group(2)!);
  final hh = int.parse(m.group(3)!);
  final mm = int.parse(m.group(4)!);
  DateTime? best;
  int? bestDiff;
  for (final y in [now.year - 1, now.year, now.year + 1]) {
    final cand = DateTime(y, mo, d, hh, mm);
    if (cand.month != mo || cand.day != d) continue;
    final diff = (cand.millisecondsSinceEpoch - now.millisecondsSinceEpoch).abs();
    if (bestDiff == null || diff < bestDiff) {
      bestDiff = diff;
      best = cand;
    }
  }
  return best;
}

const _doneMarks = ['已完成', '已提交', '待批阅', '已批阅', '已批改'];
bool _isPending(String status) => !_doneMarks.any((m) => status.contains(m));

class ChaoxingQrInitResult {
  final String uuid;
  final Uint8List qrBytes;

  const ChaoxingQrInitResult({required this.uuid, required this.qrBytes});
}

class ChaoxingPollResult {
  final bool ok;
  final String state; // waiting | scanned | confirmed | expired | error
  final String message;
  final ChaoxingProfile? profile;

  const ChaoxingPollResult({
    required this.ok,
    required this.state,
    required this.message,
    this.profile,
  });
}

class ChaoxingCourseEntry {
  final String name;
  final String teacher;
  final String courseId;
  final String clazzId;
  final String cpi;

  const ChaoxingCourseEntry({
    required this.name,
    required this.teacher,
    required this.courseId,
    required this.clazzId,
    required this.cpi,
  });
}

/// 超星学习通客户端（与 lab-web/chaoxing.mjs 完全一致）
class ChaoxingService {
  final AppCookieJar jar;
  final HttpSessionClient client;

  bool loggedIn = false;
  String _qrUuid = '';
  String _qrEnc = '';
  String _baseHtml = '';
  ChaoxingProfile? profile;

  ChaoxingService({AppCookieJar? jar, HttpSessionClient? client})
      : jar = jar ?? AppCookieJar(),
        client = client ?? HttpSessionClient();

  /// 方式 1：生成学习通 App 扫码登录二维码
  Future<ChaoxingQrInitResult> initQrLogin() async {
    jar.clear();
    final resp = await client.request(
      jar,
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com',
    );
    _qrUuid = _hiddenValue(resp.text, 'uuid');
    _qrEnc = _hiddenValue(resp.text, 'enc');
    if (_qrUuid.isEmpty || _qrEnc.isEmpty) {
      throw Exception('未能从学习通登录页提取扫码 uuid/enc');
    }

    final qrResp = await client.request(
      jar,
      'https://passport2.chaoxing.com/createqr?uuid=${Uri.encodeQueryComponent(_qrUuid)}&fid=-1',
      headers: {'Referer': 'https://passport2.chaoxing.com/login'},
      binary: true,
    );
    return ChaoxingQrInitResult(uuid: _qrUuid, qrBytes: qrResp.bytes);
  }

  /// 轮询扫码状态（官方 /getauthstatus/v2）
  Future<ChaoxingPollResult> pollQrStatus() async {
    if (_qrUuid.isEmpty || _qrEnc.isEmpty) {
      return const ChaoxingPollResult(
        ok: false,
        state: 'not_initialized',
        message: '请先生成二维码',
      );
    }

    final body = [
      'enc=${Uri.encodeQueryComponent(_qrEnc)}',
      'uuid=${Uri.encodeQueryComponent(_qrUuid)}',
      'doubleFactorLogin=0',
      'forbidotherlogin=0',
    ].join('&');

    final resp = await client.request(
      jar,
      'https://passport2.chaoxing.com/getauthstatus/v2',
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Origin': 'https://passport2.chaoxing.com',
        'Referer': 'https://passport2.chaoxing.com/login',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: body,
    );

    Map<String, dynamic> json;
    try {
      json = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
    } catch (_) {
      final preview =
          resp.text.length > 100 ? resp.text.substring(0, 100) : resp.text;
      return ChaoxingPollResult(ok: false, state: 'error', message: preview);
    }

    if (json['status'] == true) {
      loggedIn = true;
      profile = await fetchProfile();
      return ChaoxingPollResult(
        ok: true,
        state: 'confirmed',
        message: '扫码登录成功',
        profile: profile,
      );
    }
    final type = (json['type'] ?? '').toString();
    if (type == '4') {
      final nick = (json['nickname'] ?? '').toString();
      return ChaoxingPollResult(
        ok: false,
        state: 'scanned',
        message: '已扫码${nick.isNotEmpty ? '（$nick）' : ''}，请在学习通确认登录',
      );
    }
    if (type == '2') {
      return const ChaoxingPollResult(
        ok: false,
        state: 'expired',
        message: '二维码已过期，请点击刷新',
      );
    }
    return ChaoxingPollResult(
      ok: false,
      state: 'waiting',
      message: (json['mes'] ?? '等待手机学习通扫码...').toString(),
    );
  }

  /// 方式 2：手机号 + 密码直连登录（AES-128-CBC + 单次编码 refer）
  Future<({bool ok, String message, ChaoxingProfile? profile})>
      loginWithPassword(String phone, String password) async {
    jar.clear();
    await client.request(
      jar,
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com',
    );
    final form = [
      'fid=-1',
      'uname=${Uri.encodeQueryComponent(chaoxingAesEncrypt(phone.trim()))}',
      'password=${Uri.encodeQueryComponent(chaoxingAesEncrypt(password))}',
      'refer=https%3A%2F%2Fi.chaoxing.com',
      't=true',
      'forbidotherlogin=0',
      'validate=',
      'doubleFactorLogin=0',
      'independentId=0',
      'independentNameId=0',
    ].join('&');

    final resp = await client.request(
      jar,
      'https://passport2.chaoxing.com/fanyalogin',
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'Origin': 'https://passport2.chaoxing.com',
        'Referer': 'https://passport2.chaoxing.com/login',
        'X-Requested-With': 'XMLHttpRequest',
      },
      body: form,
    );

    Map<String, dynamic> json;
    try {
      json = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
    } catch (_) {
      final preview =
          resp.text.length > 100 ? resp.text.substring(0, 100) : resp.text;
      return (ok: false, message: '学习通返回异常: $preview', profile: null);
    }

    if (json['status'] == true) {
      loggedIn = true;
      profile = await fetchProfile();
      return (ok: true, message: '登录成功', profile: profile);
    }
    return (
      ok: false,
      message: (json['msg2'] ?? '账号密码错误或触发验证码，推荐使用扫码登录').toString(),
      profile: null,
    );
  }

  Future<ChaoxingProfile> fetchProfile() async {
    final resp = await client.request(jar, 'https://i.chaoxing.com/base');
    if (resp.finalUrl.contains('passport2.chaoxing.com/login')) {
      loggedIn = false;
      throw Exception('学习通未登录或会话已失效');
    }
    _baseHtml = resp.text;
    final name =
        (RegExp(r'aria-label="账号：([^"<]{1,20})"').firstMatch(_baseHtml) ??
                    RegExp(r'账号：([^<\s]{1,20})').firstMatch(_baseHtml))
                ?.group(1)
                ?.trim() ??
            '学习通用户';
    final school =
        RegExp(r'id="siteName"[^>]*title="([^"]+)"').firstMatch(_baseHtml)?.group(1)?.trim() ??
            '';
    final uid = RegExp(r"var uid =\s*'?(\d+)'?").firstMatch(_baseHtml)?.group(1) ?? '';
    final fid = (RegExp(r'"fid"\s*:\s*"?(\d+)"?').firstMatch(_baseHtml) ??
                RegExp(r"var fid = '(\d+)'").firstMatch(_baseHtml))
            ?.group(1) ??
        '427';
    loggedIn = true;
    profile = ChaoxingProfile(name: name, school: school, uid: uid, fid: fid);
    return profile!;
  }

  Future<List<ChaoxingCourseEntry>> fetchCourses() async {
    if (_baseHtml.isEmpty) await fetchProfile();
    final fid = (RegExp(r'"fid"\s*:\s*"?(\d+)"?').firstMatch(_baseHtml) ??
                RegExp(r"var fid = '(\d+)'").firstMatch(_baseHtml))
            ?.group(1) ??
        '427';
    final url =
        'https://mooc2-ans.chaoxing.com/mooc2-ans/visit/courselistdata'
        '?courseType=1&courseFid=$fid&courseTeacherid=0&courseOrderBy=0';
    final resp = await client.request(jar, url);
    final html = resp.text;

    final courses = <ChaoxingCourseEntry>[];
    final seen = <String>{};
    final reg = RegExp(r'stucoursemiddle\?courseid=(\d+)&clazzid=(\d+)&cpi=(\d+)');
    for (final m in reg.allMatches(html)) {
      final courseId = m.group(1)!;
      final clazzId = m.group(2)!;
      final cpi = m.group(3)!;
      final key = '$courseId-$clazzId-$cpi';
      if (!seen.add(key)) continue;
      final start = m.end;
      final end = (start + 2500) > html.length ? html.length : start + 2500;
      final seg = html.substring(start, end);
      final name = _stripTags(
        RegExp(r'course-name[^>]*title="([^"]+)"').firstMatch(seg)?.group(1) ??
            '未命名课程',
      );
      final teacher = _stripTags(
        RegExp(r'<p class="line2 color3"[^>]*title="([^"]+)"')
                .firstMatch(seg)
                ?.group(1) ??
            '',
      );
      courses.add(
        ChaoxingCourseEntry(
          name: name,
          teacher: teacher,
          courseId: courseId,
          clazzId: clazzId,
          cpi: cpi,
        ),
      );
    }
    return courses;
  }

  Future<({int coursesCount, List<ChaoxingHomework> items})>
      fetchAllHomework() async {
    final courses = await fetchCourses();
    final items = <ChaoxingHomework>[];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (final c in courses) {
      try {
        final midUrl =
            'https://mooc1.chaoxing.com/visit/stucoursemiddle'
            '?courseid=${c.courseId}&clazzid=${c.clazzId}&cpi=${c.cpi}&ismooc2=1&v=2';
        final midResp = await client.request(jar, midUrl);
        final workEnc = _hiddenValue(midResp.text, 'workEnc');
        final openc = _hiddenValue(midResp.text, 'openc');
        final pageEnc = _hiddenValue(midResp.text, 'enc');
        if (workEnc.isEmpty) continue;

        final listUrl =
            'https://mooc1.chaoxing.com/mooc2/work/list'
            '?courseId=${c.courseId}&classId=${c.clazzId}&cpi=${c.cpi}&ut=s'
            '&openc=${Uri.encodeQueryComponent(openc)}'
            '&enc=${Uri.encodeQueryComponent(workEnc)}'
            '&t=${DateTime.now().millisecondsSinceEpoch}'
            '&stuenc=${Uri.encodeQueryComponent(pageEnc)}&isdisplaytable=2';
        final listResp = await client.request(jar, listUrl);
        final itemReg = RegExp(
          r'<li onclick="goTask\(this\);" data="([^"]+)"[\s\S]*?<p class="overHidden2 fl">([^<]+)</p>[\s\S]*?<p class="status fl">([^<]*)</p>',
        );

        for (final hm in itemReg.allMatches(listResp.text)) {
          String taskUrl;
          try {
            taskUrl = Uri.decodeComponent(hm.group(1) ?? '');
          } catch (_) {
            taskUrl = hm.group(1) ?? '';
          }
          final title = _stripTags(hm.group(2) ?? '');
          final status = _stripTags(hm.group(3) ?? '');
          final cleanStatus = status.isEmpty ? '未知' : status;
          final pending = _isPending(cleanStatus);
          String? deadlineText;
          String? deadlineIso;
          String? score;

          if (pending && taskUrl.startsWith('http')) {
            try {
              final dResp = await client.request(jar, taskUrl);
              final dText = _stripTags(dResp.text);
              final tm = RegExp(
                r'作答时间[:：]\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})\s*至\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})',
              ).firstMatch(dText);
              if (tm != null) {
                deadlineText = tm.group(2);
                final dt = _nearestDate(deadlineText!);
                if (dt != null) deadlineIso = dt.toIso8601String();
              }
              final sm = RegExp(r'智能分析\s*(\d+(?:\.\d+)?)\s*分').firstMatch(dText) ??
                  RegExp(r'(?:得分|总评|成绩|批阅)[:：]?\s*(\d+(?:\.\d+)?)\s*分')
                      .firstMatch(dText);
              if (sm != null) score = sm.group(1);
            } catch (_) {}
          }

          items.add(
            ChaoxingHomework(
              courseName: c.name,
              title: title,
              status: cleanStatus,
              pending: pending,
              url: taskUrl,
              deadlineText: deadlineText,
              deadlineIso: deadlineIso,
              score: score,
            ),
          );
        }
      } catch (_) {}
    }

    items.sort((a, b) {
      if (a.pending != b.pending) return a.pending ? -1 : 1;
      final ta = a.deadlineIso != null
          ? DateTime.tryParse(a.deadlineIso!)?.millisecondsSinceEpoch
          : null;
      final tb = b.deadlineIso != null
          ? DateTime.tryParse(b.deadlineIso!)?.millisecondsSinceEpoch
          : null;
      if (ta == null && tb == null) return a.courseName.compareTo(b.courseName);
      if (ta == null) return 1;
      if (tb == null) return -1;
      final pa = ta < nowMs;
      final pb = tb < nowMs;
      if (pa != pb) return pa ? 1 : -1;
      return ta.compareTo(tb);
    });

    return (coursesCount: courses.length, items: items);
  }

  Future<List<ChaoxingNotice>> fetchNotices({int limit = 50}) async {
    final out = <ChaoxingNotice>[];
    var lastId = '';

    for (var page = 0; page < 4; page++) {
      final form = {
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
      };
      final body = form.entries
          .map((e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&');

      final resp = await client.request(
        jar,
        'https://notice.chaoxing.com/pc/notice/getNoticeList',
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        },
        body: body,
      );
      final j = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
      if (j['status'] != true) {
        throw Exception((j['msg'] ?? '获取通知失败').toString());
      }
      final notices = j['notices'] is Map
          ? Map<String, dynamic>.from(j['notices'] as Map)
          : <String, dynamic>{};
      final list = notices['list'] is List ? notices['list'] as List : const [];
      for (final raw in list) {
        if (raw is! Map) continue;
        final it = Map<String, dynamic>.from(raw);
        out.add(
          ChaoxingNotice(
            id: (it['idCode'] ?? it['id'] ?? '${out.length}').toString(),
            title: _stripTags((it['title'] ?? '无标题通知').toString()),
            content: _stripTags((it['content'] ?? '').toString()),
            sender: (it['createrName'] ?? it['senderName'] ?? '').toString(),
            sendTime: (it['sendTime'] ?? it['completeTime'] ?? '').toString(),
            isRead: (it['isread'] ?? '1').toString() != '0',
          ),
        );
      }
      lastId = (notices['lastGetId'] ?? '').toString();
      if (list.isEmpty || notices['lastPage'] == true || out.length >= limit) {
        break;
      }
    }

    return out.length > limit ? out.sublist(0, limit) : out;
  }
}
