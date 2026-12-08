/// 学习通个人资料
class ChaoxingProfile {
  final String name;
  final String school;
  final String uid;
  final String fid;

  const ChaoxingProfile({
    required this.name,
    required this.school,
    required this.uid,
    required this.fid,
  });

  factory ChaoxingProfile.fromJson(Map<String, dynamic> json) =>
      ChaoxingProfile(
        name: (json['name'] ?? '').toString(),
        school: (json['school'] ?? '').toString(),
        uid: (json['uid'] ?? '').toString(),
        fid: (json['fid'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'school': school,
        'uid': uid,
        'fid': fid,
      };
}

/// 学习通课程
class ChaoxingCourse {
  final String name;
  final String teacher;
  final String courseId;
  final String clazzId;
  final String cpi;

  const ChaoxingCourse({
    required this.name,
    required this.teacher,
    required this.courseId,
    required this.clazzId,
    required this.cpi,
  });
}

/// 学习通作业条目
class ChaoxingHomeworkItem {
  final String courseName;
  final String title;
  final String status;
  final String url;
  final String? deadlineText;
  final DateTime? deadline;
  final String? score;

  const ChaoxingHomeworkItem({
    required this.courseName,
    required this.title,
    required this.status,
    required this.url,
    this.deadlineText,
    this.deadline,
    this.score,
  });

  static const _doneMarks = ['已完成', '已提交', '待批阅', '已批阅', '已批改'];

  bool get isPending => !_doneMarks.any((m) => status.contains(m));

  factory ChaoxingHomeworkItem.fromJson(Map<String, dynamic> json) =>
      ChaoxingHomeworkItem(
        courseName: (json['courseName'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        deadlineText: json['deadlineText']?.toString(),
        deadline: json['deadline'] != null
            ? DateTime.tryParse(json['deadline'].toString())
            : null,
        score: json['score']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'courseName': courseName,
        'title': title,
        'status': status,
        'url': url,
        'deadlineText': deadlineText,
        'deadline': deadline?.toIso8601String(),
        'score': score,
      };
}

/// 学习通通知条目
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

  factory ChaoxingNotice.fromJson(Map<String, dynamic> json) => ChaoxingNotice(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        content: (json['content'] ?? '').toString(),
        sender: (json['sender'] ?? '').toString(),
        sendTime: (json['sendTime'] ?? '').toString(),
        isRead: json['isRead'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'sender': sender,
        'sendTime': sendTime,
        'isRead': isRead,
      };
}

/// 学习通考试条目
class ChaoxingExamItem {
  final String name;
  final String timeRange;
  final String status;
  final String answerStatus;
  final String score;

  const ChaoxingExamItem({
    required this.name,
    required this.timeRange,
    required this.status,
    required this.answerStatus,
    required this.score,
  });

  factory ChaoxingExamItem.fromJson(Map<String, dynamic> json) =>
      ChaoxingExamItem(
        name: (json['name'] ?? '').toString(),
        timeRange: (json['timeRange'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        answerStatus: (json['answerStatus'] ?? '').toString(),
        score: (json['score'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'timeRange': timeRange,
        'status': status,
        'answerStatus': answerStatus,
        'score': score,
      };
}
