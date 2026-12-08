import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qingzhou_campus/models/parcel_models.dart';

/// 快递与身份码状态管理（全本地运行）
class ParcelProvider extends ChangeNotifier {
  static const _kRecordsKey = 'xcu_parcel_records_v1';
  static const _kModesKey = 'xcu_parcel_modes_v1';

  final Map<String, bool> _loginStatus = {};
  final Map<String, ParcelOpenMode> _openModes = {
    'taobao': ParcelOpenMode.inAppWeb,
    'jd': ParcelOpenMode.inAppWeb,
    'pinduoduo': ParcelOpenMode.nativeApp,
    'cainiao': ParcelOpenMode.nativeApp,
  };
  List<LocalPickupRecord> _records = [];

  List<LocalPickupRecord> get records => List.unmodifiable(_records);
  List<LocalPickupRecord> get pendingRecords =>
      _records.where((r) => !r.pickedUp).toList();

  bool isPlatformLoggedIn(String id) => _loginStatus[id] ?? false;

  ParcelOpenMode openModeOf(String id) =>
      _openModes[id] ?? ParcelOpenMode.inAppWeb;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawRec = prefs.getString(_kRecordsKey);
      if (rawRec != null && rawRec.isNotEmpty) {
        final dec = jsonDecode(rawRec);
        if (dec is List) {
          _records = dec
              .whereType<Map>()
              .map((e) =>
                  LocalPickupRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
      final rawModes = prefs.getString(_kModesKey);
      if (rawModes != null && rawModes.isNotEmpty) {
        final dec = jsonDecode(rawModes);
        if (dec is Map) {
          dec.forEach((k, v) {
            _openModes['$k'] = v == 'nativeApp'
                ? ParcelOpenMode.nativeApp
                : ParcelOpenMode.inAppWeb;
          });
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('ParcelProvider init error: $e');
    }
    notifyListeners();
    await refreshAllLoginStates();
  }

  Future<void> refreshAllLoginStates() async {
    try {
      final cm = CookieManager.instance();
      for (final cfg in ExpressPlatformConfig.all) {
        final cookies = await cm.getCookies(url: WebUri(cfg.cookieCheckUrl));
        _loginStatus[cfg.id] = cookies.any((c) =>
            cfg.authCookieKeywords.contains(c.name) &&
            (c.value?.toString().isNotEmpty ?? false));
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> clearPlatformCookies(ExpressPlatformConfig cfg) async {
    try {
      final cm = CookieManager.instance();
      await cm.deleteCookies(url: WebUri(cfg.cookieCheckUrl));
      await cm.deleteCookies(url: WebUri(cfg.loginUrl));
      await cm.deleteCookies(url: WebUri(cfg.identityWebUrl));
    } catch (_) {}
    _loginStatus[cfg.id] = false;
    notifyListeners();
  }

  Future<void> toggleOpenMode(String id) async {
    _openModes[id] = openModeOf(id) == ParcelOpenMode.inAppWeb
        ? ParcelOpenMode.nativeApp
        : ParcelOpenMode.inAppWeb;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _openModes.map(
        (k, v) =>
            MapEntry(k, v == ParcelOpenMode.nativeApp ? 'nativeApp' : 'inAppWeb'),
      );
      await prefs.setString(_kModesKey, jsonEncode(map));
    } catch (_) {}
  }

  Future<bool> launchDeepLinks(List<String> deepLinks) async {
    for (final raw in deepLinks) {
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;
      try {
        if (await launchUrl(uri,
            mode: LaunchMode.externalNonBrowserApplication)) {
          return true;
        }
      } catch (_) {
        try {
          if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            return true;
          }
        } catch (_) {}
      }
    }
    return false;
  }

  Future<void> addRecord(LocalPickupRecord record) async {
    _records.insert(0, record);
    notifyListeners();
    await _saveRecords();
  }

  Future<void> togglePickedUp(String id) async {
    final idx = _records.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    _records[idx] = _records[idx].copyWith(pickedUp: !_records[idx].pickedUp);
    notifyListeners();
    await _saveRecords();
  }

  Future<void> deleteRecord(String id) async {
    _records.removeWhere((r) => r.id == id);
    notifyListeners();
    await _saveRecords();
  }

  Future<void> _saveRecords() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kRecordsKey,
        jsonEncode(_records.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// 从快递短信自动提取取件码、驿站与平台
  static ({String code, String station, String platform})? parsePickupSms(
    String rawText,
  ) {
    final text = rawText.trim();
    if (text.isEmpty) return null;

    final explicit = RegExp(
      r'(?:取件码|取货码|提货码|验证码|凭码|凭)[：:\s为是]*([A-Za-z0-9]{1,4}(?:-[A-Za-z0-9]{1,5}){1,3}|[A-Za-z0-9]{4,10})',
    ).firstMatch(text);
    final shelf =
        RegExp(r'\b([A-Za-z0-9]{1,3}-[0-9]{1,4}-[0-9]{1,5})\b').firstMatch(text);
    final code = explicit?.group(1) ?? shelf?.group(1);
    if (code == null || code.isEmpty) return null;

    String platform = '快递';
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
            r'(?:至|到|位于)([^\s，。,.!！]{2,18}(?:驿站|快递柜|菜鸟|自提点|超市|丰巢))')
        .firstMatch(text) ??
        RegExp(r'【([^】]{2,14})】').firstMatch(text);
    return (
      code: code,
      station: stationMatch?.group(1)?.trim() ?? platform,
      platform: platform,
    );
  }
}
