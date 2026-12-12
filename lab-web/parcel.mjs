import crypto from 'node:crypto';
import { CookieJar, fetchWithJar } from './cookie_jar.mjs';

const MOBILE_UA =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) ' +
  'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';

/** 递归提取对象里可能的身份码字符串 */
function extractIdentityCode(value, depth = 0) {
  if (!value || depth > 6) return '';
  if (typeof value === 'string') {
    const s = value.trim();
    if (s.startsWith('{') || s.startsWith('[')) {
      try {
        return extractIdentityCode(JSON.parse(s), depth + 1);
      } catch {
        return '';
      }
    }
    return '';
  }
  if (Array.isArray(value)) {
    for (const item of value) {
      const hit = extractIdentityCode(item, depth + 1);
      if (hit) return hit;
    }
    return '';
  }
  if (typeof value === 'object') {
    const directKeys = [
      'identityCode',
      'identity_code',
      'identification_code',
      'identityCodeValue',
      'realNameIdentityCode',
      'realnameIdentityCode',
      'barCode',
      'barcode',
      'qrCode',
      'qrcode',
    ];
    for (const k of directKeys) {
      const v = value[k];
      if (typeof v === 'string') {
        const s = v.trim();
        if (
          s.length >= 4 &&
          s.length <= 512 &&
          !s.startsWith('{') &&
          !s.startsWith('[') &&
          !['null', 'undefined', 'true', 'false'].includes(s.toLowerCase())
        ) {
          return s;
        }
      }
    }
    for (const nest of ['model', 'data', 'result', 'identity', 'identityCodeInfo', 'body', 'value']) {
      if (value[nest]) {
        const hit = extractIdentityCode(value[nest], depth + 1);
        if (hit) return hit;
      }
    }
  }
  return '';
}

/** 淘宝 / 菜鸟 MTOP 签名请求（自动续期 _m_h5_tk 令牌） */
async function callCainiaoMtop(jar, api, dataObj) {
  const gateway = `https://h5api.m.taobao.com/h5/${api.toLowerCase()}/1.0/`;
  const dataJson = JSON.stringify(dataObj);
  let lastRet = '';

  for (let attempt = 0; attempt < 3; attempt++) {
    const rawTk = jar.getCookieValue('_m_h5_tk', 'taobao.com');
    const token = rawTk ? rawTk.split('_')[0] : '';
    const t = String(Date.now());
    const sign = crypto
      .createHash('md5')
      .update(`${token}&${t}&12574478&${dataJson}`)
      .digest('hex');

    const params = new URLSearchParams({
      jsv: '2.7.4',
      appKey: '12574478',
      t,
      sign,
      api,
      v: '1.0',
      type: 'originaljson',
      dataType: 'json',
      data: dataJson,
    });

    const { response } = await fetchWithJar(jar, `${gateway}?${params.toString()}`, {
      headers: {
        'User-Agent': MOBILE_UA,
        Referer: 'https://h5.m.taobao.com/',
        Accept: 'application/json',
      },
    });
    const text = await response.text();
    let json = {};
    try {
      json = JSON.parse(text);
    } catch {
      throw new Error(`MTOP 返回非 JSON: ${text.slice(0, 140)}`);
    }

    const ret = Array.isArray(json.ret) ? String(json.ret[0] || '') : '';
    if (ret.startsWith('SUCCESS')) {
      return json;
    }
    lastRet = ret || text.slice(0, 120);
    const upper = lastRet.toUpperCase();
    const canRetry = ['TOKEN_EMPTY', 'TOKEN_EXPIRED', 'TOKEN_EXOIRED', 'ILLEGAL_ACCESS'].some((k) =>
      upper.includes(k),
    );
    if (!canRetry) break;
  }

  throw new Error(`淘宝/菜鸟 MTOP 失败: ${lastRet}`);
}

