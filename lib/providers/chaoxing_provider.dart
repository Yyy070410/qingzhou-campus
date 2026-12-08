import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qingzhou_campus/models/chaoxing_models.dart';
import 'package:qingzhou_campus/services/chaoxing_service.dart';

/// 学习通状态管理（本地安全保存 Cookie + 离线缓存作业与通知）
class ChaoxingProvider extends ChangeNotifier {
  static const _secureStorage = FlutterSecureStorage();
  static const _kCookiesKey = 'xcu_chaoxing_cookies';
  static const _kPhoneKey = 'xcu_chaoxing_phone';
  static const _kPasswordKey = 'xcu_chaoxing_password';

  static const _kProfileKey = 'xcu_chaoxing_profile_cache';
  static const _kHwKey = 'xcu_chaoxing_hw_cache';
  static const _kNoticeKey = 'xcu_chaoxing_notice_cache';
  static const _kExamKey = 'xcu_chaoxing_exam_cache';
  static const _kSyncTimeKey = 'xcu_chaoxing_last_sync';

  final ChaoxingService _service = ChaoxingService();

  bool _isLoggedIn = false;
  bool _isSyncing = false;
  String _syncProgressText = '';
  String? _errorMessage;

  ChaoxingProfile? _profile;
  List<ChaoxingHomeworkItem> _homeworks = [];
  List<ChaoxingNotice> _notices = [];
  List<ChaoxingExamItem> _exams = [];
  DateTime? _lastSyncTime;

  bool get isLoggedIn => _isLoggedIn;
  bool get isSyncing => _isSyncing;
  String get syncProgressText => _syncProgressText;
  String? get errorMessage => _errorMessage;
  ChaoxingProfile? get profile => _profile;
  List<ChaoxingHomeworkItem> get homeworks => _homeworks;
  List<ChaoxingNotice> get notices => _notices;
  List<ChaoxingExamItem> get exams => _exams;
  DateTime? get lastSyncTime => _lastSyncTime;
  String get cookieHeader => _service.cookieHeader;

  int get pendingHomeworkCount => _homeworks.where((e) => e.isPending).length;
  int get unreadNoticeCount => _notices.where((e) => !e.isRead).length;

