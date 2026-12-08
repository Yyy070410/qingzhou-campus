/// 通用课程数据模型（支持任意节次 1..12 与任意周次组合）
class CourseItem {
  final String id;
  final String name;
  final String teacher;
  final String location;
  final int weekday; // 1 = 周一 ... 7 = 周日
  final int startSection; // 开始节次 (1..12)
  final int endSection; // 结束节次 (1..12)
  final List<int> weeks; // 上课周次列表，如 [1, 2, 3, ..., 16]
  final int colorIndex;

  const CourseItem({
    required this.id,
    required this.name,
    this.teacher = '',
    this.location = '',
    required this.weekday,
    required this.startSection,
    required this.endSection,
    required this.weeks,
    this.colorIndex = 0,
  });

  int get span => (endSection - startSection + 1).clamp(1, 12);

  bool occursInWeek(int week) => weeks.contains(week);

  /// 将周次数组格式化为易读文本，如 "1-16周"、"1-15周(单)"
  String get weeksLabel {
    if (weeks.isEmpty) return '未设置周次';
    final sorted = weeks.toSet().toList()..sort();
    if (sorted.length == 1) return '第${sorted.first}周';

    final allOdd = sorted.every((w) => w.isOdd);
    final allEven = sorted.every((w) => w.isEven);
    if ((allOdd || allEven) && sorted.length >= 2) {
      bool step2 = true;
      for (int i = 1; i < sorted.length; i++) {
        if (sorted[i] - sorted[i - 1] != 2) {
          step2 = false;
          break;
        }
      }
      if (step2) {
        return '${sorted.first}-${sorted.last}周(${allOdd ? '单' : '双'})';
      }
    }

    final List<String> parts = [];
    int start = sorted.first;
    int prev = sorted.first;
    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i] == prev + 1) {
        prev = sorted[i];
      } else {
        parts.add(start == prev ? '$start' : '$start-$prev');
        start = prev = sorted[i];
      }
    }
    parts.add(start == prev ? '$start' : '$start-$prev');
    return '${parts.join(',')}周';
  }

  CourseItem copyWith({
    String? name,
    String? teacher,
    String? location,
    int? weekday,
    int? startSection,
    int? endSection,
    List<int>? weeks,
    int? colorIndex,
  }) {
    return CourseItem(
      id: id,
      name: name ?? this.name,
      teacher: teacher ?? this.teacher,
      location: location ?? this.location,
      weekday: weekday ?? this.weekday,
      startSection: startSection ?? this.startSection,
      endSection: endSection ?? this.endSection,
      weeks: weeks ?? this.weeks,
      colorIndex: colorIndex ?? this.colorIndex,
    );
  }

  factory CourseItem.fromJson(Map<String, dynamic> json) {
    final rawWeeks = json['weeks'];
    final List<int> parsedWeeks = [];
    if (rawWeeks is List) {
      for (final w in rawWeeks) {
        final v = w is int ? w : int.tryParse('$w');
        if (v != null && v >= 1 && v <= 30) parsedWeeks.add(v);
      }
    }
    final start = (json['startSection'] is int
            ? json['startSection'] as int
            : int.tryParse('${json['startSection'] ?? 1}') ?? 1)
        .clamp(1, 12);
    final end = (json['endSection'] is int
            ? json['endSection'] as int
            : int.tryParse('${json['endSection'] ?? start}') ?? start)
        .clamp(start, 12);
    final wd = (json['weekday'] is int
            ? json['weekday'] as int
            : int.tryParse('${json['weekday'] ?? 1}') ?? 1)
        .clamp(1, 7);

    return CourseItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '未命名课程').toString(),
      teacher: (json['teacher'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      weekday: wd,
      startSection: start,
      endSection: end,
      weeks: parsedWeeks.isEmpty ? [1] : parsedWeeks,
      colorIndex: json['colorIndex'] is int
          ? json['colorIndex'] as int
          : int.tryParse('${json['colorIndex'] ?? 0}') ?? 0,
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
        'colorIndex': colorIndex,
      };
}

/// 预设简约课程色卡
const List<int> kCoursePaletteColors = [
  0xFF3B82F6, // 蓝
  0xFF10B981, // 绿
  0xFFF59E0B, // 琥珀
  0xFF8B5CF6, // 紫
  0xFFEC4899, // 粉
  0xFF06B6D4, // 青
  0xFFF97316, // 橙
  0xFF6366F1, // 靛蓝
  0xFF14B8A6, // 蓝绿
  0xFFEF4444, // 红
];

/// 标准高校 12 节次参考时间
const List<({String start, String end})> kDefaultSectionTimes = [
  (start: '08:00', end: '08:45'),
  (start: '08:55', end: '09:40'),
  (start: '10:00', end: '10:45'),
  (start: '10:55', end: '11:40'),
  (start: '14:00', end: '14:45'),
  (start: '14:55', end: '15:40'),
  (start: '16:00', end: '16:45'),
  (start: '16:55', end: '17:40'),
  (start: '19:00', end: '19:45'),
  (start: '19:55', end: '20:40'),
  (start: '20:50', end: '21:35'),
  (start: '21:45', end: '22:30'),
];
