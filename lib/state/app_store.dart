import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/campus_models.dart';
import '../services/chaoxing_service.dart';
import '../services/parcel_service.dart';
import '../services/xcu_news_service.dart';
import '../services/zhengfang_service.dart';

/// 全局应用状态（非敏感缓存存 SharedPreferences，Cookie/凭证存 FlutterSecureStorage）
class AppStore extends ChangeNotifier {
  static const _kJwxtUrl = 'qz_jwxt_url';
  static const _kTermStart = 'qz_term_start';
  static const _kCourses = 'qz_courses';
  static const _kSemesterLabel = 'qz_semester_label';
  static const _kSchedules = 'qz_schedules_v2';
  static const _kActiveScheduleId = 'qz_active_schedule_id';
  static const _kGrades = 'qz_grades';
  static const _kGradeSummary = 'qz_grade_summary';
  static const _kExams = 'qz_exams';
  static const _kProfile = 'qz_profile';
  static const _kNews = 'qz_news';
  static const _kSelectedCollege = 'qz_selected_college';
  static const _kCollegeArticles = 'qz_college_articles';
  static const _kSchoolArticles = 'qz_school_articles';
  static const _kCxProfile = 'qz_cx_profile';
  static const _kCxHomeworks = 'qz_cx_homeworks';
  static const _kCxNotices = 'qz_cx_notices';
  static const _kManualPickups = 'qz_manual_pickups';

  // 安全存储键（仅存本机）
  static const _sZfCookies = 'sec_zf_cookies';
  static const _sCxCookies = 'sec_cx_cookies';
  static const _sTbCookie = 'sec_tb_cookie';
  static const _sPddCookie = 'sec_pdd_cookie';
  static const _sJdCookie = 'sec_jd_cookie';

  final ZhengfangService zhengfang = ZhengfangService();
  final ChaoxingService chaoxing = ChaoxingService();
  final ParcelService parcel = ParcelService();
  final XcuNewsService xcuNews = XcuNewsService();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  SharedPreferences? _prefs;

  // 正方与自定义多课表状态
  String jwxtUrl = defaultXcuJwxtUrl;
  DateTime semesterStartDate = _defaultSemesterStart();
  List<ScheduleTable> schedules = [
    const ScheduleTable(id: 'default', name: '我的课表'),
  ];
  String activeScheduleId = 'default';
  List<SelectOption> xnmOptions = [];
  List<SelectOption> xqmOptions = [];
  String selectedXnm = '';
  String selectedXqm = '';
  GradeSummary gradeSummary = const GradeSummary();
  List<GradeItem> grades = [];
  List<ExamItem> exams = [];
  StudentProfile studentProfile = const StudentProfile();
  List<AcademicNewsItem> academicNews = [];
  String selectedCollegeId = XcuNewsService.colleges.first.id;
  List<PortalArticle> collegeArticles = [];
  List<PortalArticle> schoolArticles = [];

  // 学习通状态
  ChaoxingProfile? cxProfile;
  List<ChaoxingHomework> homeworks = [];
  List<ChaoxingNotice> notices = [];

  // 快递与直出身份码状态
  String tbCookie = '';
  String pddCookie = '';
  String jdCookie = '';
  TaobaoCainiaoResult? tbResult;
  PddQueryResult? pddResult;
  JdIdentityResult? jdResult;
  List<ManualPickupCode> manualPickups = [];

  static DateTime _defaultSemesterStart() {
    final now = DateTime.now();
    // 默认按常见开学周一估算（用户可在设置页调整）
    return now.month >= 8
        ? DateTime(now.year, 9, 1)
        : DateTime(now.year, 2, 24);
  }

  ScheduleTable get activeSchedule {
    if (schedules.isEmpty) {
      schedules = [const ScheduleTable(id: 'default', name: '我的课表')];
    }
    return schedules.firstWhere(
      (s) => s.id == activeScheduleId,
      orElse: () => schedules.first,
    );
  }

  List<CourseItem> get courses => activeSchedule.courses;

  String get semesterLabel => activeSchedule.semesterLabel;

