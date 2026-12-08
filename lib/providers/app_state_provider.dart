import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局应用基础设置（教务网址、开学日期、主题模式），全本地持久化且永不抛异常
class AppStateProvider extends ChangeNotifier {
  static const String defaultJwxtBaseUrl = 'https://jwglxt.xcu.edu.cn/jwglxt/';

  static const _kJwxtUrlKey = 'xcu_jwxt_base_url';
  static const _kSemesterStartKey = 'xcu_semester_start_date';
  static const _kThemeModeKey = 'xcu_theme_mode';
  static const _kTotalWeeksKey = 'xcu_total_weeks';

  String _jwxtBaseUrl = defaultJwxtBaseUrl;
  DateTime _semesterStartDate = _defaultSemesterMonday();
  ThemeMode _themeMode = ThemeMode.system;
  int _totalWeeks = 20;

  String get jwxtBaseUrl => _jwxtBaseUrl;
  DateTime get semesterStartDate => _semesterStartDate;
  ThemeMode get themeMode => _themeMode;
  int get totalWeeks => _totalWeeks;

  static DateTime _defaultSemesterMonday() {
    final now = DateTime.now();
    // 默认按当前所在学期推算一个合理的周一开学日（2月~7月按春季3月第一个周一，8月~1月按秋季9月第一个周一）
    DateTime base;
    if (now.month >= 2 && now.month <= 7) {
      base = DateTime(now.year, 3, 1);
    } else if (now.month >= 8) {
      base = DateTime(now.year, 9, 1);
    } else {
      base = DateTime(now.year - 1, 9, 1);
    }
    // 调整到该周周一
    return base.subtract(Duration(days: base.weekday - 1));
  }

  /// 标准化正方教务系统根地址（始终以 `/` 结尾，自动裁剪 `/xtgl/...` 等子路径）
  static String normalizeJwxtUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultJwxtBaseUrl;
    String withScheme = trimmed;
    if (!withScheme.startsWith('http://') &&
        !withScheme.startsWith('https://')) {
      withScheme = 'https://$withScheme';
    }
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) return defaultJwxtBaseUrl;

    String path = uri.path;
    for (final marker in const ['/xtgl/', '/kbcx/', '/cjcx/', '/kwgl/']) {
      final idx = path.indexOf(marker);
      if (idx >= 0) {
        path = path.substring(0, idx + 1);
        break;
      }
    }
    if (!path.endsWith('/')) path = '$path/';

    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString();
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(_kJwxtUrlKey);
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _jwxtBaseUrl = normalizeJwxtUrl(savedUrl);
      }

      final savedStart = prefs.getString(_kSemesterStartKey);
      if (savedStart != null) {
        final parsed = DateTime.tryParse(savedStart);
        if (parsed != null) {
          _semesterStartDate = DateTime(parsed.year, parsed.month, parsed.day);
        }
      }

      final savedTheme = prefs.getInt(_kThemeModeKey);
      if (savedTheme != null &&
          savedTheme >= 0 &&
          savedTheme < ThemeMode.values.length) {
        _themeMode = ThemeMode.values[savedTheme];
      }

      final savedWeeks = prefs.getInt(_kTotalWeeksKey);
      if (savedWeeks != null && savedWeeks >= 10 && savedWeeks <= 30) {
        _totalWeeks = savedWeeks;
      }
    } catch (_) {
      // 读取失败保持安全默认值
    }
    notifyListeners();
  }

  Future<void> setJwxtBaseUrl(String rawUrl) async {
    _jwxtBaseUrl = normalizeJwxtUrl(rawUrl);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kJwxtUrlKey, _jwxtBaseUrl);
    } catch (_) {}
  }

  Future<void> setSemesterStartDate(DateTime date) async {
    // 对齐到所选日期所在周的周一，保证每周一为第一列
    final monday = DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: date.weekday - 1));
    _semesterStartDate = monday;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSemesterStartKey, monday.toIso8601String());
    } catch (_) {}
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kThemeModeKey, mode.index);
    } catch (_) {}
  }

  Future<void> setTotalWeeks(int weeks) async {
    _totalWeeks = weeks.clamp(10, 30);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kTotalWeeksKey, _totalWeeks);
    } catch (_) {}
  }

  /// 计算今天是当前学期的第几周（保证落在 1..totalWeeks）
  int get currentWeek {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diffDays = today.difference(_semesterStartDate).inDays;
    final week = (diffDays >= 0 ? (diffDays ~/ 7) + 1 : 1);
    return week.clamp(1, _totalWeeks);
  }
}