/** 1. 淘宝 & 菜鸟：免跳转直接拉取「菜鸟身份码 + 淘宝身份码 + 待取包裹取件码」 */
export async function queryTaobaoCainiao(cookieString) {
  const jar = new CookieJar();
  jar.importHeaderString(cookieString, 'taobao.com');

  const result = {
    cainiaoCode: null,
    cainiaoTtlSec: null,
    cainiaoError: null,
    taobaoCode: null,
    taobaoTtlSec: null,
    taobaoError: null,
    packages: [],
    packagesError: null,
  };

  // A. 菜鸟身份码（GUOGUO V2）
  try {
    const resp = await callCainiaoMtop(jar, 'mtop.cainiao.nbpickup.identitycode.get', {
      appName: 'GUOGUO',
      verifyVersion: 'V2',
    });
    const code = extractIdentityCode(resp.data);
    const model = resp.data?.data?.model || resp.data?.model || {};
    const ttl = Number(model.expireTime);
    if (code) {
      result.cainiaoCode = code;
      result.cainiaoTtlSec = Number.isFinite(ttl) && ttl > 0 ? ttl : 600;
    } else {
      result.cainiaoError = '菜鸟接口未返回有效码值（可能需实名认证或登录态不足）';
    }
  } catch (e) {
    result.cainiaoError = e.message;
  }

  // B. 淘宝身份码（兜底/双码展示）
  try {
    const resp = await callCainiaoMtop(jar, 'mtop.cainiao.pickup.identity.getIdentityMessage', {});
    const code = extractIdentityCode(resp.data);
    if (code) {
      result.taobaoCode = code;
      result.taobaoTtlSec = 300;
    } else {
      result.taobaoError = '淘宝身份码接口未返回有效码值';
    }
  } catch (e) {
    result.taobaoError = e.message;
  }

  // C. 待取包裹列表
  try {
    const pkgResp = await callCainiaoMtop(
      jar,
      'mtop.cainiao.lpc.packageservice.queryPdsPackageDataList',
      {
        pageSize: 50,
        currentPage: 1,
        needTemporality: false,
        needDynInfo: "{'needFindTemporality':true,'needAppointment':true}",
      },
    );
    const outer = pkgResp.data || {};
    const body = outer.data || outer;
    const list = Array.isArray(body.packages) ? body.packages : [];
    result.packages = list.map((pkg) => {
      const station = pkg.packageStation || {};
      const feature = pkg.feature || {};
      const firstItem = Array.isArray(pkg.packageItem) ? pkg.packageItem[0] || {} : {};
      const code =
        station.authCode ||
        station.auth_code ||
        station.showPickupCode ||
        station.pickUpCode ||
        station.pickupCode ||
        feature.stationOrderPickUpCode ||
        '';
      return {
        mailNo: pkg.mailNo || pkg.mail_no || '',
        company:
          pkg.cpName ||
          pkg.cpInfo?.cpName ||
          pkg.logisticsCompany?.name ||
          pkg.cpCode ||
          '',
        title: feature.recommendPackageTitle || firstItem.itemTitle || '淘宝/菜鸟包裹',
        station: station.pointName || station.stationName || station.name || '',
        pickupCode: String(code || ''),
        status: pkg.statusDesc || pkg.status || '',
      };
    });
  } catch (e) {
    result.packagesError = e.message;
  }

  return result;
}

/** 拼多多通用 JSON 请求 */
async function callPddApi(jar, accessToken, apiPath, bodyObj, referer) {
  const headers = {
    'User-Agent': MOBILE_UA,
    Referer: referer || 'https://m.pinduoduo.net/mdkd/package?pr_page_from=scheme',
    'Content-Type': 'application/json;charset=UTF-8',
    Accept: 'application/json',
  };
  if (accessToken) headers['AccessToken'] = accessToken;

  const { response } = await fetchWithJar(jar, `https://api.pinduoduo.com${apiPath}`, {
    method: 'POST',
    headers,
    body: JSON.stringify(bodyObj),
  });
  const text = await response.text();
  let json = {};
  try {
    json = JSON.parse(text);
  } catch {
    throw new Error(`拼多多返回非 JSON: ${text.slice(0, 140)}`);
  }
  if (json.error_code && String(json.error_code) !== '0' && String(json.error_code) !== '1000000') {
    throw new Error(`拼多多接口错误 (${json.error_code}): ${json.error_msg || '登录失效或触发风控'}`);
  }
  return json;
}

/** 2. 拼多多：免跳转直接拉取「拼多多官方身份码 + 驿站待取包裹」 */
export async function queryPddAll(cookieOrToken) {
  const jar = new CookieJar();
  const trimmed = String(cookieOrToken || '').trim();
  let accessToken = '';
  if (trimmed.includes('=')) {
    jar.importHeaderString(trimmed, 'pinduoduo.net');
    jar.importHeaderString(trimmed, 'pinduoduo.com');
    accessToken = jar.getCookieValue('PDDAccessToken');
  } else {
    accessToken = trimmed;
  }

  const out = {
    identityCode: null,
    ttlSec: null,
    mobile: '',
    identityError: null,
    packages: [],
    packagesError: null,
  };

  // A. 拼多多身份码
  try {
    const idJson = await callPddApi(
      jar,
      accessToken,
      '/api/express_trackbox/generate_identification_code',
      { entry_source: 'APP' },
      'https://m.pinduoduo.net/mdkd/package?pr_page_from=scheme&tab=ID_CODE',
    );
    const body = idJson.result || {};
    const code = String(body.identification_code || '').trim();
    if (code) {
      out.identityCode = code;
      const ms = Number(body.expire_mills);
      out.ttlSec = Number.isFinite(ms) && ms > 0 ? Math.round(ms / 1000) : 300;
      const mInfo = body.mobile_info || {};
      out.mobile = String(
        mInfo.mobile_desc || mInfo.mobile || mInfo.mobile_info_desc || body.mobile_info_desc || '',
      );
    } else {
      out.identityError = '拼多多未返回身份码（可能需先在拼多多 App 完成一次身份码开启或验证）';
    }
  } catch (e) {
    out.identityError = e.message;
  }

  // B. 拼多多待取包裹
  try {
    const pkgJson = await callPddApi(
      jar,
      accessToken,
      '/api/express_trackbox/station/package',
      {
        entry_source: '9',
        dynamic_qrcode: false,
        install_token: '',
        dp_source: '',
        redirect_app: false,
      },
      'https://m.pinduoduo.net/mdkd/package?pr_page_from=scheme',
    );
    const groups = pkgJson.result?.combine_list || [];
    for (const g of groups) {
      const station = g.company_name || g.station_name || '多多驿站';
      const list = g.combine_track_list || g.list || [];
      for (const item of list) {
        out.packages.push({
          mailNo: item.tracking_number || item.mail_no || '',
          company: item.shipping_name || item.shipping_company_name || item.shipping?.name || '',
          station,
          pickupCode: String(item.pick_code || ''),
          status: item.status_desc || (item.pick_code ? '待取件' : '运输中'),
        });
      }
    }
  } catch (e) {
    out.packagesError = e.message;
  }

  return out;
}

