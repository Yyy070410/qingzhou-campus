import 'dart:convert';

import '../core/cookie_jar.dart';
import '../core/crypto_utils.dart';
import '../models/campus_models.dart';

class VerifiedPlatformUrls {
  static const taobaoLogin = 'https://login.m.taobao.com/login.htm';
  static const taobaoIdentityH5 =
      'https://pages-fast.m.taobao.com/wow/z/uniapp/1011717/last-mile-fe/end-collect-platform/identity-code';
  static const taobaoParcelsH5 =
      'https://pages-fast.m.taobao.com/wow/z/uniapp/1100333/last-mile-fe/m-end-school-tab/home';

  static const pddLogin =
      'https://m.pinduoduo.net/login.html?from=https%3A%2F%2Fm.pinduoduo.net%2Fmdkd%2Fpackage%3Ftab%3DID_CODE';
  static const pddIdentityH5 =
      'https://m.pinduoduo.net/mdkd/package?tab=ID_CODE';
  static const pddParcelsH5 =
      'https://m.pinduoduo.net/mdkd/package?tab=PACKAGE';

  static const jdLogin =
      'https://plogin.m.jd.com/login/login?appid=300&returnurl=https%3A%2F%2Fhome.m.jd.com%2FmyJd%2Fhome.action';
  static const jdIdentityH5 =
      'https://convenient-h5.jd.com/identityCode?channel=xueshengjirukou';
  static const jdParcelsH5 = 'https://logistics-mrd.jd.com/v3/search';
}

class TaobaoCainiaoResult {
  final String? cainiaoCode;
  final int? cainiaoTtlSec;
  final String? cainiaoError;
  final String? taobaoCode;
  final int? taobaoTtlSec;
  final String? taobaoError;
  final List<ParcelItem> packages;
  final String? packagesError;

  const TaobaoCainiaoResult({
    this.cainiaoCode,
    this.cainiaoTtlSec,
    this.cainiaoError,
    this.taobaoCode,
    this.taobaoTtlSec,
    this.taobaoError,
    this.packages = const [],
    this.packagesError,
  });
}

class PddQueryResult {
  final String? identityCode;
  final int? ttlSec;
  final String mobile;
  final String? identityError;
  final List<ParcelItem> packages;
  final String? packagesError;

  const PddQueryResult({
    this.identityCode,
    this.ttlSec,
    this.mobile = '',
    this.identityError,
    this.packages = const [],
    this.packagesError,
  });
}

class JdIdentityResult {
  final bool ok;
  final String? identityCode;
  final int? ttlSec;
  final String? message;

  const JdIdentityResult({
    required this.ok,
    this.identityCode,
    this.ttlSec,
    this.message,
  });
}

class ParsedSmsPickup {
  final String code;
  final String station;
  final String platform;

  const ParsedSmsPickup({
    required this.code,
    required this.station,
    required this.platform,
  });
}

/// 淘宝/菜鸟/拼多多/京东 快递与直出身份码协议服务（与 lab-web/parcel.mjs 1:1 一致）
class ParcelService {
  final HttpSessionClient client;

  ParcelService({HttpSessionClient? client})
      : client = client ?? HttpSessionClient();

  String _extractIdentityCode(dynamic value, [int depth = 0]) {
    if (value == null || depth > 6) return '';
    if (value is String) {
      final s = value.trim();
      if (s.startsWith('{') || s.startsWith('[')) {
        try {
          return _extractIdentityCode(jsonDecode(s), depth + 1);
        } catch (_) {
          return '';
        }
      }
      return '';
    }
    if (value is List) {
      for (final item in value) {
        final hit = _extractIdentityCode(item, depth + 1);
        if (hit.isNotEmpty) return hit;
      }
      return '';
    }
    if (value is Map) {
      const directKeys = [
        'identityCode',
        'identity_code',
        'identification_code',
        'identityCodeValue',
        'realNameIdentityCode',
        'realnameIdentityCode',
        'barCode',
        'barcode',
        'qrCode',
        'qrcode',
      ];
      for (final k in directKeys) {
        final v = value[k];
        if (v is String) {
          final s = v.trim();
          final lower = s.toLowerCase();
          if (s.length >= 4 &&
              s.length <= 512 &&
              !s.startsWith('{') &&
              !s.startsWith('[') &&
              lower != 'null' &&
              lower != 'undefined' &&
              lower != 'true' &&
              lower != 'false') {
            return s;
          }
        }
      }
      const nestKeys = [
        'model',
        'data',
        'result',
        'identity',
        'identityCodeInfo',
        'body',
        'value',
      ];
      for (final nest in nestKeys) {
        if (value[nest] != null) {
          final hit = _extractIdentityCode(value[nest], depth + 1);
          if (hit.isNotEmpty) return hit;
        }
      }
    }
    return '';
  }

