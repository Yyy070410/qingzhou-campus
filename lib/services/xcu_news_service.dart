import '../core/cookie_jar.dart';
import '../models/campus_models.dart';

class XcuCollege {
  final String id;
  final String name;
  final String url;
  final List<String> keywords;

  const XcuCollege({
    required this.id,
    required this.name,
    required this.url,
    this.keywords = const [],
  });
}

enum XcuNewsChannel {
  college, // 所在学院官网通知与动态
  schoolNotice, // 许昌学院官网 · 通知通告
  schoolNews, // 许昌学院官网 · 校园要闻
  schoolAcademic, // 许昌学院官网 · 学术预告
}

/// 许昌学院官网与全部二级学院官网资讯直连服务（无需登录，纯本地直连解析）
class XcuNewsService {
  static const String schoolNoticeUrl = 'https://www.xcu.edu.cn/tztg.htm';
  static const String schoolNewsUrl = 'https://www.xcu.edu.cn/xwdt/xyyw.htm';
  static const String schoolAcademicUrl = 'https://www.xcu.edu.cn/xsyg.htm';

  /// 全部 22 个许昌学院教学院部与书院官网（核验自 https://www.xcu.edu.cn/ybsz.htm）
  static const List<XcuCollege> colleges = [
    XcuCollege(
      id: 'xxgcxy',
      name: '信息工程学院（软件学院）',
      url: 'https://xxgcxy.xcu.edu.cn/',
      keywords: ['信息工程', '软件', '智能交通', '计算机'],
    ),
    XcuCollege(
      id: 'dqjxgc',
      name: '电气工程学院',
      url: 'https://dqjxgc.xcu.edu.cn/',
      keywords: ['电气', '电子信息', '自动化'],
    ),
    XcuCollege(
      id: 'jidian',
      name: '机电工程学院',
      url: 'https://jidian.xcu.edu.cn/',
      keywords: ['机电', '机械', '工程训练'],
    ),
    XcuCollege(
      id: 'shuxue',
      name: '数理学院',
      url: 'https://shuxue.xcu.edu.cn/',
      keywords: ['数理', '数学', '物理'],
    ),
    XcuCollege(
      id: 'cailiao',
      name: '化工与材料学院',
      url: 'https://cailiao.xcu.edu.cn/',
      keywords: ['化工', '材料', '化学'],
    ),
    XcuCollege(
      id: 'tumu',
      name: '土木工程学院',
      url: 'https://tumu.xcu.edu.cn/',
      keywords: ['土木', '建筑'],
    ),
    XcuCollege(
      id: 'chenghuan',
      name: '地理与空间信息学院',
      url: 'https://chenghuan.xcu.edu.cn/',
      keywords: ['地理', '空间信息', '城环', '城乡'],
    ),
    XcuCollege(
      id: 'shipin',
      name: '食品与药学院',
      url: 'https://shipin.xcu.edu.cn/',
      keywords: ['食品', '药学', '生物'],
    ),
    XcuCollege(
      id: 'yxy',
      name: '医学院',
      url: 'https://yxy.xcu.edu.cn/',
      keywords: ['医学', '护理', '康复'],
    ),
    XcuCollege(
      id: 'jingguan',
      name: '商学院',
      url: 'https://jingguan.xcu.edu.cn/',
      keywords: ['商学', '经管', '经济', '管理', '会计', '财务'],
    ),
    XcuCollege(
      id: 'fazheng',
      name: '法学院',
      url: 'https://fazheng.xcu.edu.cn/',
      keywords: ['法学', '法政'],
    ),
    XcuCollege(
      id: 'zhongwen',
      name: '文史与传媒学院',
      url: 'https://zhongwen.xcu.edu.cn/',
      keywords: ['文史', '传媒', '中文', '新闻', '历史'],
    ),
    XcuCollege(
      id: 'wgyxy',
      name: '外国语学院',
      url: 'https://wgyxy.xcu.edu.cn/',
      keywords: ['外国语', '外语', '英语'],
    ),
    XcuCollege(
      id: 'jiaoyu',
      name: '教育学院',
      url: 'https://jiaoyu.xcu.edu.cn/',
      keywords: ['教育', '学前', '小学教育'],
    ),
    XcuCollege(
      id: 'xcmy',
      name: '马克思主义学院',
      url: 'https://xcmy.xcu.edu.cn/',
      keywords: ['马克思', '思政'],
    ),
    XcuCollege(
      id: 'tiyu',
      name: '体育学院',
      url: 'https://tiyu.xcu.edu.cn/',
      keywords: ['体育'],
    ),
    XcuCollege(
      id: 'meishu',
      name: '美术与设计学院',
      url: 'https://meishu.xcu.edu.cn/',
      keywords: ['美术', '设计', '艺术', '钧瓷'],
    ),
    XcuCollege(
      id: 'yinyue',
      name: '音乐舞蹈学院',
      url: 'https://yinyue.xcu.edu.cn/',
      keywords: ['音乐', '舞蹈'],
    ),
    XcuCollege(
      id: 'ise',
      name: '国际教育学院',
      url: 'https://ise.xcu.edu.cn/',
      keywords: ['国际教育', '国际'],
    ),
    XcuCollege(
      id: 'jixu',
      name: '继续教育学院',
      url: 'https://jixu.xcu.edu.cn/',
      keywords: ['继续教育'],
    ),
    XcuCollege(
      id: 'hysy',
      name: '弘毅书院',
      url: 'https://xcxyhysy.xcu.edu.cn/',
      keywords: ['弘毅'],
    ),
    XcuCollege(
      id: 'boya',
      name: '博雅书院',
      url: 'https://xcxyboya.xcu.edu.cn/',
      keywords: ['博雅'],
    ),
  ];

