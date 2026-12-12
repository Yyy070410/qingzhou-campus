import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ZhengfangSession } from './zhengfang.mjs';
import { ChaoxingSession } from './chaoxing.mjs';
import {
  queryTaobaoCainiao,
  queryPddAll,
  queryJdIdentity,
  parsePickupSms,
  VERIFIED_PLATFORM_URLS,
} from './parcel.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT || 3456);

const zf = new ZhengfangSession();
const cx = new ChaoxingSession();

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 2 * 1024 * 1024) {
        reject(new Error('请求体过大'));
        req.destroy();
      }
    });
    req.on('end', () => {
      if (!raw.trim()) return resolve({});
      try {
        resolve(JSON.parse(raw));
      } catch {
        reject(new Error('JSON 格式错误'));
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, data) {
  const payload = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(payload);
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://127.0.0.1:${PORT}`);
    const p = url.pathname;

    // 静态资源
    if (req.method === 'GET' && (p === '/' || p === '/index.html')) {
      const html = fs.readFileSync(path.join(__dirname, 'public', 'index.html'), 'utf8');
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(html);
    }
    if (req.method === 'GET' && p === '/code128.js') {
      const js = fs.readFileSync(path.join(__dirname, 'public', 'code128.js'), 'utf8');
      res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
      return res.end(js);
    }

    // ---------- 1. 正方教务全套 API ----------
    if (req.method === 'POST' && p === '/api/zf/prepare') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, await zf.prepare(body.baseUrl));
    }
    if (req.method === 'GET' && p === '/api/zf/captcha') {
      return sendJson(res, 200, { ok: true, captchaDataUrl: await zf.fetchCaptchaDataUrl() });
    }
    if (req.method === 'POST' && p === '/api/zf/login') {
      const body = await readJsonBody(req);
      return sendJson(
        res,
        200,
        await zf.login({
          baseUrl: body.baseUrl,
          username: body.username || '',
          password: body.password || '',
          yzm: body.yzm || '',
        }),
      );
    }
    if (req.method === 'POST' && p === '/api/zf/login-cookie') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, await zf.loginWithCookie(body.baseUrl, body.cookie || ''));
    }
    if (req.method === 'POST' && p === '/api/zf/schedule') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await zf.fetchSchedule(body.xnm || '', body.xqm || '')) });
    }
    if (req.method === 'POST' && p === '/api/zf/grades') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await zf.fetchGrades(body.xnm ?? '', body.xqm ?? '')) });
    }
    if (req.method === 'POST' && p === '/api/zf/exams') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await zf.fetchExams(body.xnm ?? '', body.xqm ?? '')) });
    }
    if (req.method === 'GET' && p === '/api/zf/free-classroom/options') {
      return sendJson(res, 200, { ok: true, ...(await zf.fetchFreeClassroomOptions()) });
    }
    if (req.method === 'POST' && p === '/api/zf/free-classroom/query') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await zf.fetchFreeClassrooms(body)) });
    }
    if (req.method === 'GET' && p === '/api/zf/profile-news') {
      return sendJson(res, 200, { ok: true, ...(await zf.fetchProfileAndNews()) });
    }

    // ---------- 2. 超星学习通 API ----------
    if (req.method === 'POST' && p === '/api/cx/qr/init') {
      return sendJson(res, 200, { ok: true, ...(await cx.initQrLogin()) });
    }
    if (req.method === 'GET' && p === '/api/cx/qr/poll') {
      return sendJson(res, 200, await cx.pollQrStatus());
    }
    if (req.method === 'POST' && p === '/api/cx/login') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, await cx.loginWithPassword(body.phone || '', body.password || ''));
    }
    if (req.method === 'GET' && p === '/api/cx/homework') {
      return sendJson(res, 200, { ok: true, ...(await cx.fetchAllHomework()) });
    }
    if (req.method === 'GET' && p === '/api/cx/notices') {
      const limit = Number(url.searchParams.get('limit') || 50);
      return sendJson(res, 200, { ok: true, notices: await cx.fetchNotices(limit) });
    }

    // ---------- 3. 电商免跳转直出身份码 & 取件码 API ----------
    if (req.method === 'GET' && p === '/api/parcel/urls') {
      return sendJson(res, 200, { ok: true, platforms: VERIFIED_PLATFORM_URLS });
    }
    if (req.method === 'POST' && p === '/api/parcel/taobao') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await queryTaobaoCainiao(body.cookie || '')) });
    }
    if (req.method === 'POST' && p === '/api/parcel/pdd') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, { ok: true, ...(await queryPddAll(body.cookie || '')) });
    }
    if (req.method === 'POST' && p === '/api/parcel/jd') {
      const body = await readJsonBody(req);
      return sendJson(res, 200, await queryJdIdentity(body.cookie || ''));
    }
    if (req.method === 'POST' && p === '/api/parcel/sms') {
      const body = await readJsonBody(req);
      const parsed = parsePickupSms(body.text || '');
      return sendJson(res, 200, { ok: Boolean(parsed), parsed });
    }

    sendJson(res, 404, { ok: false, message: 'Not Found' });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      message: err instanceof Error ? err.message : String(err),
    });
  }
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`LOCAL_LAB_READY http://127.0.0.1:${PORT}`);
});