  Future<Map<String, dynamic>> _callCainiaoMtop(
    AppCookieJar jar,
    String api,
    Map<String, dynamic> dataObj,
  ) async {
    final gateway = 'https://h5api.m.taobao.com/h5/${api.toLowerCase()}/1.0/';
    final dataJson = jsonEncode(dataObj);
    var lastRet = '';

    for (var attempt = 0; attempt < 3; attempt++) {
      final rawTk = jar.getCookieValue('_m_h5_tk', 'taobao.com');
      final token = rawTk.isNotEmpty ? rawTk.split('_').first : '';
      final t = DateTime.now().millisecondsSinceEpoch.toString();
      final sign = md5Hex('$token&$t&12574478&$dataJson');

      final uri = Uri.parse(gateway).replace(
        queryParameters: {
          'jsv': '2.7.4',
          'appKey': '12574478',
          't': t,
          'sign': sign,
          'api': api,
          'v': '1.0',
          'type': 'originaljson',
          'dataType': 'json',
          'data': dataJson,
        },
      );

      final resp = await client.request(
        jar,
        uri.toString(),
        headers: {
          'User-Agent': HttpSessionClient.mobileUa,
          'Referer': 'https://h5.m.taobao.com/',
          'Accept': 'application/json',
        },
      );

      Map<String, dynamic> json;
      try {
        json = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
      } catch (_) {
        final preview =
            resp.text.length > 120 ? resp.text.substring(0, 120) : resp.text;
        throw Exception('MTOP 返回非 JSON: $preview');
      }

      final retList = json['ret'];
      final ret = retList is List && retList.isNotEmpty
          ? retList.first.toString()
          : '';
      if (ret.startsWith('SUCCESS')) {
        return json;
      }
      lastRet = ret.isNotEmpty
          ? ret
          : (resp.text.length > 100 ? resp.text.substring(0, 100) : resp.text);
      final upper = lastRet.toUpperCase();
      final canRetry = const [
        'TOKEN_EMPTY',
        'TOKEN_EXPIRED',
        'TOKEN_EXOIRED',
        'ILLEGAL_ACCESS',
      ].any((k) => upper.contains(k));
      if (!canRetry) break;
    }

    throw Exception('淘宝/菜鸟 MTOP 失败: $lastRet');
  }