  Future<void> init() async {
    try {
      final rawCookies = await _secureStorage.read(key: _kCookiesKey);
      if (rawCookies != null && rawCookies.isNotEmpty) {
        final decoded = jsonDecode(rawCookies);
        if (decoded is Map) {
          final map = decoded.map((k, v) => MapEntry('$k', '$v'));
          if (map.isNotEmpty) {
            _service.setCookies(map);
            _isLoggedIn = true;
          }
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final pRaw = prefs.getString(_kProfileKey);
      if (pRaw != null && pRaw.isNotEmpty) {
        final dec = jsonDecode(pRaw);
        if (dec is Map) {
          _profile = ChaoxingProfile.fromJson(Map<String, dynamic>.from(dec));
        }
      }
      final hwRaw = prefs.getString(_kHwKey);
      if (hwRaw != null && hwRaw.isNotEmpty) {
        final dec = jsonDecode(hwRaw);
        if (dec is List) {
          _homeworks = dec
              .whereType<Map>()
              .map((e) =>
                  ChaoxingHomeworkItem.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
      final nRaw = prefs.getString(_kNoticeKey);
      if (nRaw != null && nRaw.isNotEmpty) {
        final dec = jsonDecode(nRaw);
        if (dec is List) {
          _notices = dec
              .whereType<Map>()
              .map((e) => ChaoxingNotice.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
      final exRaw = prefs.getString(_kExamKey);
      if (exRaw != null && exRaw.isNotEmpty) {
        final dec = jsonDecode(exRaw);
        if (dec is List) {
          _exams = dec
              .whereType<Map>()
              .map((e) =>
                  ChaoxingExamItem.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
      final ts = prefs.getString(_kSyncTimeKey);
      if (ts != null) _lastSyncTime = DateTime.tryParse(ts);
    } catch (e) {
      if (kDebugMode) debugPrint('ChaoxingProvider init error: $e');
    }
    notifyListeners();
  }

  Future<({String phone, String password})> readSavedCredentials() async {
    try {
      final phone = await _secureStorage.read(key: _kPhoneKey) ?? '';
      final password = await _secureStorage.read(key: _kPasswordKey) ?? '';
      return (phone: phone, password: password);
    } catch (_) {
      return (phone: '', password: '');
    }
  }

  Future<({bool ok, String message})> loginWithPassword({
    required String phone,
    required String password,
    bool rememberPassword = true,
  }) async {
    final res =
        await _service.loginWithPassword(phone: phone, password: password);
    if (!res.ok) return res;

    try {
      await _secureStorage.write(
        key: _kCookiesKey,
        value: jsonEncode(_service.cookies),
      );
      await _secureStorage.write(key: _kPhoneKey, value: phone.trim());
      if (rememberPassword) {
        await _secureStorage.write(key: _kPasswordKey, value: password);
      } else {
        await _secureStorage.delete(key: _kPasswordKey);
      }
    } catch (_) {}

    _isLoggedIn = true;
    _errorMessage = null;
    try {
      _profile = await _service.fetchProfile();
      await _saveCache();
    } catch (_) {}
    notifyListeners();
    return res;
  }

  Future<({bool ok, String message})> loginWithCookies(
    Map<String, String> cookies,
  ) async {
    if (cookies.isEmpty) {
      return (ok: false, message: '未读取到学习通 Cookie，请确认已完成登录');
    }
    _service.setCookies(cookies);
    try {
      final profile = await _service.fetchProfile();
      _profile = profile;
      _isLoggedIn = true;
      _errorMessage = null;
      await _secureStorage.write(
        key: _kCookiesKey,
        value: jsonEncode(_service.cookies),
      );
      await _saveCache();
      notifyListeners();
      return (ok: true, message: '欢迎，${profile.name}');
    } catch (e) {
      _service.clearCookies();
      return (ok: false, message: e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> syncAll() async {
    if (!_isLoggedIn || _isSyncing) return;
    _isSyncing = true;
    _errorMessage = null;
    _syncProgressText = '正在校验学习通会话...';
    notifyListeners();

    try {
      _profile = await _service.fetchProfile();

      _syncProgressText = '正在同步通知中心...';
      notifyListeners();
      try {
        _notices = await _service.fetchNotices(limit: 60);
      } catch (_) {}

      _syncProgressText = '正在汇总各科作业与截止时间...';
      notifyListeners();
      _homeworks = await _service.fetchAllHomework(
        onProgress: (cur, total, name) {
          _syncProgressText = '正在扫描作业 ($cur/$total): $name';
          notifyListeners();
        },
      );

      _syncProgressText = '正在同步考试安排...';
      notifyListeners();
      try {
        _exams = await _service.fetchExams();
      } catch (_) {}

      _lastSyncTime = DateTime.now();
      try {
        await _secureStorage.write(
          key: _kCookiesKey,
          value: jsonEncode(_service.cookies),
        );
      } catch (_) {}
      await _saveCache();
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isSyncing = false;
      _syncProgressText = '';
      notifyListeners();
    }
  }

  Future<void> logout() async {
    _service.clearCookies();
    _isLoggedIn = false;
    _profile = null;
    _homeworks = [];
    _notices = [];
    _exams = [];
    _lastSyncTime = null;
    _errorMessage = null;
    try {
      await _secureStorage.delete(key: _kCookiesKey);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kProfileKey);
      await prefs.remove(_kHwKey);
      await prefs.remove(_kNoticeKey);
      await prefs.remove(_kExamKey);
      await prefs.remove(_kSyncTimeKey);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_profile != null) {
        await prefs.setString(_kProfileKey, jsonEncode(_profile!.toJson()));
      }
      await prefs.setString(
        _kHwKey,
        jsonEncode(_homeworks.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _kNoticeKey,
        jsonEncode(_notices.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _kExamKey,
        jsonEncode(_exams.map((e) => e.toJson()).toList()),
      );
      if (_lastSyncTime != null) {
        await prefs.setString(_kSyncTimeKey, _lastSyncTime!.toIso8601String());
      }
    } catch (_) {}
  }
}
