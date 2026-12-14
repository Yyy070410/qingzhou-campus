/// 轻舟校园核心数据模型（全部 JSON 解析采用安全类型转换，防止冷启动或脏缓存崩溃）

class SelectOption {
  final String label;
  final String value;

  const SelectOption({required this.label, required this.value});

  Map<String, dynamic> toJson() => {'label': label, 'value': value};

  factory SelectOption.fromJson(Map<String, dynamic> json) => SelectOption(
        label: (json['label'] ?? '').toString(),
        value: (json['value'] ?? '').toString(),
      );
}

class CourseItem {
  final String id;
  final String name;
  final String teacher;
  final String location;
  final int weekday; // 1..7
  final int startSection; // 1..14
  final int endSection; // 1..14
  final List<int> weeks;
  final String weeksRaw;
  final String jcRaw;
  final bool isCustom;
  final int? colorValue;
  final String note;

  const CourseItem({
    required this.id,
    required this.name,
    required this.teacher,
    required this.location,
    required this.weekday,
    required this.startSection,
    required this.endSection,
    required this.weeks,
    this.weeksRaw = '',
    this.jcRaw = '',
    this.isCustom = false,
    this.colorValue,
    this.note = '',
  });

  bool isInWeek(int week) => weeks.isEmpty || weeks.contains(week);

