import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.UI_PREVIEW_PORT || 3457);
const UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

function stripHtml(raw) {
  return String(raw || '')
    .replace(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&ldquo;|&rdquo;/g, '"')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseVsbArticles(html, baseUrl, source, category) {
  const results = [];
  const seen = new Set();
  const aReg = /<a([^>]*href=["']([^"']*info\/\d+\/\d+\.htm[^"']*)["'][^>]*)>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = aReg.exec(html)) !== null) {
    const attrs = m[1];
    const rawHref = m[2].trim();
    const innerHtml = m[3];
    let absUrl = rawHref;
    try {
      absUrl = new URL(rawHref, baseUrl).toString();
    } catch {
      continue;
    }
    if (seen.has(absUrl)) continue;

    const titleAttr = attrs.match(/title=["']([^"']+)["']/i)?.[1]?.trim() || '';
    const heading = innerHtml.match(
      /<(?:h[1-6]|p|div|span)[^>]*class=["'][^"']*(?:tit|title|bt|name)[^"']*["'][^>]*>([\s\S]*?)<\/(?:h[1-6]|p|div|span)>/i,
    )?.[1];
    let title = stripHtml(titleAttr || heading || innerHtml);

    const ctxPlain = stripHtml(`${innerHtml} ${html.slice(m.index + m[0].length, m.index + m[0].length + 260)}`);
    let date = '';
    const dFull = ctxPlain.match(/(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})/);
    const dYmDay = ctxPlain.match(/\b(\d{1,2})\s+(20\d{2})[-/.](\d{1,2})\b/);
    const dShort = ctxPlain.match(/(?:^|[\s\[])(0?[1-9]|1[0-2])[.-](0?[1-9]|[12]\d|3[01])(?:$|[\s\]])/);
    if (dFull) {
      date = `${dFull[1]}-${dFull[2].padStart(2, '0')}-${dFull[3].padStart(2, '0')}`;
    } else if (dYmDay) {
      date = `${dYmDay[2]}-${dYmDay[3].padStart(2, '0')}-${dYmDay[1].padStart(2, '0')}`;
    } else if (dShort) {
      date = `${dShort[1].padStart(2, '0')}-${dShort[2].padStart(2, '0')}`;
    }

    title = title
      .replace(/^\[\d{1,2}[-/.]\d{1,2}\]\s*/, '')
      .replace(/^\d{1,2}\s+20\d{2}[-/.]\d{1,2}\s+/, '')
      .replace(/^20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}\s+/, '')
      .replace(/^\d{2}\.\d{2}\s+/, '')
      .trim();
    if (title.length > 68 && !titleAttr) {
      const cut = title.search(/\s+(?:为深入|各位|根据|为了|一、|特邀专家)/);
      if (cut > 8) title = title.slice(0, cut).trim();
    }
    if (title.length < 4 || /^(点击查看|查看详情|更多|English|大学章程)$/i.test(title)) {
      continue;
    }
    seen.add(absUrl);
    results.push({ title, date, url: absUrl, source, category });
  }
  return results;
}

async function fetchXcuNews(channel, collegeUrl, collegeName) {
  const schoolMap = {
    schoolNotice: { url: 'https://www.xcu.edu.cn/tztg.htm', cat: '通知通告' },
    schoolNews: { url: 'https://www.xcu.edu.cn/xwdt/xyyw.htm', cat: '校园要闻' },
    schoolAcademic: { url: 'https://www.xcu.edu.cn/xsyg.htm', cat: '学术预告' },
  };
  if (schoolMap[channel]) {
    const target = schoolMap[channel];
    const r = await fetch(target.url, { headers: { 'User-Agent': UA } });
    const html = await r.text();
    return parseVsbArticles(html, r.url, '许昌学院官网', target.cat);
  }

  // 二级学院官网（校验仅允许 xcu.edu.cn 域名）
  const u = new URL(collegeUrl || 'https://xxgcxy.xcu.edu.cn/');
  if (!u.hostname.endsWith('.xcu.edu.cn')) {
    throw new Error('仅允许查询许昌学院校内官网域名');
  }
  const r = await fetch(u.toString(), { headers: { 'User-Agent': UA } });
  const html = await r.text();
  const merged = [];
  const seen = new Set();

  let noticeSubUrl = '';
  for (const m of html.matchAll(/<a[^>]+href=["']([^"']+\.htm)["'][^>]*>([\s\S]*?)<\/a>/gi)) {
    const href = m[1].trim();
    const txt = stripHtml(m[2]);
    if (href.includes('/info/')) continue;
    if (txt.includes('通知公告') || txt.includes('通知通告') || href.toLowerCase().includes('tzgg')) {
      try {
        noticeSubUrl = new URL(href, r.url).toString();
        break;
      } catch {}
    }
  }
  if (noticeSubUrl) {
    try {
      const sr = await fetch(noticeSubUrl, { headers: { 'User-Agent': UA } });
      const sHtml = await sr.text();
      for (const it of parseVsbArticles(sHtml, sr.url, collegeName || u.hostname, '学院通知')) {
        if (!seen.has(it.url)) {
          seen.add(it.url);
          merged.push(it);
        }
      }
    } catch {}
  }
  for (const it of parseVsbArticles(html, r.url, collegeName || u.hostname, '学院动态')) {
    if (!seen.has(it.url)) {
      seen.add(it.url);
      merged.push(it);
    }
  }
  return merged;
}

const server = http.createServer(async (req, res) => {
  const fullUrl = new URL(req.url || '/', `http://127.0.0.1:${PORT}`);
  const urlPath = fullUrl.pathname;

  if (urlPath === '/' || urlPath === '/index.html') {
    const html = fs.readFileSync(path.join(__dirname, 'index.html'));
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(html);
    return;
  }
  if (urlPath === '/code128.js') {
    const js = fs.readFileSync(path.join(__dirname, '..', 'lab-web', 'public', 'code128.js'));
    res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
    res.end(js);
    return;
  }
  if (urlPath === '/api/xcu-news') {
    try {
      const channel = fullUrl.searchParams.get('channel') || 'college';
      const collegeUrl = fullUrl.searchParams.get('collegeUrl') || 'https://xxgcxy.xcu.edu.cn/';
      const collegeName = fullUrl.searchParams.get('collegeName') || '信息工程学院';
      const items = await fetchXcuNews(channel, collegeUrl, collegeName);
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: true, items }));
    } catch (e) {
      res.writeHead(500, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: false, message: e.message }));
    }
    return;
  }
  res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end('Not Found');
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`UI_PREVIEW_READY http://127.0.0.1:${PORT}`);
});
