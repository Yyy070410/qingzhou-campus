import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:qingzhou_campus/core/cookie_jar.dart';
import 'package:qingzhou_campus/core/crypto_utils.dart';
import 'package:qingzhou_campus/main.dart';
import 'package:qingzhou_campus/models/campus_models.dart';
import 'package:qingzhou_campus/services/parcel_service.dart';
import 'package:qingzhou_campus/services/xcu_news_service.dart';
import 'package:qingzhou_campus/services/zhengfang_service.dart';
import 'package:qingzhou_campus/state/app_store.dart';
import 'package:qingzhou_campus/widgets/code128_widget.dart';

void main() {
  test('Chaoxing AES-128-CBC matches verified Node.js vector', () {
    expect(chaoxingAesEncrypt('13800138000'), 'yYcVatS+4J+JGnm88UM56A==');
  });

  test('MD5 hex produces expected lowercase digest', () {
    expect(md5Hex('hello'), '5d41402abc4b2a76b9719d911017c592');
  });

  test('AppCookieJar domain/path matching and persistence', () {
    final jar = AppCookieJar();
    jar.captureFromHeaders(
      [
        'JSESSIONID=abc123; Path=/jwglxt; Domain=jwglxt.xcu.edu.cn',
        'route=node1; Path=/',
      ],
      Uri.parse('https://jwglxt.xcu.edu.cn/jwglxt/xtgl/login_slogin.html'),
    );

    final header = jar.getHeaderForUri(
      Uri.parse('https://jwglxt.xcu.edu.cn/jwglxt/kbcx/xskbcx_cxXsgrkb.html'),
    );
    expect(header, contains('JSESSIONID=abc123'));
    expect(header, contains('route=node1'));

    final restored = AppCookieJar()..deserialize(jar.serialize());
    expect(restored.getCookieValue('JSESSIONID', 'xcu.edu.cn'), 'abc123');
  });

  test('Zhengfang URL normalization and schedule parsers', () {
    expect(
      normalizeJwxtUrl('https://jwglxt.xcu.edu.cn/jwglxt/xtgl/login_slogin.html'),
      'https://jwglxt.xcu.edu.cn/jwglxt/',
    );
    expect(parseSectionRange('1-2节'), (start: 1, end: 2));
    expect(parseWeeks('1-5周(单),8周'), [1, 3, 5, 8]);
  });

  test('Parcel SMS parser extracts code, station, and platform', () {
    final res = ParcelService.parsePickupSms(
      '【菜鸟驿站】您的圆通包裹已到达许昌学院南门菜鸟驿站，请凭取件码12-3-4567尽快取件。',
    );
    expect(res, isNotNull);
    expect(res!.code, '12-3-4567');
    expect(res.platform, '菜鸟驿站');
    expect(res.station, contains('菜鸟驿站'));
  });

  test('Code128Encoder produces valid START_B/checksum/STOP sequence', () {
    final codes = Code128Encoder.encodeB('QZ123456');
    expect(codes, isNotNull);
    expect(codes!.first, 104);
    expect(codes.last, 106);
    expect(codes.length, 'QZ123456'.length + 3);
  });

  test('XcuNewsService matches college names and parses VSB notice HTML', () {
    final col = XcuNewsService.matchCollegeByName('信息工程学院');
    expect(col, isNotNull);
    expect(col!.url, 'https://xxgcxy.xcu.edu.cn/');

    const sampleHtml = '''
      <ul>
        <li>
          <a href="info/1042/203248.htm" title="关于举办数字文献资源宣传推广系列活动的通知">
            <span>30</span><span>2026-11</span>
            关于举办数字文献资源宣传推广系列活动的通知
          </a>
        </li>
      </ul>
    ''';
    final articles = XcuNewsService.parseArticles(
      sampleHtml,
      'https://www.xcu.edu.cn/tztg.htm',
      source: '许昌学院官网',
      category: '通知通告',
    );
    expect(articles.length, 1);
    expect(articles.first.title, '关于举办数字文献资源宣传推广系列活动的通知');
    expect(articles.first.date, '2026-11-30');
    expect(articles.first.url, 'https://www.xcu.edu.cn/info/1042/203248.htm');
  });

  test('Custom schedule CRUD, week formatting, and Zhengfang merge preservation',
      () async {
    expect(CourseItem.formatWeeksLabel([1, 2, 3, 4, 5, 6]), '1-6周');
    expect(CourseItem.formatWeeksLabel([1, 3, 5, 7]), '1-7周(单)');
    expect(CourseItem.formatWeeksLabel([2, 4, 6, 8]), '2-8周(双)');
    expect(CourseItem.formatWeeksLabel([1, 4, 5, 6, 9]), '1,4-6,9周');

    final store = AppStore();
    await store.upsertCourse(
      const CourseItem(
        id: 'custom_1',
        name: '考研数学自习',
        teacher: '自习',
        location: '图书馆 402',
        weekday: 5,
        startSection: 7,
        endSection: 8,
        weeks: [1, 2, 3, 4],
        weeksRaw: '1-4周',
        isCustom: true,
        colorValue: 0xFFE8F5E9,
        note: '刷真题',
      ),
    );
    expect(store.courses.length, 1);
    expect(store.courses.first.isCustom, isTrue);

    // 正方课表同步时默认保留手动添加的自定义课程
    await store.saveSchedule(
      const ZhengfangScheduleResult(
        studentName: '测试同学',
        studentId: '2024001',
        semesterLabel: '2026-2027 第1学期',
        courses: [
          CourseItem(
            id: 'zf_0',
            name: '数据结构',
            teacher: '王老师',
            location: '弘毅楼 302',
            weekday: 1,
            startSection: 1,
            endSection: 2,
            weeks: [1, 2, 3, 4],
          ),
        ],
      ),
    );
    expect(store.courses.length, 2);
    expect(store.courses.any((c) => c.name == '考研数学自习'), isTrue);
    expect(store.courses.any((c) => c.name == '数据结构'), isTrue);

    // 导出分享 JSON 并导入为新课表
    final exported = store.exportActiveScheduleJson();
    final imported = await store.importScheduleFromJson(exported);
    expect(store.schedules.length, 2);
    expect(imported.courses.length, 2);

    await store.deleteCourse('custom_1');
    expect(store.courses.length, 1);
  });

  testWidgets('QingzhouCampusApp renders 4-tab shell cleanly', (tester) async {
    final store = AppStore();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStore>.value(
        value: store,
        child: const QingzhouCampusApp(),
      ),
    );
    expect(find.text('教务'), findsOneWidget);
    expect(find.text('学习通'), findsOneWidget);
    expect(find.text('快递/码'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });
}
