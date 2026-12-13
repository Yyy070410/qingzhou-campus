import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:qingzhou_campus/core/cookie_jar.dart';
import 'package:qingzhou_campus/core/crypto_utils.dart';
import 'package:qingzhou_campus/main.dart';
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
