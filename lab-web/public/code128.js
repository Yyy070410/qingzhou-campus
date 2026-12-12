/**
 * 标准 ISO/IEC 15417 CODE128-B 高清 SVG 条形码渲染器（零外部依赖，驿站扫码枪可直接识别）
 */
(function (global) {
  'use strict';

  // CODE128 全部 107 个符号的条空宽度编码（0..106，其中 104=START_B, 106=STOP）
  const PATTERNS = [
    '212222','222122','222221','121223','121322','131222','122213','122312','132212','221213',
    '221312','231212','112232','122132','122231','113222','123122','123221','223211','221132',
    '221231','213212','223112','312131','311222','321122','321221','312212','322112','322211',
    '212123','212321','232121','111323','131123','131321','112313','132113','132311','211313',
    '231113','231311','112133','112331','132131','113123','113321','133121','313121','211331',
    '231131','213113','213311','213131','311123','311321','331121','312113','312311','332111',
    '314111','221411','431111','111224','111422','121124','121421','141122','141221','112214',
    '112412','122114','122411','142112','142211','241211','221114','413111','241112','134111',
    '111242','121142','121241','114212','124112','124211','411212','421112','421211','212141',
    '214121','412121','111143','111341','131141','114113','114311','411113','411311','113141',
    '114131','311141','411131','211412','211214','211232','2331112'
  ];

  function encodeCode128B(text) {
    const str = String(text || '').trim();
    if (!str) return null;
    const codes = [104]; // START_B
    let checksum = 104;
    for (let i = 0; i < str.length; i++) {
      const ch = str.charCodeAt(i);
      if (ch < 32 || ch > 126) return null;
      const val = ch - 32;
      codes.push(val);
      checksum += val * (i + 1);
    }
    codes.push(checksum % 103);
    codes.push(106); // STOP
    return codes;
  }

  function renderCode128Svg(text, height = 84) {
    const codes = encodeCode128B(text);
    if (!codes) return '';
    const quiet = 10;
    let x = quiet;
    const rects = [];
    for (const c of codes) {
      const pat = PATTERNS[c];
      for (let i = 0; i < pat.length; i++) {
        const w = Number(pat[i]);
        if (i % 2 === 0) {
          rects.push(`<rect x="${x}" y="6" width="${w}" height="${height}" fill="#000"/>`);
        }
        x += w;
      }
    }
    const totalW = x + quiet;
    const totalH = height + 12;
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${totalW} ${totalH}" style="width:100%;max-width:340px;height:auto;background:#fff;border-radius:8px;display:block;margin:0 auto;">` +
      `<rect width="${totalW}" height="${totalH}" fill="#fff"/>` +
      rects.join('') +
      `</svg>`;
  }

  global.renderCode128Svg = renderCode128Svg;
})(globalThis);
