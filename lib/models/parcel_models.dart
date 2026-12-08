/// 支持的电商与驿站平台
enum ExpressPlatform {
  taobao,
  jd,
  pinduoduo,
  cainiao,
}

/// 平台打开方式：应用内 WebView 或 唤起官方 App
enum ParcelOpenMode {
  inAppWeb,
  nativeApp,
}

/// 各平台身份码、待取包裹与 DeepLink 配置
class ExpressPlatformConfig {
  final ExpressPlatform platform;
  final String id;
  final String name;
  final String monogram;
  final int colorValue;
  final String identityHint;
  final String loginUrl;
  final String identityWebUrl;
  final String pendingWebUrl;
  final List<String> identityDeepLinks;
  final List<String> pendingDeepLinks;
  final String cookieCheckUrl;
  final List<String> authCookieKeywords;

  const ExpressPlatformConfig({
    required this.platform,
    required this.id,
    required this.name,
    required this.monogram,
    required this.colorValue,
    required this.identityHint,
    required this.loginUrl,
    required this.identityWebUrl,
    required this.pendingWebUrl,
    required this.identityDeepLinks,
    required this.pendingDeepLinks,
    required this.cookieCheckUrl,
    required this.authCookieKeywords,
  });

  static const List<ExpressPlatformConfig> all = [
    ExpressPlatformConfig(
      platform: ExpressPlatform.taobao,
      id: 'taobao',
      name: '淘宝',
      monogram: '淘',
      colorValue: 0xFFFF5000,
      identityHint: '淘宝 / 菜鸟驿站身份码',
      loginUrl: 'https://login.m.taobao.com/login.htm',
      identityWebUrl:
          'https://pages-fast.m.taobao.com/wow/z/uniapp/1011717/last-mile-fe/end-collect-platform/identity-code?x-ssr=true',
      pendingWebUrl:
          'https://pages-fast.m.taobao.com/wow/z/uniapp/1100333/last-mile-fe/m-end-school-tab/home',
      identityDeepLinks: [
        'taobao://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1011717%2Flast-mile-fe%2Fend-collect-platform%2Fidentity-code%3Fx-ssr%3Dtrue',
        'tbopen://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1011717%2Flast-mile-fe%2Fend-collect-platform%2Fidentity-code%3Fx-ssr%3Dtrue',
      ],
      pendingDeepLinks: [
        'taobao://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1100333%2Flast-mile-fe%2Fm-end-school-tab%2Fhome',
        'tbopen://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1100333%2Flast-mile-fe%2Fm-end-school-tab%2Fhome',
      ],
      cookieCheckUrl: 'https://m.taobao.com/',
      authCookieKeywords: ['_tb_token_', 'cookie2', 'unb', 'sgcookie'],
    ),
    ExpressPlatformConfig(
      platform: ExpressPlatform.jd,
      id: 'jd',
      name: '京东',
      monogram: '京',
      colorValue: 0xFFE1251B,
      identityHint: '京东快递身份码 / 待收货物流',
      loginUrl: 'https://plogin.m.jd.com/login/login',
      identityWebUrl:
          'https://wqs.jd.com/order/orderlist_merge.shtml?tab=waitReceive',
      pendingWebUrl:
          'https://wqs.jd.com/order/orderlist_merge.shtml?tab=waitReceive',
      identityDeepLinks: [
        'openapp.jdmobile://virtual?params=%7B%22category%22%3A%22jump%22%2C%22des%22%3A%22orderlist%22%7D',
        'openjd://virtual?params=%7B%22category%22%3A%22jump%22%2C%22des%22%3A%22orderlist%22%7D',
      ],
      pendingDeepLinks: [
        'openapp.jdmobile://virtual?params=%7B%22category%22%3A%22jump%22%2C%22des%22%3A%22orderlist%22%7D',
        'openjd://virtual?params=%7B%22category%22%3A%22jump%22%2C%22des%22%3A%22orderlist%22%7D',
      ],
      cookieCheckUrl: 'https://m.jd.com/',
      authCookieKeywords: ['pt_key', 'pt_pin'],
    ),
    ExpressPlatformConfig(
      platform: ExpressPlatform.pinduoduo,
      id: 'pinduoduo',
      name: '拼多多',
      monogram: '拼',
      colorValue: 0xFFE22E1F,
      identityHint: '多多驿站 / 买菜取件身份码',
      loginUrl: 'https://mobile.yangkeduo.com/login.html',
      identityWebUrl:
          'https://m.pinduoduo.net/mdkd/package?entry_source=18&extra_params=from_wx_jump%3D1&p_channel=0',
      pendingWebUrl:
          'https://m.pinduoduo.net/mdkd/package?entry_source=18&extra_params=from_wx_jump%3D1&p_channel=0',
      identityDeepLinks: [
        'pinduoduo://com.xunmeng.pinduoduo/mdkd/package?tab=ID_CODE&entry_source=11&refer_page_name=login&refer_page_sn=10169',
        'pinduoduo://com.xunmeng.pinduoduo/mdkd/package?tab=ID_CODE&entry_source=11',
        'pinduoduo://com.xunmeng.pinduoduo/mdkd/package',
      ],
      pendingDeepLinks: [
        'pinduoduo://com.xunmeng.pinduoduo/mdkd/package',
        'pinduoduo://yangkeduo.com/personal.html',
      ],
      cookieCheckUrl: 'https://mobile.yangkeduo.com/',
      authCookieKeywords: ['PDDAccessToken', 'pdd_user_id'],
    ),
    ExpressPlatformConfig(
      platform: ExpressPlatform.cainiao,
      id: 'cainiao',
      name: '菜鸟驿站',
      monogram: '菜',
      colorValue: 0xFF1F7AFF,
      identityHint: '菜鸟出库身份码（优先唤起菜鸟）',
      loginUrl:
          'https://market.m.taobao.com/app/cn-yz/multi-activity/authCode.html?bizEntry=ALIPAY_GUOGUO',
      identityWebUrl:
          'https://market.m.taobao.com/app/cn-yz/multi-activity/authCode.html?bizEntry=ALIPAY_GUOGUO',
      pendingWebUrl:
          'https://pages-fast.m.taobao.com/wow/z/uniapp/1100333/last-mile-fe/m-end-school-tab/home',
      identityDeepLinks: [
        'cainiao://desktop/station_code',
        'alipays://platformapi/startapp?appId=60000146',
      ],
      pendingDeepLinks: [
        'cainiao://desktop/station_code',
        'alipays://platformapi/startapp?appId=60000146',
      ],
      cookieCheckUrl: 'https://m.taobao.com/',
      authCookieKeywords: ['_tb_token_', 'cookie2'],
    ),
  ];
}