/** 3. 京东：直连 lop-proxy.jd.com/generateIdentityCode 拉取京东身份码 */
export async function queryJdIdentity(cookieString) {
  const jar = new CookieJar();
  jar.importHeaderString(cookieString, 'jd.com');

  const { response } = await fetchWithJar(
    jar,
    'https://lop-proxy.jd.com/generateIdentityCode',
    {
      method: 'POST',
      headers: {
        'User-Agent': MOBILE_UA,
        Origin: 'https://convenient-h5.jd.com',
        Referer: 'https://convenient-h5.jd.com/identityCode?channel=xueshengjirukou',
        'Content-Type': 'application/json;charset=UTF-8',
        Accept: 'application/json',
      },
      body: JSON.stringify([{ channel: 'xueshengjirukou' }]),
    },
  );
  const text = await response.text();
  let json = {};
  try {
    json = JSON.parse(text);
  } catch {
    throw new Error(`京东接口返回非 JSON (HTTP ${response.status}): ${text.slice(0, 140)}`);
  }

  const code = extractIdentityCode(json);
  if (code) {
    return { ok: true, identityCode: code, ttlSec: 1200, raw: json };
  }
  return {
    ok: false,
    message:
      json.errorMessage ||
      json.msg ||
      '京东接口未直接返回码值（部分京东接口需要浏览器签名参数；在 Flutter App 内会直接无感内嵌 convenient-h5.jd.com/identityCode 展示原生条形码）',
    raw: json,
  };
}

/** 通用快递短信解析器 */
export function parsePickupSms(rawText) {
  const text = String(rawText || '').trim();
  if (!text) return null;
  const explicit = text.match(
    /(?:取件码|取货码|提货码|验证码|凭码|凭)[：:\s为是]*([A-Za-z0-9]{1,4}(?:-[A-Za-z0-9]{1,5}){1,3}|[A-Za-z0-9]{4,10})/,
  );
  const shelf = text.match(/\b([A-Za-z0-9]{1,3}-[0-9]{1,4}-[0-9]{1,5})\b/);
  const code = explicit?.[1] || shelf?.[1];
  if (!code) return null;

  let platform = '快递';
  if (text.includes('菜鸟')) platform = '菜鸟驿站';
  else if (text.includes('拼多多') || text.includes('多多买菜')) platform = '拼多多';
  else if (text.includes('京东')) platform = '京东';
  else if (text.includes('淘宝') || text.includes('天猫')) platform = '淘宝';
  else if (text.includes('顺丰') || text.includes('丰巢')) platform = '顺丰/丰巢';

  const station =
    text.match(/(?:到达|已到|至|到|位于)([^\s，。,.!！]{2,18}(?:驿站|快递柜|菜鸟|自提点|超市|丰巢))/)?.[1] ||
    text.match(/【([^】]{2,14})】/)?.[1] ||
    platform;

  return { code, station, platform };
}

export const VERIFIED_PLATFORM_URLS = {
  taobao: {
    name: '淘宝 / 菜鸟',
    login: 'https://login.m.taobao.com/login.htm',
    identityH5:
      'https://pages-fast.m.taobao.com/wow/z/uniapp/1011717/last-mile-fe/end-collect-platform/identity-code',
    parcelsH5:
      'https://pages-fast.m.taobao.com/wow/z/uniapp/1100333/last-mile-fe/m-end-school-tab/home',
  },
  jd: {
    name: '京东',
    login:
      'https://plogin.m.jd.com/login/login?appid=300&returnurl=https%3A%2F%2Fhome.m.jd.com%2FmyJd%2Fhome.action',
    identityH5: 'https://convenient-h5.jd.com/identityCode?channel=xueshengjirukou',
    parcelsH5: 'https://logistics-mrd.jd.com/v3/search',
  },
  pdd: {
    name: '拼多多',
    login:
      'https://m.pinduoduo.net/login.html?from=https%3A%2F%2Fm.pinduoduo.net%2Fmdkd%2Fpackage%3Ftab%3DID_CODE',
    identityH5: 'https://m.pinduoduo.net/mdkd/package?tab=ID_CODE',
    parcelsH5: 'https://m.pinduoduo.net/mdkd/package?tab=PACKAGE',
  },
};