  /// 将周次列表格式化为简洁可读文本（如 "1-16周"、"1-15周(单)"、"2,5-8周"）
  static String formatWeeksLabel(List<int> rawWeeks) {
    if (rawWeeks.isEmpty) return '全部周';
    final sorted = rawWeeks.toSet().toList()..sort();
    if (sorted.length == 1) return '第${sorted.first}周';

    final first = sorted.first;
    final last = sorted.last;
    // 检测连续区间 / 连续单周 / 连续双周
    if (sorted.length == last - first + 1) {
      return '$first-$last周';
    }
    final allOdd = sorted.every((w) => w.isOdd);
    final allEven = sorted.every((w) => w.isEven);
    if ((allOdd || allEven) && sorted.length >= 3) {
      var stepTwo = true;
      for (var i = 1; i < sorted.length; i++) {
        if (sorted[i] - sorted[i - 1] != 2) {
          stepTwo = false;
          break;
        }
      }
      if (stepTwo) {
        return '$first-$last周(${allOdd ? "单" : "双"})';
      }
    }

    // 分段压缩
    final parts = <String>[];
    var segStart = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      if (cur == prev + 1) {
        prev = cur;
      } else {
        parts.add(segStart == prev ? '$segStart' : '$segStart-$prev');
        segStart = cur;
        prev = cur;
      }
    }
    parts.add(segStart == prev ? '$segStart' : '$segStart-$prev');
    return '${parts.join(",")}周';
  }

  CourseItem copyWith({
    String? id,
    String? name,
    String? teacher,
    String? location,
    int? weekday,
    int? startSection,
    int? endSection,
    List<int>? weeks,
    String? weeksRaw,
    String? jcRaw,
    bool? isCustom,
    int? colorValue,
    bool clearColor = false,
    String? note,
  }) {
    return CourseItem(
      id: id ?? this.id,
      name: name ?? this.name,
      teacher: teacher ?? this.teacher,
      location: location ?? this.location,
      weekday: weekday ?? this.weekday,
      startSection: startSection ?? this.startSection,
      endSection: endSection ?? this.endSection,
      weeks: weeks ?? this.weeks,
      weeksRaw: weeksRaw ?? this.weeksRaw,
      jcRaw: jcRaw ?? this.jcRaw,
      isCustom: isCustom ?? this.isCustom,
      colorValue: clearColor ? null : (colorValue ?? this.colorValue),
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'teacher': teacher,
        'location': location,
        'weekday': weekday,
        'startSection': startSection,
        'endSection': endSection,
        'weeks': weeks,
        'weeksRaw': weeksRaw,
        'jcRaw': jcRaw,
        'isCustom': isCustom,
        'colorValue': colorValue,
        'note': note,
      };

  factory CourseItem.fromJson(Map<String, dynamic> json) {
    final rawWeeks = json['weeks'];
    final parsedWeeks = <int>[];
    if (rawWeeks is List) {
      for (final w in rawWeeks) {
        final v = int.tryParse(w.toString());
        if (v != null) parsedWeeks.add(v);
      }
    }
    final sSec =
        (int.tryParse((json['startSection'] ?? 1).toString()) ?? 1).clamp(1, 14);
    final eSec =
        (int.tryParse((json['endSection'] ?? sSec).toString()) ?? sSec)
            .clamp(sSec, 14);
    final rawColor = json['colorValue'];
    final parsedColor =
        rawColor == null ? null : int.tryParse(rawColor.toString());
    return CourseItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      teacher: (json['teacher'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      weekday: (int.tryParse((json['weekday'] ?? 1).toString()) ?? 1).clamp(1, 7),
      startSection: sSec,
      endSection: eSec,
      weeks: parsedWeeks,
      weeksRaw: (json['weeksRaw'] ?? '').toString(),
      jcRaw: (json['jcRaw'] ?? '').toString(),
      isCustom: json['isCustom'] == true,
      colorValue: parsedColor,
      note: (json['note'] ?? '').toString(),
    );
  }
}

/// 独立课表本（支持多课表切换、自定义总周数/节次数/周末显示及导入导出分享）
class ScheduleTable {
  final String id;
  final String name;
  final String semesterLabel;
  final int totalWeeks; // 12..30
  final int maxSections; // 8..14
  final bool showWeekend;
  final bool showNonCurrentWeek;
  final List<CourseItem> courses;

  const ScheduleTable({
    required this.id,
    required this.name,
    this.semesterLabel = '',
    this.totalWeeks = 20,
    this.maxSections = 12,
    this.showWeekend = true,
    this.showNonCurrentWeek = false,
    this.courses = const [],
  });

  ScheduleTable copyWith({
    String? id,
    String? name,
    String? semesterLabel,
    int? totalWeeks,
    int? maxSections,
    bool? showWeekend,
    bool? showNonCurrentWeek,
    List<CourseItem>? courses,
  }) {
    return ScheduleTable(
      id: id ?? this.id,
      name: name ?? this.name,
      semesterLabel: semesterLabel ?? this.semesterLabel,
      totalWeeks: (totalWeeks ?? this.totalWeeks).clamp(12, 30),
      maxSections: (maxSections ?? this.maxSections).clamp(8, 14),
      showWeekend: showWeekend ?? this.showWeekend,
      showNonCurrentWeek: showNonCurrentWeek ?? this.showNonCurrentWeek,
      courses: courses ?? this.courses,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'semesterLabel': semesterLabel,
        'totalWeeks': totalWeeks,
        'maxSections': maxSections,
        'showWeekend': showWeekend,
        'showNonCurrentWeek': showNonCurrentWeek,
        'courses': courses.map((c) => c.toJson()).toList(),
      };

  factory ScheduleTable.fromJson(Map<String, dynamic> json) {
    final rawList = json['courses'];
    final parsedCourses = <CourseItem>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          parsedCourses.add(
            CourseItem.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return ScheduleTable(
      id: (json['id'] ?? 'default').toString(),
      name: (json['name'] ?? '我的课表').toString(),
      semesterLabel: (json['semesterLabel'] ?? '').toString(),
      totalWeeks:
          (int.tryParse((json['totalWeeks'] ?? 20).toString()) ?? 20).clamp(12, 30),
      maxSections:
          (int.tryParse((json['maxSections'] ?? 12).toString()) ?? 12).clamp(8, 14),
      showWeekend: json['showWeekend'] != false,
      showNonCurrentWeek: json['showNonCurrentWeek'] == true,
      courses: parsedCourses,
    );
  }
}

class GradeItem {
  final String courseName;
  final String credit;
  final String score;
  final String gpa;
  final String courseType;
  final String examNature;
  final String term;
  final String teacher;
  final String college;
  final bool isFailed;

  const GradeItem({
    required this.courseName,
    required this.credit,
    required this.score,
    required this.gpa,
    this.courseType = '',
    this.examNature = '',
    this.term = '',
    this.teacher = '',
    this.college = '',
    this.isFailed = false,
  });

  Map<String, dynamic> toJson() => {
        'courseName': courseName,
        'credit': credit,
        'score': score,
        'gpa': gpa,
        'courseType': courseType,
        'examNature': examNature,
        'term': term,
        'teacher': teacher,
        'college': college,
        'isFailed': isFailed,
      };

  factory GradeItem.fromJson(Map<String, dynamic> json) => GradeItem(
        courseName: (json['courseName'] ?? '').toString(),
        credit: (json['credit'] ?? '').toString(),
        score: (json['score'] ?? '').toString(),
        gpa: (json['gpa'] ?? '').toString(),
        courseType: (json['courseType'] ?? '').toString(),
        examNature: (json['examNature'] ?? '').toString(),
        term: (json['term'] ?? '').toString(),
        teacher: (json['teacher'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        isFailed: json['isFailed'] == true,
      );
}

class GradeSummary {
  final int count;
  final double totalCredit;
  final String avgGpa;
  final int failedCount;

  const GradeSummary({
    this.count = 0,
    this.totalCredit = 0,
    this.avgGpa = '—',
    this.failedCount = 0,
  });

  Map<String, dynamic> toJson() => {
        'count': count,
        'totalCredit': totalCredit,
        'avgGpa': avgGpa,
        'failedCount': failedCount,
      };

  factory GradeSummary.fromJson(Map<String, dynamic> json) => GradeSummary(
        count: int.tryParse((json['count'] ?? 0).toString()) ?? 0,
        totalCredit: double.tryParse((json['totalCredit'] ?? 0).toString()) ?? 0,
        avgGpa: (json['avgGpa'] ?? '—').toString(),
        failedCount: int.tryParse((json['failedCount'] ?? 0).toString()) ?? 0,
      );
}

class ExamItem {
  final String courseName;
  final String time;
  final String room;
  final String seat;
  final String campus;
  final String examName;
  final String credit;
  final int? daysLeft;

  const ExamItem({
    required this.courseName,
    required this.time,
    required this.room,
    required this.seat,
    required this.campus,
    required this.examName,
    required this.credit,
    this.daysLeft,
  });

  Map<String, dynamic> toJson() => {
        'courseName': courseName,
        'time': time,
        'room': room,
        'seat': seat,
        'campus': campus,
        'examName': examName,
        'credit': credit,
        'daysLeft': daysLeft,
      };

  factory ExamItem.fromJson(Map<String, dynamic> json) => ExamItem(
        courseName: (json['courseName'] ?? '').toString(),
        time: (json['time'] ?? '').toString(),
        room: (json['room'] ?? '').toString(),
        seat: (json['seat'] ?? '').toString(),
        campus: (json['campus'] ?? '').toString(),
        examName: (json['examName'] ?? '').toString(),
        credit: (json['credit'] ?? '').toString(),
        daysLeft: json['daysLeft'] == null
            ? null
            : int.tryParse(json['daysLeft'].toString()),
      );
}

class FreeClassroomItem {
  final String name;
  final String seats;
  final String type;
  final String building;
  final String campus;

  const FreeClassroomItem({
    required this.name,
    required this.seats,
    required this.type,
    required this.building,
    required this.campus,
  });
}

class StudentProfile {
  final String name;
  final String studentId;
  final String college;
  final String major;
  final String className;
  final String grade;

  const StudentProfile({
    this.name = '',
    this.studentId = '',
    this.college = '',
    this.major = '',
    this.className = '',
    this.grade = '',
  });

  bool get isEmpty => name.isEmpty && studentId.isEmpty && college.isEmpty;

  Map<String, dynamic> toJson() => {
        'name': name,
        'studentId': studentId,
        'college': college,
        'major': major,
        'className': className,
        'grade': grade,
      };

  factory StudentProfile.fromJson(Map<String, dynamic> json) => StudentProfile(
        name: (json['name'] ?? '').toString(),
        studentId: (json['studentId'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        major: (json['major'] ?? '').toString(),
        className: (json['className'] ?? '').toString(),
        grade: (json['grade'] ?? '').toString(),
      );
}

class AcademicNewsItem {
  final String title;
  final String date;

  const AcademicNewsItem({required this.title, required this.date});

  Map<String, dynamic> toJson() => {'title': title, 'date': date};

  factory AcademicNewsItem.fromJson(Map<String, dynamic> json) =>
      AcademicNewsItem(
        title: (json['title'] ?? '').toString(),
        date: (json['date'] ?? '').toString(),
      );
}

/// 许昌学院官网与各二级学院官网资讯条目
class PortalArticle {
  final String title;
  final String date;
  final String url;
  final String source;
  final String category;

  const PortalArticle({
    required this.title,
    required this.date,
    required this.url,
    required this.source,
    this.category = '',
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'date': date,
        'url': url,
        'source': source,
        'category': category,
      };

  factory PortalArticle.fromJson(Map<String, dynamic> json) => PortalArticle(
        title: (json['title'] ?? '').toString(),
        date: (json['date'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        source: (json['source'] ?? '').toString(),
        category: (json['category'] ?? '').toString(),
      );
}

class ChaoxingProfile {
  final String name;
  final String school;
  final String uid;
  final String fid;

  const ChaoxingProfile({
    this.name = '',
    this.school = '',
    this.uid = '',
    this.fid = '427',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'school': school,
        'uid': uid,
        'fid': fid,
      };

  factory ChaoxingProfile.fromJson(Map<String, dynamic> json) =>
      ChaoxingProfile(
        name: (json['name'] ?? '').toString(),
        school: (json['school'] ?? '').toString(),
        uid: (json['uid'] ?? '').toString(),
        fid: (json['fid'] ?? '427').toString(),
      );
}

class ChaoxingHomework {
  final String courseName;
  final String title;
  final String status;
  final bool pending;
  final String url;
  final String? deadlineText;
  final String? deadlineIso;
  final String? score;

  const ChaoxingHomework({
    required this.courseName,
    required this.title,
    required this.status,
    required this.pending,
    required this.url,
    this.deadlineText,
    this.deadlineIso,
    this.score,
  });

  Map<String, dynamic> toJson() => {
        'courseName': courseName,
        'title': title,
        'status': status,
        'pending': pending,
        'url': url,
        'deadlineText': deadlineText,
        'deadlineIso': deadlineIso,
        'score': score,
      };

  factory ChaoxingHomework.fromJson(Map<String, dynamic> json) =>
      ChaoxingHomework(
        courseName: (json['courseName'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        pending: json['pending'] == true,
        url: (json['url'] ?? '').toString(),
        deadlineText: json['deadlineText']?.toString(),
        deadlineIso: json['deadlineIso']?.toString(),
        score: json['score']?.toString(),
      );
}

class ChaoxingNotice {
  final String id;
  final String title;
  final String content;
  final String sender;
  final String sendTime;
  final bool isRead;

  const ChaoxingNotice({
    required this.id,
    required this.title,
    required this.content,
    required this.sender,
    required this.sendTime,
    required this.isRead,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'sender': sender,
        'sendTime': sendTime,
        'isRead': isRead,
      };

  factory ChaoxingNotice.fromJson(Map<String, dynamic> json) => ChaoxingNotice(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        content: (json['content'] ?? '').toString(),
        sender: (json['sender'] ?? '').toString(),
        sendTime: (json['sendTime'] ?? '').toString(),
        isRead: json['isRead'] != false,
      );
}

class ParcelItem {
  final String platform;
  final String mailNo;
  final String company;
  final String title;
  final String station;
  final String pickupCode;
  final String status;

  const ParcelItem({
    required this.platform,
    required this.mailNo,
    required this.company,
    required this.title,
    required this.station,
    required this.pickupCode,
    required this.status,
  });

  Map<String, dynamic> toJson() => {
        'platform': platform,
        'mailNo': mailNo,
        'company': company,
        'title': title,
        'station': station,
        'pickupCode': pickupCode,
        'status': status,
      };

  factory ParcelItem.fromJson(Map<String, dynamic> json) => ParcelItem(
        platform: (json['platform'] ?? '').toString(),
        mailNo: (json['mailNo'] ?? '').toString(),
        company: (json['company'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        station: (json['station'] ?? '').toString(),
        pickupCode: (json['pickupCode'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
      );
}

class ManualPickupCode {
  final String id;
  final String code;
  final String station;
  final String platform;
  final bool picked;
  final String createdAt;

  const ManualPickupCode({
    required this.id,
    required this.code,
    required this.station,
    required this.platform,
    this.picked = false,
    required this.createdAt,
  });

  ManualPickupCode copyWith({bool? picked}) => ManualPickupCode(
        id: id,
        code: code,
        station: station,
        platform: platform,
        picked: picked ?? this.picked,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'station': station,
        'platform': platform,
        'picked': picked,
        'createdAt': createdAt,
      };

  factory ManualPickupCode.fromJson(Map<String, dynamic> json) =>
      ManualPickupCode(
        id: (json['id'] ?? '').toString(),
        code: (json['code'] ?? '').toString(),
        station: (json['station'] ?? '').toString(),
        platform: (json['platform'] ?? '').toString(),
        picked: json['picked'] == true,
        createdAt: (json['createdAt'] ?? '').toString(),
      );
}