  int get currentWeek {
    final maxW = activeSchedule.totalWeeks;
    final diff = DateTime.now().difference(semesterStartDate).inDays;
    return ((diff ~/ 7) + 1).clamp(1, maxW);
  }

  /// 安全初始化：任何异常均兜底，保证绝不阻塞进入 runApp
  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      jwxtUrl = _prefs?.getString(_kJwxtUrl) ?? defaultXcuJwxtUrl;
      zhengfang.baseUrl = normalizeJwxtUrl(jwxtUrl);

      final startStr = _prefs?.getString(_kTermStart);
      if (startStr != null) {
        final parsed = DateTime.tryParse(startStr);
        if (parsed != null) semesterStartDate = parsed;
      }

      final loadedSchedules =
          _decodeList(_prefs?.getString(_kSchedules), ScheduleTable.fromJson);
      if (loadedSchedules.isNotEmpty) {
        schedules = loadedSchedules;
        activeScheduleId =
            _prefs?.getString(_kActiveScheduleId) ?? schedules.first.id;
        if (!schedules.any((s) => s.id == activeScheduleId)) {
          activeScheduleId = schedules.first.id;
        }
      } else {
        // 兼容迁移旧版单课表缓存
        final legacyLabel = _prefs?.getString(_kSemesterLabel) ?? '';
        final legacyCourses =
            _decodeList(_prefs?.getString(_kCourses), CourseItem.fromJson);
        schedules = [
          ScheduleTable(
            id: 'default',
            name: '我的课表',
            semesterLabel: legacyLabel,
            courses: legacyCourses,
          ),
        ];
        activeScheduleId = 'default';
      }
      grades = _decodeList(_prefs?.getString(_kGrades), GradeItem.fromJson);
      final sumStr = _prefs?.getString(_kGradeSummary);
      if (sumStr != null && sumStr.isNotEmpty) {
        final m = jsonDecode(sumStr);
        if (m is Map) {
          gradeSummary = GradeSummary.fromJson(Map<String, dynamic>.from(m));
        }
      }
      exams = _decodeList(_prefs?.getString(_kExams), ExamItem.fromJson);
      final profStr = _prefs?.getString(_kProfile);
      if (profStr != null && profStr.isNotEmpty) {
        final m = jsonDecode(profStr);
        if (m is Map) {
          studentProfile = StudentProfile.fromJson(Map<String, dynamic>.from(m));
        }
      }
      academicNews =
          _decodeList(_prefs?.getString(_kNews), AcademicNewsItem.fromJson);
      selectedCollegeId =
          _prefs?.getString(_kSelectedCollege) ?? XcuNewsService.colleges.first.id;
      collegeArticles = _decodeList(
        _prefs?.getString(_kCollegeArticles),
        PortalArticle.fromJson,
      );
      schoolArticles = _decodeList(
        _prefs?.getString(_kSchoolArticles),
        PortalArticle.fromJson,
      );