  /// 1. 淘宝 & 菜鸟：直出菜鸟身份码 + 淘宝身份码 + 待取包裹
  Future<TaobaoCainiaoResult> queryTaobaoCainiao(String cookieString) async {
    final jar = AppCookieJar();
    jar.importHeaderString(cookieString, 'taobao.com');

    String? cainiaoCode;
    int? cainiaoTtlSec;
    String? cainiaoError;
    String? taobaoCode;
    int? taobaoTtlSec;
    String? taobaoError;
    var packages = <ParcelItem>[];
    String? packagesError;

    // A. 菜鸟身份码
    try {
      final resp = await _callCainiaoMtop(
        jar,
        'mtop.cainiao.nbpickup.identitycode.get',
        {'appName': 'GUOGUO', 'verifyVersion': 'V2'},
      );
      final code = _extractIdentityCode(resp['data']);
      if (code.isNotEmpty) {
        cainiaoCode = code;
        cainiaoTtlSec = 600;
      } else {
        cainiaoError = '菜鸟接口未返回有效码值（可能需实名认证或重新登录）';
      }
    } catch (e) {
      cainiaoError = e.toString().replaceFirst('Exception: ', '');
    }

    // B. 淘宝身份码
    try {
      final resp = await _callCainiaoMtop(
        jar,
        'mtop.cainiao.pickup.identity.getIdentityMessage',
        {},
      );
      final code = _extractIdentityCode(resp['data']);
      if (code.isNotEmpty) {
        taobaoCode = code;
        taobaoTtlSec = 300;
      } else {
        taobaoError = '淘宝身份码接口未返回有效码值';
      }
    } catch (e) {
      taobaoError = e.toString().replaceFirst('Exception: ', '');
    }

    // C. 待取包裹列表
    try {
      final pkgResp = await _callCainiaoMtop(
        jar,
        'mtop.cainiao.lpc.packageservice.queryPdsPackageDataList',
        {
          'pageSize': 50,
          'currentPage': 1,
          'needTemporality': false,
          'needDynInfo': "{'needFindTemporality':true,'needAppointment':true}",
        },
      );
      final outer = pkgResp['data'] is Map
          ? Map<String, dynamic>.from(pkgResp['data'] as Map)
          : <String, dynamic>{};
      final body = outer['data'] is Map
          ? Map<String, dynamic>.from(outer['data'] as Map)
          : outer;
      final list = body['packages'] is List ? body['packages'] as List : const [];
      packages = list.whereType<Map>().map((raw) {
        final pkg = Map<String, dynamic>.from(raw);
        final station = pkg['packageStation'] is Map
            ? Map<String, dynamic>.from(pkg['packageStation'] as Map)
            : <String, dynamic>{};
        final feature = pkg['feature'] is Map
            ? Map<String, dynamic>.from(pkg['feature'] as Map)
            : <String, dynamic>{};
        final items = pkg['packageItem'] is List ? pkg['packageItem'] as List : const [];
        final firstItem = items.isNotEmpty && items.first is Map
            ? Map<String, dynamic>.from(items.first as Map)
            : <String, dynamic>{};
        final cpInfo = pkg['cpInfo'] is Map
            ? Map<String, dynamic>.from(pkg['cpInfo'] as Map)
            : <String, dynamic>{};
        final logComp = pkg['logisticsCompany'] is Map
            ? Map<String, dynamic>.from(pkg['logisticsCompany'] as Map)
            : <String, dynamic>{};

        final code = station['authCode'] ??
            station['auth_code'] ??
            station['showPickupCode'] ??
            station['pickUpCode'] ??
            station['pickupCode'] ??
            feature['stationOrderPickUpCode'] ??
            '';

        return ParcelItem(
          platform: '淘宝/菜鸟',
          mailNo: (pkg['mailNo'] ?? pkg['mail_no'] ?? '').toString(),
          company: (pkg['cpName'] ??
                  cpInfo['cpName'] ??
                  logComp['name'] ??
                  pkg['cpCode'] ??
                  '')
              .toString(),
          title: (feature['recommendPackageTitle'] ??
                  firstItem['itemTitle'] ??
                  '淘宝/菜鸟包裹')
              .toString(),
          station: (station['pointName'] ??
                  station['stationName'] ??
                  station['name'] ??
                  '')
              .toString(),
          pickupCode: code.toString(),
          status: (pkg['statusDesc'] ?? pkg['status'] ?? '').toString(),
        );
      }).toList();
    } catch (e) {
      packagesError = e.toString().replaceFirst('Exception: ', '');
    }

    return TaobaoCainiaoResult(
      cainiaoCode: cainiaoCode,
      cainiaoTtlSec: cainiaoTtlSec,
      cainiaoError: cainiaoError,
      taobaoCode: taobaoCode,
      taobaoTtlSec: taobaoTtlSec,
      taobaoError: taobaoError,
      packages: packages,
      packagesError: packagesError,
    );
  }

