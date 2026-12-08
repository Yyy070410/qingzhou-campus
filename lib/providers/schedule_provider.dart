import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qingzhou_campus/models/course_item.dart';

/// 课表数据与正方绑定账号状态管理（纯本地存储）
class ScheduleProvider extends ChangeNotifier {
  static const _secureStorage = FlutterSecureStorage();
  static const _kCoursesKey = 'xcu_schedule_courses_v1';
  static const _kSemesterLabelKey = 'xcu_schedule_semester_label_v1';
  static const _kStudentNameKey = 'xcu_zf_student_name';
  static const _kStudentIdKey = 'xcu_zf_student_id';
  static const _kPasswordKey = 'xcu_zf_password';

  List<CourseItem> _courses = [];
  String _semesterLabel = '';
  String _studentName = '';
  String _studentId = '';

  List<CourseItem> get courses => List.unmodifiable(_courses);
  String get semesterLabel => _semesterLabel;
  String get studentName => _studentName;
  String get studentId => _studentId;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCoursesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _courses = decoded
              .whereType<Map>()
              .map((m) => CourseItem.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
      _semesterLabel = prefs.getString(_kSemesterLabelKey) ?? '';
      _studentName = prefs.getString(_kStudentNameKey) ?? '';
      _studentId = prefs.getString(_kStudentIdKey) ?? '';
    } catch (e) {
      if (kDebugMode) debugPrint('ScheduleProvider init error: $e');
    }
    notifyListeners();
  }

  Future<({String studentId, String password})> readSavedCredentials() async {
    try {
      final sid = await _secureStorage.read(key: _kStudentIdKey) ?? _studentId;
      final pwd = await _secureStorage.read(key: _kPasswordKey) ?? '';
      return (studentId: sid, password: pwd);
    } catch (_) {
      return (studentId: _studentId, password: '');
    }
  }

  Future<void> saveCredentials({
    required String studentId,
    required String password,
    required bool rememberPassword,
    String studentName = '',
  }) async {
    _studentId = studentId.trim();
    if (studentName.trim().isNotEmpty) {
      _studentName = studentName.trim();
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kStudentIdKey, _studentId);
      if (_studentName.isNotEmpty) {
        await prefs.setString(_kStudentNameKey, _studentName);
      }
      await _secureStorage.write(key: _kStudentIdKey, value: _studentId);
      if (rememberPassword && password.isNotEmpty) {
        await _secureStorage.write(key: _kPasswordKey, value: password);
      } else {
        await _secureStorage.delete(key: _kPasswordKey);
      }
    } catch (_) {}
  }

  /// 用导入的新课表替换本地课表
  Future<void> replaceCourses(
    List<CourseItem> newCourses, {
    String? semesterLabel,
    String? studentName,
  }) async {
    _courses = List<CourseItem>.from(newCourses);
    if (semesterLabel != null && semesterLabel.isNotEmpty) {
      _semesterLabel = semesterLabel;
    }
    if (studentName != null && studentName.isNotEmpty) {
      _studentName = studentName;
    }
    notifyListeners();
    await _persist();
  }

  Future<void> addOrUpdateCourse(CourseItem course) async {
    final idx = _courses.indexWhere((c) => c.id == course.id);
    if (idx >= 0) {
      _courses[idx] = course;
    } else {
      _courses.add(course);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> deleteCourse(String id) async {
    _courses.removeWhere((c) => c.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> clearAll() async {
    _courses = [];
    _semesterLabel = '';
    notifyListeners();
    await _persist();
  }

  List<CourseItem> coursesForWeek(int week) {
    return _courses.where((c) => c.occursInWeek(week)).toList();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kCoursesKey,
        jsonEncode(_courses.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(_kSemesterLabelKey, _semesterLabel);
      await prefs.setString(_kStudentNameKey, _studentName);
    } catch (_) {}
  }
}