/// 本地取件码记录
class LocalPickupRecord {
  final String id;
  final String code;
  final String station;
  final String platformLabel;
  final String note;
  final bool pickedUp;
  final DateTime createdAt;

  const LocalPickupRecord({
    required this.id,
    required this.code,
    required this.station,
    required this.platformLabel,
    this.note = '',
    this.pickedUp = false,
    required this.createdAt,
  });

  LocalPickupRecord copyWith({bool? pickedUp}) => LocalPickupRecord(
        id: id,
        code: code,
        station: station,
        platformLabel: platformLabel,
        note: note,
        pickedUp: pickedUp ?? this.pickedUp,
        createdAt: createdAt,
      );

  factory LocalPickupRecord.fromJson(Map<String, dynamic> json) =>
      LocalPickupRecord(
        id: (json['id'] ?? '').toString(),
        code: (json['code'] ?? '').toString(),
        station: (json['station'] ?? '').toString(),
        platformLabel: (json['platformLabel'] ?? '其他').toString(),
        note: (json['note'] ?? '').toString(),
        pickedUp: json['pickedUp'] == true,
        createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'station': station,
        'platformLabel': platformLabel,
        'note': note,
        'pickedUp': pickedUp,
        'createdAt': createdAt.toIso8601String(),
      };
}