  Future<Map<String, dynamic>> _callPddApi(
    AppCookieJar jar,
    String accessToken,
    String apiPath,
    Map<String, dynamic> bodyObj,
    String referer,
  ) async {
    final headers = <String, String>{
      'User-Agent': HttpSessionClient.mobileUa,
      'Referer': referer,
      'Content-Type': 'application/json;charset=UTF-8',
      'Accept': 'application/json',
    };
    if (accessToken.isNotEmpty) {
      headers['AccessToken'] = accessToken;
    }

    final resp = await client.request(
      jar,
      'https://api.pinduoduo.com$apiPath',
      method: 'POST',
      headers: headers,
      body: jsonEncode(bodyObj),
    );

    Map<String, dynamic> json;
    try {
      json = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
    } catch (_) {
      final preview =
          resp.text.length > 120 ? resp.text.substring(0, 120) : resp.text;
      throw Exception('拼多多返回非 JSON: $preview');
    }

    final errCode = (json['error_code'] ?? '').toString();
    if (errCode.isNotEmpty && errCode != '0' && errCode != '1000000') {
      throw Exception(
        '拼多多接口错误 ($errCode): ${(json['error_msg'] ?? '登录失效或触发风控').toString()}',
      );
    }
    return json;
  }

  /// 2. 拼多多：直出官方身份码 + 驿站待取包裹
  Future<PddQueryResult> queryPddAll(String cookieOrToken) async {
    final jar = AppCookieJar();
    final trimmed = cookieOrToken.trim();
    var accessToken = '';
    if (trimmed.contains('=')) {
      jar.importHeaderString(trimmed, 'pinduoduo.net');
      jar.importHeaderString(trimmed, 'pinduoduo.com');
      accessToken = jar.getCookieValue('PDDAccessToken');
    } else {
      accessToken = trimmed;
    }

    String? identityCode;
    int? ttlSec;
    var mobile = '';
    String? identityError;
    final packages = <ParcelItem>[];
    String? packagesError;

    try {
      final idJson = await _callPddApi(
        jar,
        accessToken,
        '/api/express_trackbox/generate_identification_code',
        {'entry_source': 'APP'},
        'https://m.pinduoduo.net/mdkd/package?pr_page_from=scheme&tab=ID_CODE',
      );
      final body = idJson['result'] is Map
          ? Map<String, dynamic>.from(idJson['result'] as Map)
          : <String, dynamic>{};
      final code = (body['identification_code'] ?? '').toString().trim();
      if (code.isNotEmpty) {
        identityCode = code;
        final ms = num.tryParse((body['expire_mills'] ?? '').toString());
        ttlSec = (ms != null && ms > 0) ? (ms / 1000).round() : 300;
        final mInfo = body['mobile_info'] is Map
            ? Map<String, dynamic>.from(body['mobile_info'] as Map)
            : <String, dynamic>{};
        mobile = (mInfo['mobile_desc'] ??
                mInfo['mobile'] ??
                mInfo['mobile_info_desc'] ??
                body['mobile_info_desc'] ??
                '')
            .toString();
      } else {
        identityError = '拼多多未返回身份码（可能需重新登录或在拼多多开启身份码）';
      }
    } catch (e) {
      identityError = e.toString().replaceFirst('Exception: ', '');
    }

    try {
      final pkgJson = await _callPddApi(
        jar,
        accessToken,
        '/api/express_trackbox/station/package',
        {
          'entry_source': '9',
          'dynamic_qrcode': false,
          'install_token': '',
          'dp_source': '',
          'redirect_app': false,
        },
        'https://m.pinduoduo.net/mdkd/package?pr_page_from=scheme',
      );
      final result = pkgJson['result'] is Map
          ? Map<String, dynamic>.from(pkgJson['result'] as Map)
          : <String, dynamic>{};
      final groups =
          result['combine_list'] is List ? result['combine_list'] as List : const [];
      for (final gRaw in groups) {
        if (gRaw is! Map) continue;
        final g = Map<String, dynamic>.from(gRaw);
        final station = (g['company_name'] ?? g['station_name'] ?? '多多驿站').toString();
        final list = (g['combine_track_list'] ?? g['list']) is List
            ? (g['combine_track_list'] ?? g['list']) as List
            : const [];
        for (final itRaw in list) {
          if (itRaw is! Map) continue;
          final it = Map<String, dynamic>.from(itRaw);
          final shipping = it['shipping'] is Map
              ? Map<String, dynamic>.from(it['shipping'] as Map)
              : <String, dynamic>{};
          final pickCode = (it['pick_code'] ?? '').toString();
          packages.add(
            ParcelItem(
              platform: '拼多多',
              mailNo: (it['tracking_number'] ?? it['mail_no'] ?? '').toString(),
              company: (it['shipping_name'] ??
                      it['shipping_company_name'] ??
                      shipping['name'] ??
                      '')
                  .toString(),
              title: (it['goods_name'] ?? '拼多多包裹').toString(),
              station: station,
              pickupCode: pickCode,
              status: (it['status_desc'] ?? (pickCode.isNotEmpty ? '待取件' : '运输中'))
                  .toString(),
            ),
          );
        }
      }
    } catch (e) {
      packagesError = e.toString().replaceFirst('Exception: ', '');
    }

    return PddQueryResult(
      identityCode: identityCode,
      ttlSec: ttlSec,
      mobile: mobile,
      identityError: identityError,
      packages: packages,
      packagesError: packagesError,
    );
  }

