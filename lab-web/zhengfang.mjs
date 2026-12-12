import crypto from 'node:crypto';
import { CookieJar, fetchWithJar } from './cookie_jar.mjs';

export const DEFAULT_XCU_URL = 'https://jwglxt.xcu.edu.cn/jwglxt/';

export function normalizeJwxtUrl(raw) {
  const trimmed = String(raw || '').trim();
  if (!trimmed) return DEFAULT_XCU_URL;
  const withScheme = /^https?:\/\//i.test(trimmed) ? trimmed : `https://${trimmed}`;
  const u = new URL(withScheme);
  let p = u.pathname;
  for (const m of ['/xtgl/', '/kbcx/', '/cjcx/', '/kwgl/', '/cdjy/']) {
    const idx = p.indexOf(m);
    if (idx >= 0) {
      p = p.slice(0, idx + 1);
      break;
    }
  }
  if (!p.endsWith('/')) p += '/';
  return `${u.origin}${p}`;
}

export function encryptZhengfangPassword(password, modulusB64, exponentB64) {
  const toBase64Url = (b64) =>
    Buffer.from(b64, 'base64')
      .toString('base64')
      .replace(/\+/g, '-')
      .replace(/\//g, '_')
      .replace(/=+$/g, '');

  const pubKey = crypto.createPublicKey({
    key: {
      kty: 'RSA',
      n: toBase64Url(modulusB64),
      e: toBase64Url(exponentB64),
    },
    format: 'jwk',
  });

  const encrypted = crypto.publicEncrypt(
    {
      key: pubKey,
      padding: crypto.constants.RSA_PKCS1_PADDING,
    },
    Buffer.from(password, 'utf8'),
  );
  return encrypted.toString('base64');
}

export function parseSectionRange(raw) {
  const nums = (String(raw || '').match(/\d+/g) || []).map(Number);
  if (!nums.length) return { start: 1, end: 2 };
  const start = Math.max(1, Math.min(12, nums[0]));
  const end = Math.max(start, Math.min(12, nums[nums.length - 1]));
  return { start, end };
}

export function parseWeeks(raw) {
  const cleaned = String(raw || '').replace(/周|\s/g, '');
  if (!cleaned) return Array.from({ length: 16 }, (_, i) => i + 1);
  const set = new Set();
  for (const part of cleaned.split(',')) {
    if (!part) continue;
    const isOdd = part.includes('单');
    const isEven = part.includes('双');
    const m = part.match(/(\d+)-(\d+)/);
    if (m) {
      const s = Number(m[1]);
      const e = Number(m[2]);
      for (let w = s; w <= e && w <= 30; w++) {
        if (w < 1) continue;
        if (isOdd && w % 2 === 0) continue;
        if (isEven && w % 2 !== 0) continue;
        set.add(w);
      }
    } else {
      const single = part.match(/\d+/);
      if (single) {
        const w = Number(single[0]);
        if (w >= 1 && w <= 30) set.add(w);
      }
    }
  }
  return Array.from(set).sort((a, b) => a - b);
}

export function parseKbList(payload) {
  const kbList = Array.isArray(payload?.kbList) ? payload.kbList : [];
  const xsxx = payload?.xsxx || {};
  const semesterLabel =
    xsxx.XNMC && xsxx.XQMMC ? `${xsxx.XNMC} 第${xsxx.XQMMC}学期` : '';
  const courses = kbList
    .map((e, idx) => {
      const name = String(e.kcmc || '').trim();
      if (!name) return null;
      const { start, end } = parseSectionRange(e.jc || e.jcs);
      const weeks = parseWeeks(e.zcd);
      return {
        id: `zf_${idx}`,
        name,
        teacher: String(e.xm || '').trim(),
        location: String(e.cdmc || e.xqmc || '').trim(),
        weekday: Math.max(1, Math.min(7, Number(e.xqj) || 1)),
        startSection: start,
        endSection: end,
        weeks,
        weeksRaw: String(e.zcd || ''),
        jcRaw: String(e.jc || e.jcs || ''),
      };
    })
    .filter(Boolean);
  return {
    studentName: String(xsxx.XM || '').trim(),
    studentId: String(xsxx.XH || '').trim(),
    semesterLabel,
    courses,
  };
}

function parseSelectFromHtml(html, id) {
  const m = html.match(new RegExp(`<select[^>]*id="${id}"[^>]*>([\\s\\S]*?)</select>`, 'i'));
  if (!m) return { options: [], selected: '' };
  const options = [];
  let selected = '';
  for (const om of m[1].matchAll(/<option([^>]*)>([\s\S]*?)<\/option>/gi)) {
    const attrs = om[1];
    const label = om[2].replace(/<[^>]+>/g, '').trim();
    const vm = attrs.match(/value="([^"]*)"/i);
    const value = vm ? vm[1].trim() : '';
    if (!label) continue;
    options.push({ label, value });
    if (/selected/i.test(attrs)) selected = value;
  }
  if (!selected && options.length) selected = options[0].value;
  return { options, selected };
}

