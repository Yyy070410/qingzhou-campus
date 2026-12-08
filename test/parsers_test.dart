import 'package:flutter_test/flutter_test.dart';
import 'package:qingzhou_campus/providers/app_state_provider.dart';
import 'package:qingzhou_campus/providers/parcel_provider.dart';
import 'package:qingzhou_campus/services/chaoxing_service.dart';
import 'package:qingzhou_campus/services/zhengfang_service.dart';

void main() {
  test('ZhengfangService parses weeks correctly', () {
    expect(ZhengfangService.parseWeeks('1-4周'), [1, 2, 3, 4]);
    expect(ZhengfangService.parseWeeks('1-7周(单)'), [1, 3, 5, 7]);
    expect(ZhengfangService.parseWeeks('2-8周(双),10周'), [2, 4, 6, 8, 10]);
  });

  test('ZhengfangService parses sections and kbList payload', () {
    final sec = ZhengfangService.parseSectionRange('9-11节');
    expect(sec.start, 9);
    expect(sec.end, 11);

    final parsed = ZhengfangService.parseKbListPayload({
      'xsxx': {'XNMC': '2026-2027', 'XQMMC': '1'},
      'kbList': [
        {
          'kcmc': '高等数学',
          'xm': '张老师',
          'cdmc': '教A-101',
          'xqj': '1',
          'jc': '1-2节',
          'zcd': '1-16周',
        },
      ],
    });
    expect(parsed.courses.length, 1);
    expect(parsed.courses.first.name, '高等数学');
    expect(parsed.courses.first.weekday, 1);
    expect(parsed.courses.first.startSection, 1);
    expect(parsed.courses.first.endSection, 2);
    expect(parsed.courses.first.weeks.length, 16);
  });

  test('AppStateProvider normalizes Zhengfang login URL to root', () {
    expect(
      AppStateProvider.normalizeJwxtUrl(
        'https://jwglxt.xcu.edu.cn/jwglxt/xtgl/login_slogin.html',
      ),
      'https://jwglxt.xcu.edu.cn/jwglxt/',
    );
  });

  test('ParcelProvider extracts pickup code from SMS', () {
    final res = ParcelProvider.parsePickupSms(
      '【菜鸟驿站】您的包裹已到达许昌学院南区驿站，请凭取件码12-3-4567领取。',
    );
    expect(res, isNotNull);
    expect(res!.code, '12-3-4567');
    expect(res.platform, '菜鸟驿站');
  });

  test('ChaoxingService AES encrypts non-empty base64', () {
    final enc = ChaoxingService.aesEncrypt('13800138000');
    expect(enc.isNotEmpty, true);
  });
}
