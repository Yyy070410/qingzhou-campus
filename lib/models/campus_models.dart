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
  final int startSection; // 1..12
  final int endSection; // 1..12
  final List<int> weeks;
  final String weeksRaw;
  final String jcRaw;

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
  });

  bool isInWeek(int week) => weeks.isEmpty || weeks.contains(week);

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
    return CourseItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      teacher: (json['teacher'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      weekday: (int.tryParse((json['weekday'] ?? 1).toString()) ?? 1).clamp(1, 7),
      startSection:
          (int.tryParse((json['startSection'] ?? 1).toString()) ?? 1).clamp(1, 12),
      endSection:
          (int.tryParse((json['endSection'] ?? 2).toString()) ?? 2).clamp(1, 12),
      weeks: parsedWeeks,
      weeksRaw: (json['weeksRaw'] ?? '').toString(),
      jcRaw: (json['jcRaw'] ?? '').toString(),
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