export class ZhengfangSession {
  constructor() {
    this.jar = new CookieJar();
    this.baseUrl = DEFAULT_XCU_URL;
    this.csrftoken = '';
    this.needCaptcha = false;
    this.loggedIn = false;
    this.studentName = '';
  }

  async prepare(rawUrl) {
    this.baseUrl = normalizeJwxtUrl(rawUrl || this.baseUrl);
    this.jar.clear();
    const loginUrl = `${this.baseUrl}xtgl/login_slogin.html`;
    const { response, finalUrl, trace } = await fetchWithJar(this.jar, loginUrl);
    const html = await response.text();
    const csrfMatch =
      html.match(/id="csrftoken"[^>]*value="([^"]+)"/i) ||
      html.match(/name="csrftoken"[^>]*value="([^"]+)"/i);
    this.csrftoken = csrfMatch ? csrfMatch[1] : '';
    this.needCaptcha =
      /id="yzmDiv"[^>]*style="[^"]*display\s*:\s*block/i.test(html) ||
      (/id="yzm"/i.test(html) && !/id="yzmDiv"[^>]*display\s*:\s*none/i.test(html));

    let captchaDataUrl = null;
    if (this.needCaptcha) {
      captchaDataUrl = await this.fetchCaptchaDataUrl();
    }
    return {
      ok: response.status === 200 && Boolean(this.csrftoken),
      baseUrl: this.baseUrl,
      finalUrl,
      hasCsrf: Boolean(this.csrftoken),
      needCaptcha: this.needCaptcha,
      captchaDataUrl,
      trace,
    };
  }

  async fetchCaptchaDataUrl() {
    const capUrl = `${this.baseUrl}kaptcha?time=${Date.now()}`;
    const { response } = await fetchWithJar(this.jar, capUrl, {
      headers: { Referer: `${this.baseUrl}xtgl/login_slogin.html` },
    });
    const buf = Buffer.from(await response.arrayBuffer());
    const ct = response.headers.get('content-type') || 'image/jpeg';
    return `data:${ct};base64,${buf.toString('base64')}`;
  }

  async login({ baseUrl, username, password, yzm = '' }) {
    const norm = normalizeJwxtUrl(baseUrl || this.baseUrl);
    if (!this.csrftoken || norm !== this.baseUrl) {
      await this.prepare(norm);
    }
    const origin = new URL(this.baseUrl).origin;
    const loginUrl = `${this.baseUrl}xtgl/login_slogin.html`;

    const pkRes = await fetchWithJar(
      this.jar,
      `${this.baseUrl}xtgl/login_getPublicKey.html?time=${Date.now()}`,
      { headers: { Referer: loginUrl, 'X-Requested-With': 'XMLHttpRequest' } },
    );
    const pkJson = JSON.parse(await pkRes.response.text());
    if (!pkJson.modulus || !pkJson.exponent) {
      throw new Error('获取正方 RSA 公钥失败');
    }

    const enMm = encryptZhengfangPassword(password, pkJson.modulus, pkJson.exponent);
    const bodyParts = [
      `csrftoken=${encodeURIComponent(this.csrftoken)}`,
      'language=zh_CN',
      'ydType=',
      `yhm=${encodeURIComponent(username.trim())}`,
      `mm=${encodeURIComponent(enMm)}`,
      `mm=${encodeURIComponent(enMm)}`,
    ];
    if (yzm.trim()) bodyParts.push(`yzm=${encodeURIComponent(yzm.trim())}`);

    const postRes = await fetchWithJar(this.jar, loginUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        Origin: origin,
        Referer: loginUrl,
      },
      body: bodyParts.join('&'),
      followRedirects: true,
    });
    const html = await postRes.response.text();

    if (postRes.finalUrl.includes('login_slogin')) {
      const tipsMatch = html.match(/id="tips"[^>]*>([\s\S]*?)<\/p>/i);
      const tips = tipsMatch
        ? tipsMatch[1].replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim()
        : '登录未通过（请检查学号密码或验证码）';
      const newCsrf = html.match(/id="csrftoken"[^>]*value="([^"]+)"/i);
      if (newCsrf) this.csrftoken = newCsrf[1];
      const showCaptcha = /id="yzm"/i.test(html);
      let captchaDataUrl = null;
      if (showCaptcha) {
        this.needCaptcha = true;
        captchaDataUrl = await this.fetchCaptchaDataUrl();
      }
      return {
        ok: false,
        message: tips,
        needCaptcha: showCaptcha,
        captchaDataUrl,
        trace: postRes.trace,
      };
    }

    this.loggedIn = true;
    const semesters = await this.fetchSemesters();
    return {
      ok: true,
      message: '正方教务登录成功',
      finalUrl: postRes.finalUrl,
      semesters,
      trace: postRes.trace,
    };
  }

  async loginWithCookie(baseUrl, cookieHeader) {
    this.baseUrl = normalizeJwxtUrl(baseUrl || this.baseUrl);
    this.jar.clear();
    const host = new URL(this.baseUrl).hostname;
    this.jar.importHeaderString(cookieHeader, host);
    const semesters = await this.fetchSemesters();
    if (!semesters.verified) {
      return { ok: false, message: 'Cookie 无效或已过期，未能访问课表页面' };
    }
    this.loggedIn = true;
    return { ok: true, message: 'Cookie 校验通过', semesters };
  }

  async fetchSemesters() {
    const idxUrl = `${this.baseUrl}kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default`;
    const { response, finalUrl } = await fetchWithJar(this.jar, idxUrl);
    const html = await response.text();
    const verified =
      response.status === 200 &&
      !finalUrl.includes('login_slogin') &&
      /id="xnm"/i.test(html);
    const xnm = parseSelectFromHtml(html, 'xnm');
    const xqm = parseSelectFromHtml(html, 'xqm');
    xnm.options = xnm.options.filter((o) => o.value !== '');
    xqm.options = xqm.options.filter((o) => o.value !== '');
    return { verified, xnm, xqm };
  }

  async _postJson(path, refererPath, formObj) {
    const origin = new URL(this.baseUrl).origin;
    const body = new URLSearchParams(formObj).toString();
    const { response, finalUrl, trace } = await fetchWithJar(
      this.jar,
      `${this.baseUrl}${path}`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          Origin: origin,
          Referer: `${this.baseUrl}${refererPath}`,
          'X-Requested-With': 'XMLHttpRequest',
        },
        body,
      },
    );
    const text = await response.text();
    if (response.status === 901 || finalUrl.includes('login_slogin')) {
      throw new Error('正方会话已过期，请重新登录');
    }
    try {
      return { json: JSON.parse(text), trace };
    } catch {
      throw new Error(`教务返回非 JSON (HTTP ${response.status}): ${text.slice(0, 160)}`);
    }
  }

  /** 1. 课表查询 */
  async fetchSchedule(xnm, xqm) {
    const { json, trace } = await this._postJson(
      'kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151',
      'kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default',
      { xnm, xqm, kzlx: 'ck', xsdm: '', kclbdm: '' },
    );
    const parsed = parseKbList(json);
    if (parsed.studentName) this.studentName = parsed.studentName;
    return { ...parsed, rawCount: Array.isArray(json.kbList) ? json.kbList.length : 0, trace };
  }

  /** 2. 成绩查询 + 自动加权 GPA 与学分统计（xnm/xqm 为空字符串时查全部学期） */
  async fetchGrades(xnm = '', xqm = '') {
    const { json, trace } = await this._postJson(
      'cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005',
      'cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default',
      {
        xnm,
        xqm,
        _search: 'false',
        nd: String(Date.now()),
        'queryModel.showCount': '200',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        time: '0',
      },
    );
    const rawItems = Array.isArray(json.items) ? json.items : [];
    let totalCredit = 0;
    let gpaCreditSum = 0;
    let weightedGpaSum = 0;
    let failedCount = 0;

    const grades = rawItems.map((it) => {
      const credit = parseFloat(it.xf) || 0;
      const gpa = it.jd !== undefined && it.jd !== '' ? parseFloat(it.jd) : null;
      const score = String(it.cj ?? it.bfzcj ?? '').trim();
      const scoreNum = parseFloat(score);
      const isFailed =
        (Number.isFinite(scoreNum) && scoreNum < 60) ||
        score.includes('不及格') ||
        score.includes('缺考') ||
        (gpa !== null && gpa === 0 && credit > 0);
      if (isFailed) failedCount++;
      totalCredit += credit;
      if (gpa !== null && Number.isFinite(gpa) && credit > 0) {
        gpaCreditSum += credit;
        weightedGpaSum += gpa * credit;
      }
      return {
        courseName: String(it.kcmc || '').trim(),
        credit: String(it.xf ?? ''),
        score,
        gpa: it.jd !== undefined ? String(it.jd) : '',
        courseType: String(it.kcxzmc || it.kclbmc || '').trim(),
        examNature: String(it.ksxz || '').trim(),
        term: `${it.xnmmc || it.xnm || ''} 第${it.xqmmc || ''}学期`.trim(),
        teacher: String(it.jsxname || it.jsxm || '').trim(),
        college: String(it.kkbmmc || it.jgmc || '').trim(),
        isFailed,
      };
    });

    const avgGpa = gpaCreditSum > 0 ? (weightedGpaSum / gpaCreditSum).toFixed(3) : '—';
    return {
      summary: {
        count: grades.length,
        totalCredit: Number(totalCredit.toFixed(1)),
        avgGpa,
        failedCount,
      },
      grades,
      trace,
    };
  }

  /** 3. 考试安排查询 + 开考倒计时 */
  async fetchExams(xnm = '', xqm = '') {
    const { json, trace } = await this._postJson(
      'kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105',
      'kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105&layout=default',
      {
        xnm,
        xqm,
        ksmcdmb_id: '',
        kch: '',
        kc: '',
        ksrq: '',
        kkbm_id: '',
        _search: 'false',
        nd: String(Date.now()),
        'queryModel.showCount': '100',
        'queryModel.currentPage': '1',
        'queryModel.sortName': '',
        'queryModel.sortOrder': 'asc',
        time: '0',
      },
    );
    const rawItems = Array.isArray(json.items) ? json.items : [];
    const now = Date.now();
    const exams = rawItems.map((it) => {
      const timeStr = String(it.kssj || '').trim();
      let daysLeft = null;
      const dm = timeStr.match(/(\d{4}-\d{2}-\d{2})/);
      if (dm) {
        const dt = Date.parse(`${dm[1]}T00:00:00+08:00`);
        if (Number.isFinite(dt)) {
          daysLeft = Math.ceil((dt - now) / 86400000);
        }
      }
      return {
        courseName: String(it.kcmc || '').trim(),
        time: timeStr,
        room: String(it.cdmc || '').trim(),
        seat: String(it.zwh || '').trim(),
        campus: String(it.xqmc || it.cdxqmc || '').trim(),
        examName: String(it.ksmc || '').trim(),
        credit: String(it.xf || '').trim(),
        daysLeft,
      };
    });
    return { exams, trace };
  }

  /** 4. 空闲教室筛选选项（校区 + 教学楼） */
  async fetchFreeClassroomOptions() {
    const { response, finalUrl } = await fetchWithJar(
      this.jar,
      `${this.baseUrl}cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default`,
    );
    if (finalUrl.includes('login_slogin')) {
      throw new Error('正方会话已过期，请重新登录');
    }
    const html = await response.text();
    return {
      campuses: parseSelectFromHtml(html, 'xqh_id'),
      buildings: parseSelectFromHtml(html, 'lh'),
      types: parseSelectFromHtml(html, 'cdlb_id'),
    };
  }

  /** 5. 空闲教室查询（按周次/星期/节次区间计算正方位掩码） */
  async fetchFreeClassrooms({ xnm, xqm, xqh_id = '', lh = '', week = 1, weekday = 1, startSec = 1, endSec = 2 }) {
    const w = Math.max(1, Math.min(25, Number(week) || 1));
    const wd = Math.max(1, Math.min(7, Number(weekday) || 1));
    const s1 = Math.max(1, Math.min(12, Number(startSec) || 1));
    const s2 = Math.max(s1, Math.min(12, Number(endSec) || s1));
    const zcdMask = 1 << (w - 1);
    let jcdMask = 0;
    for (let s = s1; s <= s2; s++) {
      jcdMask |= 1 << (s - 1);
    }

    const { json, trace } = await this._postJson(
      'cdjy/cdjy_cxKxcdlb.html?doType=query&gnmkdm=N2155',
      'cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default',
      {
        fwzt: 'cx',
        xqh_id,
        xnm,
        xqm,
        cdlb_id: '',
        cdejlb_id: '',
        qszws: '',
        jszws: '',
        cdmc: '',
        lh,
        jyfs: '0',
        cdjylx: '',
        sfbhkc: '',
        zcd: String(zcdMask),
        xqj: String(wd),
        jcd: String(jcdMask),
        _search: 'false',
        nd: String(Date.now()),
        'queryModel.showCount': '60',
        'queryModel.currentPage': '1',
        'queryModel.sortName': 'cdbh',
        'queryModel.sortOrder': 'asc',
        time: '0',
      },
    );
    const items = Array.isArray(json.items) ? json.items : [];
    const rooms = items.map((it) => ({
      name: String(it.cdmc || it.cdbh || '').trim(),
      seats: String(it.zws || '').trim(),
      type: String(it.cdlbmc || '').trim(),
      building: String(it.jxlmc || '').trim(),
      campus: String(it.xqmc || '').trim(),
    }));
    return { rooms, total: json.totalResult ?? rooms.length, trace };
  }

  /** 6. 教务系统个人学籍与公告通知 */
  async fetchProfileAndNews() {
    const out = { profile: {}, news: [] };
    try {
      const pRes = await fetchWithJar(
        this.jar,
        `${this.baseUrl}xsxxxggl/xsgrxxwh_cxXsgrxx.html?gnmkdm=N100801&layout=default`,
      );
      const html = await pRes.response.text();
      const pick = (label) => {
        const m = html.match(
          new RegExp(`${label}[：:]*</label>[\\s\\S]{0,160}?<p[^>]*>([\\s\\S]*?)</p>`, 'i'),
        );
        return m ? m[1].replace(/<[^>]+>/g, '').trim() : '';
      };
      out.profile = {
        name: pick('姓名') || this.studentName,
        studentId: pick('学号'),
        college: pick('学院名称') || pick('院系'),
        major: pick('专业名称') || pick('专业'),
        className: pick('班级名称') || pick('班级'),
        grade: pick('年级'),
      };
    } catch {}

    try {
      const nRes = await fetchWithJar(
        this.jar,
        `${this.baseUrl}xtgl/index_cxNews.html?localeKey=zh_CN&gnmkdm=index`,
        { headers: { 'X-Requested-With': 'XMLHttpRequest' } },
      );
      const html = await nRes.response.text();
      for (const m of html.matchAll(/<a[^>]*>([\s\S]*?)<\/a>[\s\S]{0,120}?(\d{4}-\d{2}-\d{2})/gi)) {
        const title = m[1].replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
        if (title && title.length > 2) {
          out.news.push({ title, date: m[2] });
        }
      }
    } catch {}
    return out;
  }
}