  final HttpSessionClient client;
  final AppCookieJar _jar = AppCookieJar();

  XcuNewsService({HttpSessionClient? client})
      : client = client ?? HttpSessionClient();

  static XcuCollege findById(String id) {
    return colleges.firstWhere(
      (c) => c.id == id,
      orElse: () => colleges.first,
    );
  }

  /// 根据正方学籍信息中的学院名称自动匹配对应二级学院官网
  static XcuCollege? matchCollegeByName(String rawCollegeName) {
    final clean = rawCollegeName.trim();
    if (clean.isEmpty) return null;
    for (final c in colleges) {
      if (clean.contains(c.name) || c.name.contains(clean)) return c;
      for (final kw in c.keywords) {
        if (clean.contains(kw)) return c;
      }
    }
    return null;
  }

  static String _stripHtml(String raw) {
    return raw
        .replaceAll(
          RegExp(r'<script[\s\S]*?</script>|<style[\s\S]*?</style>',
              caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// 通用解析许昌学院及各二级学院博达（VSB）CMS 页面文章列表
  static List<PortalArticle> parseArticles(
    String html,
    String baseUrl, {
    required String source,
    String category = '',
  }) {
    final baseUri = Uri.parse(baseUrl);
    final results = <PortalArticle>[];
    final seen = <String>{};

    final aReg = RegExp(
      r'''<a([^>]*href=["']([^"']*info/\d+/\d+\.htm[^"']*)["'][^>]*)>([\s\S]*?)</a>''',
      caseSensitive: false,
    );

    for (final m in aReg.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final rawHref = (m.group(2) ?? '').trim();
      final innerHtml = m.group(3) ?? '';

      String absUrl;
      try {
        absUrl = baseUri.resolve(rawHref).toString();
      } catch (_) {
        continue;
      }
      if (seen.contains(absUrl)) continue;

      final titleAttr = RegExp(r'''title=["']([^"']+)["']''', caseSensitive: false)
              .firstMatch(attrs)
              ?.group(1)
              ?.trim() ??
          '';
      final headingMatch = RegExp(
        r'''<(?:h[1-6]|p|div|span)[^>]*class=["'][^"']*(?:tit|title|bt|name)[^"']*["'][^>]*>([\s\S]*?)</(?:h[1-6]|p|div|span)>''',
        caseSensitive: false,
      ).firstMatch(innerHtml);

      var title = _stripHtml(
        titleAttr.isNotEmpty
            ? titleAttr
            : (headingMatch?.group(1) ?? innerHtml),
      );

      // 提取日期（优先全量 YYYY-MM-DD，再匹配 "DD YYYY-MM" 卡片格式，最后 MM-DD）
      final afterEnd = (m.end + 260) > html.length ? html.length : m.end + 260;
      final ctxPlain = _stripHtml('$innerHtml ${html.substring(m.end, afterEnd)}');
      var date = '';
      final dFull = RegExp(r'(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})')
          .firstMatch(ctxPlain);
      final dYmDay = RegExp(r'\b(\d{1,2})\s+(20\d{2})[-/.](\d{1,2})\b')
          .firstMatch(ctxPlain);
      final dShort = RegExp(r'(?:^|[\s\[])(0?[1-9]|1[0-2])[.-](0?[1-9]|[12]\d|3[01])(?:$|[\s\]])')
          .firstMatch(ctxPlain);

      if (dFull != null) {
        date =
            '${dFull.group(1)}-${dFull.group(2)!.padLeft(2, '0')}-${dFull.group(3)!.padLeft(2, '0')}';
      } else if (dYmDay != null) {
        date =
            '${dYmDay.group(2)}-${dYmDay.group(3)!.padLeft(2, '0')}-${dYmDay.group(1)!.padLeft(2, '0')}';
      } else if (dShort != null) {
        date =
            '${dShort.group(1)!.padLeft(2, '0')}-${dShort.group(2)!.padLeft(2, '0')}';
      }

      // 清洗标题前缀日期与摘要冗余
      title = title
          .replaceFirst(RegExp(r'^\[\d{1,2}[-/.]\d{1,2}\]\s*'), '')
          .replaceFirst(RegExp(r'^\d{1,2}\s+20\d{2}[-/.]\d{1,2}\s+'), '')
          .replaceFirst(RegExp(r'^20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}\s+'), '')
          .replaceFirst(RegExp(r'^\d{2}\.\d{2}\s+'), '')
          .trim();

      if (title.length > 68 && titleAttr.isEmpty) {
        final cut = title.indexOf(
          RegExp(r'\s+(?:为深入|各位|根据|为了|一、|特邀专家)'),
        );
        if (cut > 8) title = title.substring(0, cut).trim();
      }

      if (title.length < 4 ||
          RegExp(r'^(点击查看|查看详情|更多|English|大学章程)$', caseSensitive: false)
              .hasMatch(title)) {
        continue;
      }

      seen.add(absUrl);
      results.add(
        PortalArticle(
          title: title,
          date: date,
          url: absUrl,
          source: source,
          category: category,
        ),
      );
    }

    return results;
  }

  /// 拉取许昌学院官网栏目（通知通告 / 校园要闻 / 学术预告）
  Future<List<PortalArticle>> fetchSchoolChannel(XcuNewsChannel channel) async {
    late final String url;
    late final String category;
    switch (channel) {
      case XcuNewsChannel.schoolNotice:
        url = schoolNoticeUrl;
        category = '通知通告';
        break;
      case XcuNewsChannel.schoolNews:
        url = schoolNewsUrl;
        category = '校园要闻';
        break;
      case XcuNewsChannel.schoolAcademic:
        url = schoolAcademicUrl;
        category = '学术预告';
        break;
      case XcuNewsChannel.college:
        url = schoolNoticeUrl;
        category = '通知通告';
        break;
    }

    final resp = await client.request(_jar, url);
    if (resp.statusCode != 200) {
      throw Exception('访问许昌学院官网失败 (HTTP ${resp.statusCode})');
    }
    return parseArticles(
      resp.text,
      resp.finalUrl,
      source: '许昌学院官网',
      category: category,
    );
  }

  /// 拉取指定二级学院官网的通知公告与动态（自动发现院网 tzgg 通知栏目并合并首页资讯）
  Future<List<PortalArticle>> fetchCollegeNews(XcuCollege college) async {
    final resp = await client.request(_jar, college.url);
    if (resp.statusCode != 200) {
      throw Exception('访问${college.name}官网失败 (HTTP ${resp.statusCode})');
    }

    final merged = <PortalArticle>[];
    final seen = <String>{};

    // 1. 尝试自动发现学院的「通知公告」子栏目并优先拉取
    final baseUri = Uri.parse(resp.finalUrl);
    final navReg = RegExp(
      r'''<a[^>]+href=["']([^"']+\.htm)["'][^>]*>([\s\S]*?)</a>''',
      caseSensitive: false,
    );
    String? noticeSubUrl;
    for (final m in navReg.allMatches(resp.text)) {
      final href = (m.group(1) ?? '').trim();
      final text = _stripHtml(m.group(2) ?? '');
      if (href.contains('/info/')) continue;
      if (text.contains('通知公告') ||
          text.contains('通知通告') ||
          href.toLowerCase().contains('tzgg')) {
        try {
          noticeSubUrl = baseUri.resolve(href).toString();
          break;
        } catch (_) {}
      }
    }

    if (noticeSubUrl != null) {
      try {
        final subResp = await client.request(_jar, noticeSubUrl);
        if (subResp.statusCode == 200) {
          final notices = parseArticles(
            subResp.text,
            subResp.finalUrl,
            source: college.name,
            category: '学院通知',
          );
          for (final n in notices) {
            if (seen.add(n.url)) merged.add(n);
          }
        }
      } catch (_) {}
    }

    // 2. 合并学院首页最新资讯与动态
    final homeArticles = parseArticles(
      resp.text,
      resp.finalUrl,
      source: college.name,
      category: '学院动态',
    );
    for (final a in homeArticles) {
      if (seen.add(a.url)) merged.add(a);
    }

    return merged;
  }
}