      final cxProfStr = _prefs?.getString(_kCxProfile);
      if (cxProfStr != null && cxProfStr.isNotEmpty) {
        final m = jsonDecode(cxProfStr);
        if (m is Map) {
          cxProfile = ChaoxingProfile.fromJson(Map<String, dynamic>.from(m));
        }
      }
      homeworks = _decodeList(
        _prefs?.getString(_kCxHomeworks),
        ChaoxingHomework.fromJson,
      );
      notices = _decodeList(
        _prefs?.getString(_kCxNotices),
        ChaoxingNotice.fromJson,
      );
      manualPickups = _decodeList(
        _prefs?.getString(_kManualPickups),
        ManualPickupCode.fromJson,
      );
    } catch (_) {}

    try {
      final zfRaw = await _secure.read(key: _sZfCookies);
      if (zfRaw != null && zfRaw.isNotEmpty) {
        zhengfang.jar.deserialize(zfRaw);
        zhengfang.loggedIn = !zhengfang.jar.isEmpty;
      }
      final cxRaw = await _secure.read(key: _sCxCookies);
      if (cxRaw != null && cxRaw.isNotEmpty) {
        chaoxing.jar.deserialize(cxRaw);
        chaoxing.loggedIn = !chaoxing.jar.isEmpty;
      }
      tbCookie = (await _secure.read(key: _sTbCookie)) ?? '';
      pddCookie = (await _secure.read(key: _sPddCookie)) ?? '';
      jdCookie = (await _secure.read(key: _sJdCookie)) ?? '';
    } catch (_) {}

    notifyListeners();
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> setJwxtUrl(String url) async {
    jwxtUrl = normalizeJwxtUrl(url);
    zhengfang.baseUrl = jwxtUrl;
    await _prefs?.setString(_kJwxtUrl, jwxtUrl);
    notifyListeners();
  }

  Future<void> setSemesterStartDate(DateTime date) async {
    semesterStartDate = date;
    await _prefs?.setString(_kTermStart, date.toIso8601String());
    notifyListeners();
  }

  Future<void> persistZhengfangSession() async {
    try {
      await _secure.write(key: _sZfCookies, value: zhengfang.jar.serialize());
    } catch (_) {}
    notifyListeners();
  }

  void applySemesters(ZhengfangSemestersResult s) {
    xnmOptions = s.xnmOptions;
    xqmOptions = s.xqmOptions;
    if (s.selectedXnm.isNotEmpty) selectedXnm = s.selectedXnm;
    if (s.selectedXqm.isNotEmpty) selectedXqm = s.selectedXqm;
    notifyListeners();
  }

  Future<void> _persistSchedules() async {
    await _prefs?.setString(
      _kSchedules,
      jsonEncode(schedules.map((s) => s.toJson()).toList()),
    );
    await _prefs?.setString(_kActiveScheduleId, activeScheduleId);
    notifyListeners();
  }

  void _replaceActiveSchedule(ScheduleTable updated) {
    final idx = schedules.indexWhere((s) => s.id == activeSchedule.id);
    if (idx >= 0) {
      schedules = [
        ...schedules.sublist(0, idx),
        updated,
        ...schedules.sublist(idx + 1),
      ];
    } else {
      schedules = [updated, ...schedules];
      activeScheduleId = updated.id;
    }
  }

  /// 保存正方同步的课表（默认保留当前课表中用户手动添加的自定义课程，也支持另存为新课表）
  Future<void> saveSchedule(
    ZhengfangScheduleResult res, {
    bool keepCustomCourses = true,
    bool saveAsNew = false,
  }) async {
    if (saveAsNew) {
      final newId = 'sch_${DateTime.now().millisecondsSinceEpoch}';
      final title = res.semesterLabel.isNotEmpty ? res.semesterLabel : '教务导入课表';
      final created = ScheduleTable(
        id: newId,
        name: title,
        semesterLabel: res.semesterLabel,
        courses: res.courses,
      );
      schedules = [...schedules, created];
      activeScheduleId = newId;
    } else {
      final cur = activeSchedule;
      final preserved = keepCustomCourses
          ? cur.courses.where((c) => c.isCustom).toList()
          : const <CourseItem>[];
      _replaceActiveSchedule(
        cur.copyWith(
          semesterLabel:
              res.semesterLabel.isNotEmpty ? res.semesterLabel : cur.semesterLabel,
          courses: [...res.courses, ...preserved],
        ),
      );
    }
    await _persistSchedules();
  }

  // ---- 自定义课表本与单门课程增删改查 ----

  Future<ScheduleTable> createSchedule({
    required String name,
    bool copyCurrent = false,
  }) async {
    final cleanName = name.trim().isEmpty ? '新建课表' : name.trim();
    final cur = activeSchedule;
    final newId = 'sch_${DateTime.now().millisecondsSinceEpoch}';
    final copiedCourses = copyCurrent
        ? cur.courses
            .map(
              (c) => c.copyWith(
                id: 'c_${DateTime.now().microsecondsSinceEpoch}_${c.id}',
              ),
            )
            .toList()
        : <CourseItem>[];
    final table = ScheduleTable(
      id: newId,
      name: cleanName,
      semesterLabel: copyCurrent ? cur.semesterLabel : '',
      totalWeeks: cur.totalWeeks,
      maxSections: cur.maxSections,
      showWeekend: cur.showWeekend,
      showNonCurrentWeek: cur.showNonCurrentWeek,
      courses: copiedCourses,
    );
    schedules = [...schedules, table];
    activeScheduleId = newId;
    await _persistSchedules();
    return table;
  }

  Future<void> switchSchedule(String id) async {
    if (!schedules.any((s) => s.id == id)) return;
    activeScheduleId = id;
    await _prefs?.setString(_kActiveScheduleId, activeScheduleId);
    notifyListeners();
  }

  Future<void> updateActiveScheduleConfig({
    String? name,
    String? semesterLabel,
    int? totalWeeks,
    int? maxSections,
    bool? showWeekend,
    bool? showNonCurrentWeek,
  }) async {
    final cur = activeSchedule;
    _replaceActiveSchedule(
      cur.copyWith(
        name: name != null && name.trim().isNotEmpty ? name.trim() : cur.name,
        semesterLabel: semesterLabel ?? cur.semesterLabel,
        totalWeeks: totalWeeks,
        maxSections: maxSections,
        showWeekend: showWeekend,
        showNonCurrentWeek: showNonCurrentWeek,
      ),
    );
    await _persistSchedules();
  }

  Future<void> deleteSchedule(String id) async {
    if (schedules.length <= 1) {
      schedules = [const ScheduleTable(id: 'default', name: '我的课表')];
      activeScheduleId = 'default';
    } else {
      schedules = schedules.where((s) => s.id != id).toList();
      if (!schedules.any((s) => s.id == activeScheduleId)) {
        activeScheduleId = schedules.first.id;
      }
    }
    await _persistSchedules();
  }

  Future<void> upsertCourse(CourseItem course) async {
    final cur = activeSchedule;
    final list = List<CourseItem>.from(cur.courses);
    final idx = list.indexWhere((c) => c.id == course.id);
    if (idx >= 0) {
      list[idx] = course;
    } else {
      list.add(course);
    }
    _replaceActiveSchedule(cur.copyWith(courses: list));
    await _persistSchedules();
  }

  Future<void> deleteCourse(String courseId) async {
    final cur = activeSchedule;
    final list = cur.courses.where((c) => c.id != courseId).toList();
    _replaceActiveSchedule(cur.copyWith(courses: list));
    await _persistSchedules();
  }

  Future<void> clearActiveScheduleCourses() async {
    final cur = activeSchedule;
    _replaceActiveSchedule(cur.copyWith(courses: const []));
    await _persistSchedules();
  }

  String exportActiveScheduleJson() {
    return jsonEncode(activeSchedule.toJson());
  }

  Future<ScheduleTable> importScheduleFromJson(String rawJson) async {
    final decoded = jsonDecode(rawJson.trim());
    if (decoded is! Map) {
      throw const FormatException('课表数据格式无效');
    }
    final imported =
        ScheduleTable.fromJson(Map<String, dynamic>.from(decoded));
    final newId = 'sch_${DateTime.now().millisecondsSinceEpoch}';
    final table = imported.copyWith(
      id: newId,
      name: imported.name.trim().isEmpty ? '导入课表' : imported.name.trim(),
    );
    schedules = [...schedules, table];
    activeScheduleId = newId;
    await _persistSchedules();
    return table;
  }

  Future<void> saveGrades(ZhengfangGradesResult res) async {
    grades = res.grades;
    gradeSummary = res.summary;
    await _prefs?.setString(
      _kGrades,
      jsonEncode(grades.map((e) => e.toJson()).toList()),
    );
    await _prefs?.setString(_kGradeSummary, jsonEncode(gradeSummary.toJson()));
    notifyListeners();
  }

  Future<void> saveExams(List<ExamItem> list) async {
    exams = list;
    await _prefs?.setString(
      _kExams,
      jsonEncode(exams.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> saveProfileAndNews(
    StudentProfile profile,
    List<AcademicNewsItem> news,
  ) async {
    studentProfile = profile;
    academicNews = news;
    await _prefs?.setString(_kProfile, jsonEncode(profile.toJson()));
    await _prefs?.setString(
      _kNews,
      jsonEncode(news.map((e) => e.toJson()).toList()),
    );
    // 根据正方学籍学院名称自动匹配所在学院官网
    final matched = XcuNewsService.matchCollegeByName(profile.college);
    if (matched != null) {
      selectedCollegeId = matched.id;
      await _prefs?.setString(_kSelectedCollege, selectedCollegeId);
    }
    notifyListeners();
  }

  Future<void> setSelectedCollege(String collegeId) async {
    selectedCollegeId = collegeId;
    await _prefs?.setString(_kSelectedCollege, collegeId);
    notifyListeners();
  }

  Future<void> saveCollegeArticles(List<PortalArticle> list) async {
    collegeArticles = list;
    await _prefs?.setString(
      _kCollegeArticles,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> saveSchoolArticles(List<PortalArticle> list) async {
    schoolArticles = list;
    await _prefs?.setString(
      _kSchoolArticles,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> logoutZhengfang() async {
    zhengfang.jar.clear();
    zhengfang.loggedIn = false;
    try {
      await _secure.delete(key: _sZfCookies);
    } catch (_) {}
    notifyListeners();
  }

  // ---- 学习通 ----
  Future<void> persistChaoxingSession(ChaoxingProfile? p) async {
    if (p != null) {
      cxProfile = p;
      await _prefs?.setString(_kCxProfile, jsonEncode(p.toJson()));
    }
    try {
      await _secure.write(key: _sCxCookies, value: chaoxing.jar.serialize());
    } catch (_) {}
    notifyListeners();
  }

  Future<void> saveChaoxingHomeworks(List<ChaoxingHomework> list) async {
    homeworks = list;
    await _prefs?.setString(
      _kCxHomeworks,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> saveChaoxingNotices(List<ChaoxingNotice> list) async {
    notices = list;
    await _prefs?.setString(
      _kCxNotices,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> logoutChaoxing() async {
    chaoxing.jar.clear();
    chaoxing.loggedIn = false;
    cxProfile = null;
    try {
      await _secure.delete(key: _sCxCookies);
    } catch (_) {}
    await _prefs?.remove(_kCxProfile);
    notifyListeners();
  }

  // ---- 快递与身份码 ----
  Future<void> saveTaobaoCookie(String cookie) async {
    tbCookie = cookie.trim();
    try {
      await _secure.write(key: _sTbCookie, value: tbCookie);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> savePddCookie(String cookie) async {
    pddCookie = cookie.trim();
    try {
      await _secure.write(key: _sPddCookie, value: pddCookie);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> saveJdCookie(String cookie) async {
    jdCookie = cookie.trim();
    try {
      await _secure.write(key: _sJdCookie, value: jdCookie);
    } catch (_) {}
    notifyListeners();
  }

  void setTaobaoResult(TaobaoCainiaoResult res) {
    tbResult = res;
    notifyListeners();
  }

  void setPddResult(PddQueryResult res) {
    pddResult = res;
    notifyListeners();
  }

  void setJdResult(JdIdentityResult res) {
    jdResult = res;
    notifyListeners();
  }

  Future<void> addManualPickup(ManualPickupCode item) async {
    manualPickups = [item, ...manualPickups];
    await _persistPickups();
  }

  Future<void> toggleManualPickup(String id) async {
    manualPickups = manualPickups
        .map((e) => e.id == id ? e.copyWith(picked: !e.picked) : e)
        .toList();
    await _persistPickups();
  }

  Future<void> removeManualPickup(String id) async {
    manualPickups = manualPickups.where((e) => e.id != id).toList();
    await _persistPickups();
  }

  Future<void> _persistPickups() async {
    await _prefs?.setString(
      _kManualPickups,
      jsonEncode(manualPickups.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> clearAllData() async {
    await logoutZhengfang();
    await logoutChaoxing();
    tbCookie = '';
    pddCookie = '';
    jdCookie = '';
    tbResult = null;
    pddResult = null;
    jdResult = null;
    schedules = [const ScheduleTable(id: 'default', name: '我的课表')];
    activeScheduleId = 'default';
    grades = [];
    gradeSummary = const GradeSummary();
    exams = [];
    studentProfile = const StudentProfile();
    academicNews = [];
    homeworks = [];
    notices = [];
    manualPickups = [];
    try {
      await _secure.deleteAll();
      await _prefs?.clear();
    } catch (_) {}
    notifyListeners();
  }
}
