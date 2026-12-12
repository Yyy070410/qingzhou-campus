/**
 * 轻量域名/路径 CookieJar，手动跟踪 302 跳转并在每一跳保存 Set-Cookie，
 * 彻底解决默认 fetch/dio 跨子域重定向丢 Cookie 的问题。
 */
export class CookieJar {
  constructor() {
    /** @type {Map<string, {name:string, value:string, domain:string, path:string}>} */
    this.store = new Map();
  }

  clear() {
    this.store.clear();
  }

  /** 导入浏览器复制的 Cookie 字符串（如 "a=1; b=2"） */
  importHeaderString(cookieStr, domain) {
    const cleanDomain = domain.replace(/^\./, '').toLowerCase();
    for (const part of String(cookieStr || '').split(';')) {
      const idx = part.indexOf('=');
      if (idx <= 0) continue;
      const name = part.slice(0, idx).trim();
      const value = part.slice(idx + 1).trim();
      if (!name) continue;
      this.set(name, value, cleanDomain, '/');
    }
  }

  set(name, value, domain, path = '/') {
    const cleanDomain = domain.replace(/^\./, '').toLowerCase();
    const key = `${cleanDomain}|${path}|${name}`;
    if (value === '' || value === 'deleteMe') {
      this.store.delete(key);
    } else {
      this.store.set(key, { name, value, domain: cleanDomain, path });
    }
  }

  captureFromResponse(response, requestUrl) {
    const url = new URL(requestUrl);
    const reqHost = url.hostname.toLowerCase();
    const setCookies =
      typeof response.headers.getSetCookie === 'function'
        ? response.headers.getSetCookie()
        : [];

    for (const raw of setCookies) {
      const segments = raw.split(';').map((s) => s.trim());
      if (!segments.length) continue;
      const first = segments[0];
      const eq = first.indexOf('=');
      if (eq <= 0) continue;
      const name = first.slice(0, eq).trim();
      const value = first.slice(eq + 1).trim();
      let domain = reqHost;
      let path = '/';
      let maxAge = null;

      for (let i = 1; i < segments.length; i++) {
        const seg = segments[i];
        const eq2 = seg.indexOf('=');
        if (eq2 <= 0) continue;
        const k = seg.slice(0, eq2).trim().toLowerCase();
        const v = seg.slice(eq2 + 1).trim();
        if (k === 'domain' && v) domain = v.replace(/^\./, '').toLowerCase();
        if (k === 'path' && v) path = v;
        if (k === 'max-age') maxAge = Number(v);
      }

      if (maxAge !== null && maxAge <= 0) {
        this.store.delete(`${domain}|${path}|${name}`);
      } else {
        this.set(name, value, domain, path);
      }
    }
  }

  getHeaderForUrl(targetUrl) {
    const url = new URL(targetUrl);
    const host = url.hostname.toLowerCase();
    const reqPath = url.pathname || '/';
    // 同名 Cookie 以路径更长/域名更精确者优先
    const matched = [];
    for (const c of this.store.values()) {
      const domainMatch = host === c.domain || host.endsWith('.' + c.domain);
      const pathMatch = reqPath.startsWith(c.path);
      if (domainMatch && pathMatch) {
        matched.push(c);
      }
    }
    matched.sort((a, b) => a.domain.length - b.domain.length || a.path.length - b.path.length);
    const dedup = new Map();
    for (const c of matched) {
      dedup.set(c.name, c.value);
    }
    return Array.from(dedup.entries())
      .map(([k, v]) => `${k}=${v}`)
      .join('; ');
  }

  getCookieValue(name, domainSuffix = '') {
    const suffix = domainSuffix.replace(/^\./, '').toLowerCase();
    for (const c of this.store.values()) {
      if (c.name !== name) continue;
      if (!suffix || c.domain === suffix || c.domain.endsWith('.' + suffix)) {
        return c.value;
      }
    }
    return '';
  }

  exportAll() {
    return Array.from(this.store.values());
  }
}

export const DEFAULT_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

/**
 * 带 CookieJar 的 HTTP 请求，手动追踪 301/302/303/307/308 跳转，确保每跳 Cookie 完整落库
 */
export async function fetchWithJar(jar, url, options = {}) {
  const {
    method = 'GET',
    headers = {},
    body = undefined,
    maxRedirects = 8,
    followRedirects = true,
    timeoutMs = 20000,
  } = options;

  let currentUrl = url;
  let currentMethod = method;
  let currentBody = body;
  const trace = [];

  for (let hop = 0; hop <= maxRedirects; hop++) {
    const reqHeaders = {
      'User-Agent': DEFAULT_UA,
      ...headers,
    };
    const cookieHeader = jar.getHeaderForUrl(currentUrl);
    if (cookieHeader) {
      reqHeaders['Cookie'] = cookieHeader;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    let resp;
    try {
      resp = await fetch(currentUrl, {
        method: currentMethod,
        headers: reqHeaders,
        body: currentBody,
        redirect: 'manual',
        signal: controller.signal,
      });
    } finally {
      clearTimeout(timer);
    }

    jar.captureFromResponse(resp, currentUrl);
    const location = resp.headers.get('location');
    trace.push({
      hop,
      method: currentMethod,
      url: currentUrl,
      status: resp.status,
      location: location || null,
    });

    if (
      followRedirects &&
      location &&
      [301, 302, 303, 307, 308].includes(resp.status)
    ) {
      const nextUrl = new URL(location, currentUrl).toString();
      if ([301, 302, 303].includes(resp.status) && currentMethod === 'POST') {
        currentMethod = 'GET';
        currentBody = undefined;
        delete headers['Content-Type'];
        delete headers['content-type'];
      }
      currentUrl = nextUrl;
      continue;
    }

    return { response: resp, finalUrl: currentUrl, trace };
  }

  throw new Error(`重定向次数超过上限 (${maxRedirects})`);
}
