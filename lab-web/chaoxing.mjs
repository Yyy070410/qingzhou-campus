import crypto from 'node:crypto';
import { CookieJar, fetchWithJar } from './cookie_jar.mjs';

const AES_KEY = Buffer.from('u2oh6Vu^HWe4_AES', 'utf8');

export function chaoxingAesEncrypt(plainText) {
  const cipher = crypto.createCipheriv('aes-128-cbc', AES_KEY, AES_KEY);
  const enc = Buffer.concat([cipher.update(plainText, 'utf8'), cipher.final()]);
  return enc.toString('base64');
}

function stripTags(raw) {
  return String(raw || '')
    .replace(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/\s+/g, ' ')
    .trim();
}

function hiddenValue(html, id) {
  const m1 = html.match(new RegExp(`id="${id}"[^>]*value="([^"]*)"`, 'i'));
  if (m1) return m1[1];
  const m2 = html.match(new RegExp(`value="([^"]*)"[^>]*id="${id}"`, 'i'));
  return m2 ? m2[1] : '';
}

function nearestDate(mdHm) {
  const m = String(mdHm || '').match(/(\d{1,2})-(\d{1,2})\s+(\d{1,2}):(\d{2})/);
  if (!m) return null;
  const now = new Date();
  const mo = Number(m[1]) - 1;
  const d = Number(m[2]);
  const hh = Number(m[3]);
  const mm = Number(m[4]);
  let best = null;
  let bestDiff = Infinity;
  for (const y of [now.getFullYear() - 1, now.getFullYear(), now.getFullYear() + 1]) {
    const cand = new Date(y, mo, d, hh, mm);
    if (cand.getMonth() !== mo || cand.getDate() !== d) continue;
    const diff = Math.abs(cand.getTime() - now.getTime());
    if (diff < bestDiff) {
      bestDiff = diff;
      best = cand;
    }
  }
  return best;
}

const DONE_MARKS = ['已完成', '已提交', '待批阅', '已批阅', '已批改'];
const isPending = (status) => !DONE_MARKS.some((m) => String(status || '').includes(m));

export class ChaoxingSession {
  constructor() {
    this.jar = new CookieJar();
    this.loggedIn = false;
    this.qrUuid = '';
    this.qrEnc = '';
    this.profile = null;
    this._baseHtml = '';
  }

  /** 方式 1：获取学习通 App 扫码登录二维码（官方 /createqr + /getauthstatus/v2） */
  async initQrLogin() {
    this.jar.clear();
    const { response } = await fetchWithJar(
      this.jar,
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com',
    );
    const html = await response.text();
    this.qrUuid = hiddenValue(html, 'uuid');
    this.qrEnc = hiddenValue(html, 'enc');
    if (!this.qrUuid || !this.qrEnc) {
      throw new Error('未能从学习通登录页提取扫码 uuid/enc');
    }

    const qrResp = await fetchWithJar(
      this.jar,
      `https://passport2.chaoxing.com/createqr?uuid=${encodeURIComponent(this.qrUuid)}&fid=-1`,
      { headers: { Referer: 'https://passport2.chaoxing.com/login' } },
    );
    const buf = Buffer.from(await qrResp.response.arrayBuffer());
    const ct = qrResp.response.headers.get('content-type') || 'image/png';
    return {
      uuid: this.qrUuid,
      qrDataUrl: `data:${ct};base64,${buf.toString('base64')}`,
    };
  }