  /// 3. 京东：直连 lop-proxy.jd.com/generateIdentityCode（同时支持应用内 WebView 免跳转原生页）
  Future<JdIdentityResult> queryJdIdentity(String cookieString) async {
    final jar = AppCookieJar();
    jar.importHeaderString(cookieString, 'jd.com');

    final resp = await client.request(
      jar,
      'https://lop-proxy.jd.com/generateIdentityCode',
      method: 'POST',
      headers: {
        'User-Agent': HttpSessionClient.mobileUa,
        'Origin': 'https://convenient-h5.jd.com',
        'Referer': VerifiedPlatformUrls.jdIdentityH5,
        'Content-Type': 'application/json;charset=UTF-8',
        'Accept': 'application/json',
      },
      body: jsonEncode([
        {'channel': 'xueshengjirukou'}
      ]),
    );

    Map<String, dynamic> json;
    try {
      json = Map<String, dynamic>.from(jsonDecode(resp.text) as Map);
    } catch (_) {
      return JdIdentityResult(
        ok: false,
        message: '京东直连返回 HTTP ${resp.statusCode}，可点击下方「应用内直显官方身份码」免跳转打开',
      );
    }

    final code = _extractIdentityCode(json);
    if (code.isNotEmpty) {
      return JdIdentityResult(ok: true, identityCode: code, ttlSec: 1200);
    }
    return JdIdentityResult(
      ok: false,
      message: (json['errorMessage'] ??
              json['msg'] ??
              '请点击下方「应用内直显官方身份码」免跳转展示京东条形码')
          .toString(),
    );
  }

  /// 通用取件短信解析器
  static ParsedSmsPickup? parsePickupSms(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return null;

    final explicit = RegExp(
      r'(?:取件码|取货码|提货码|验证码|凭码|凭)[：:\s为是]*([A-Za-z0-9]{1,4}(?:-[A-Za-z0-9]{1,5}){1,3}|[A-Za-z0-9]{4,10})',
    ).firstMatch(text);
    final shelf = RegExp(r'\b([A-Za-z0-9]{1,3}-[0-9]{1,4}-[0-9]{1,5})\b')
        .firstMatch(text);
    final code = explicit?.group(1) ?? shelf?.group(1);
    if (code == null || code.isEmpty) return null;

    var platform = '快递';
    if (text.contains('菜鸟')) {
      platform = '菜鸟驿站';
    } else if (text.contains('拼多多') || text.contains('多多买菜')) {
      platform = '拼多多';
    } else if (text.contains('京东')) {
      platform = '京东';
    } else if (text.contains('淘宝') || text.contains('天猫')) {
      platform = '淘宝';
    } else if (text.contains('顺丰') || text.contains('丰巢')) {
      platform = '顺丰/丰巢';
    }

    final stationMatch = RegExp(
      r'(?:到达|已到|至|到|位于)([^\s，。,.!！]{2,18}(?:驿站|快递柜|菜鸟|自提点|超市|丰巢))',
    ).firstMatch(text);
    final bracketMatch = RegExp(r'【([^】]{2,14})】').firstMatch(text);
    final station =
        stationMatch?.group(1) ?? bracketMatch?.group(1) ?? platform;

    return ParsedSmsPickup(code: code, station: station, platform: platform);
  }
}