  /** 轮询扫码状态 */
  async pollQrStatus() {
    if (!this.qrUuid || !this.qrEnc) {
      return { ok: false, state: 'not_initialized', message: '请先生成二维码' };
    }
    const body = new URLSearchParams({
      enc: this.qrEnc,
      uuid: this.qrUuid,
      doubleFactorLogin: '0',
      forbidotherlogin: '0',
    }).toString();

    const { response } = await fetchWithJar(
      this.jar,
      'https://passport2.chaoxing.com/getauthstatus/v2',
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          Origin: 'https://passport2.chaoxing.com',
          Referer: 'https://passport2.chaoxing.com/login',
          'X-Requested-With': 'XMLHttpRequest',
        },
        body,
      },
    );
    const text = await response.text();
    let json = {};
    try {
      json = JSON.parse(text);
    } catch {
      return { ok: false, state: 'error', message: text.slice(0, 120) };
    }

    if (json.status === true) {
      this.loggedIn = true;
      this.profile = await this.fetchProfile();
      return { ok: true, state: 'confirmed', message: '扫码登录成功', profile: this.profile };
    }
    const type = String(json.type || '');
    if (type === '4') {
      return { ok: false, state: 'scanned', message: `已扫码（${json.nickname || ''}），请在手机上点击确认登录` };
    }
    if (type === '2') {
      return { ok: false, state: 'expired', message: '二维码已过期，请刷新二维码' };
    }
    return { ok: false, state: 'waiting', message: json.mes || '等待手机学习通扫码...' };
  }

  /** 方式 2：手机号 + 密码直连登录（修复 refer 编码与 CookieJar） */
  async loginWithPassword(phone, password) {
    this.jar.clear();
    // 先访问登录页获取初始会话 Cookie
    await fetchWithJar(
      this.jar,
      'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com',
    );
    // 注意：refer 在学习通协议里保持原样单次编码，用手动拼接防止 URLSearchParams 二次编码
    const form = [
      'fid=-1',
      `uname=${encodeURIComponent(chaoxingAesEncrypt(phone.trim()))}`,
      `password=${encodeURIComponent(chaoxingAesEncrypt(password))}`,
      'refer=https%3A%2F%2Fi.chaoxing.com',
      't=true',
      'forbidotherlogin=0',
      'validate=',
      'doubleFactorLogin=0',
      'independentId=0',
      'independentNameId=0',
    ].join('&');

    const { response, trace } = await fetchWithJar(
      this.jar,
      'https://passport2.chaoxing.com/fanyalogin',
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          Origin: 'https://passport2.chaoxing.com',
          Referer: 'https://passport2.chaoxing.com/login',
          'X-Requested-With': 'XMLHttpRequest',
        },
        body: form,
      },
    );
    const text = await response.text();
    let json = {};
    try {
      json = JSON.parse(text);
    } catch {
      return { ok: false, message: `学习通返回异常: ${text.slice(0, 120)}`, trace };
    }
    if (json.status === true) {
      this.loggedIn = true;
      this.profile = await this.fetchProfile();
      return { ok: true, message: '登录成功', profile: this.profile, trace };
    }
    return {
      ok: false,
      message: json.msg2 || '账号密码错误或触发验证码（推荐直接用左侧学习通扫码登录）',
      trace,
    };
  }

  async fetchProfile() {
    const { response, finalUrl } = await fetchWithJar(this.jar, 'https://i.chaoxing.com/base');
    const html = await response.text();
    if (finalUrl.includes('passport2.chaoxing.com/login')) {
      throw new Error('学习通未登录或会话已失效');
    }
    this._baseHtml = html;
    const name =
      (html.match(/aria-label="账号：([^"<]{1,20})"/) ||
        html.match(/账号：([^<\s]{1,20})/))?.[1]?.trim() || '学习通用户';
    const school = html.match(/id="siteName"[^>]*title="([^"]+)"/)?.[1]?.trim() || '';
    const uid = html.match(/var uid =\s*'?(\d+)'?/)?.[1] || '';
    const fid =
      (html.match(/"fid"\s*:\s*"?(\d+)"?/) || html.match(/var fid = '(\d+)'/))?.[1] || '427';
    return { name, school, uid, fid };
  }

  async fetchCourses() {
    if (!this._baseHtml) await this.fetchProfile();
    const fid =
      (this._baseHtml.match(/"fid"\s*:\s*"?(\d+)"?/) ||
        this._baseHtml.match(/var fid = '(\d+)'/))?.[1] || '427';
    const url =
      `https://mooc2-ans.chaoxing.com/mooc2-ans/visit/courselistdata` +
      `?courseType=1&courseFid=${fid}&courseTeacherid=0&courseOrderBy=0`;
    const { response } = await fetchWithJar(this.jar, url);
    const html = await response.text();

    const courses = [];
    const seen = new Set();
    const reg = /stucoursemiddle\?courseid=(\d+)&clazzid=(\d+)&cpi=(\d+)/g;
    let m;
    while ((m = reg.exec(html)) !== null) {
      const [_, courseId, clazzId, cpi] = m;
      const key = `${courseId}-${clazzId}-${cpi}`;
      if (seen.has(key)) continue;
      seen.add(key);
      const seg = html.slice(m.index + m[0].length, m.index + m[0].length + 2500);
      const name = stripTags(seg.match(/course-name[^>]*title="([^"]+)"/)?.[1] || '未命名课程');
      const teacher = stripTags(
        seg.match(/<p class="line2 color3"[^>]*title="([^"]+)"/)?.[1] || '',
      );
      courses.push({ name, teacher, courseId, clazzId, cpi });
    }
    return courses;
  }

  async fetchAllHomework() {
    const courses = await this.fetchCourses();
    const items = [];
    const now = Date.now();

    for (const c of courses) {
      try {
        const midUrl =
          `https://mooc1.chaoxing.com/visit/stucoursemiddle` +
          `?courseid=${c.courseId}&clazzid=${c.clazzId}&cpi=${c.cpi}&ismooc2=1&v=2`;
        const midResp = await fetchWithJar(this.jar, midUrl);
        const midHtml = await midResp.response.text();
        const workEnc = hiddenValue(midHtml, 'workEnc');
        const openc = hiddenValue(midHtml, 'openc');
        const pageEnc = hiddenValue(midHtml, 'enc');
        if (!workEnc) continue;

        const listUrl =
          `https://mooc1.chaoxing.com/mooc2/work/list` +
          `?courseId=${c.courseId}&classId=${c.clazzId}&cpi=${c.cpi}&ut=s` +
          `&openc=${encodeURIComponent(openc)}&enc=${encodeURIComponent(workEnc)}` +
          `&t=${Date.now()}&stuenc=${encodeURIComponent(pageEnc)}&isdisplaytable=2`;
        const listResp = await fetchWithJar(this.jar, listUrl);
        const listHtml = await listResp.response.text();

        const itemReg =
          /<li onclick="goTask\(this\);" data="([^"]+)"[\s\S]*?<p class="overHidden2 fl">([^<]+)<\/p>[\s\S]*?<p class="status fl">([^<]*)<\/p>/g;
        let hm;
        while ((hm = itemReg.exec(listHtml)) !== null) {
          const url = decodeURIComponent(hm[1] || '');
          const title = stripTags(hm[2]);
          const status = stripTags(hm[3]) || '未知';
          const pending = isPending(status);
          let deadlineText = null;
          let deadlineIso = null;
          let score = null;

          if (pending && url.startsWith('http')) {
            try {
              const dResp = await fetchWithJar(this.jar, url);
              const dText = stripTags(await dResp.response.text());
              const tm = dText.match(
                /作答时间[:：]\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})\s*至\s*(\d{1,2}-\d{1,2}\s+\d{1,2}:\d{2})/,
              );
              if (tm) {
                deadlineText = tm[2];
                const dt = nearestDate(deadlineText);
                if (dt) deadlineIso = dt.toISOString();
              }
              const sm =
                dText.match(/智能分析\s*(\d+(?:\.\d+)?)\s*分/) ||
                dText.match(/(?:得分|总评|成绩|批阅)[:：]?\s*(\d+(?:\.\d+)?)\s*分/);
              if (sm) score = sm[1];
            } catch {}
          }

          items.push({
            courseName: c.name,
            title,
            status,
            pending,
            url,
            deadlineText,
            deadlineIso,
            score,
          });
        }
      } catch {}
    }

    items.sort((a, b) => {
      if (a.pending !== b.pending) return a.pending ? -1 : 1;
      const ta = a.deadlineIso ? Date.parse(a.deadlineIso) : null;
      const tb = b.deadlineIso ? Date.parse(b.deadlineIso) : null;
      if (ta === null && tb === null) return a.courseName.localeCompare(b.courseName);
      if (ta === null) return 1;
      if (tb === null) return -1;
      const pa = ta < now;
      const pb = tb < now;
      if (pa !== pb) return pa ? 1 : -1;
      return ta - tb;
    });

    return { coursesCount: courses.length, items };
  }

  async fetchNotices(limit = 50) {
    const out = [];
    let lastId = '';
    for (let page = 0; page < 4; page++) {
      const body = new URLSearchParams({
        type: '0',
        notice_type: '0',
        lastValue: lastId,
        sort: '0',
        folderUUID: '',
        kw: '',
        startTime: '',
        endTime: '',
        gKw: '',
        gName: '',
        year: '',
        tag: '',
        fidsCode: '',
        filterSenderPuids: '',
        filterTags: '',
      }).toString();

      const { response } = await fetchWithJar(
        this.jar,
        'https://notice.chaoxing.com/pc/notice/getNoticeList',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
          body,
        },
      );
      const j = JSON.parse(await response.text());
      if (!j.status) throw new Error(j.msg || '获取通知失败');
      const notices = j.notices || {};
      const list = notices.list || [];
      for (const it of list) {
        out.push({
          id: String(it.idCode || it.id || Math.random()),
          title: stripTags(it.title || '无标题通知'),
          content: stripTags(it.content || ''),
          sender: String(it.createrName || it.senderName || ''),
          sendTime: String(it.sendTime || it.completeTime || ''),
          isRead: String(it.isread ?? '1') !== '0',
        });
      }
      lastId = notices.lastGetId || '';
      if (!list.length || notices.lastPage || out.length >= limit) break;
    }
    return out.slice(0, limit);
  }
}
