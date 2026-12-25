// 스티커 굽기: node design/stickers/bake.mjs <fluentui-emoji 받은 폴더> <PNG 낼 폴더>
// 그림 원본: Microsoft Fluent Emoji 'Color' SVG (MIT, assets/stickers/FLUENT-LICENSE.txt) + doodles.json (직접 그림).
import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
const { chromium } = createRequire('/opt/node22/lib/node_modules/')('playwright');
const [fluent, out] = process.argv.slice(2);
const here = path.dirname(new URL(import.meta.url).pathname);
const list = JSON.parse(fs.readFileSync(path.join(here, 'fluent.json'), 'utf8'));
const doodles = JSON.parse(fs.readFileSync(path.join(here, 'doodles.json'), 'utf8'));
fs.mkdirSync(out, { recursive: true });
const SIZE = 640;
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: SIZE, height: SIZE } });
const shot = async (id, body) => {
  await page.setContent(`<style>*{margin:0}body{background:transparent}svg{display:block;width:${SIZE}px;height:${SIZE}px}</style>${body}`);
  await page.screenshot({ path: path.join(out, `${id}.png`), omitBackground: true });
};
for (const [id, name] of Object.entries(list)) {
  const dir = path.join(fluent, 'assets', name, 'Color');
  const f = fs.readdirSync(dir).find((x) => x.endsWith('.svg'));
  await shot(id, fs.readFileSync(path.join(dir, f), 'utf8'));
}
let seed = 1;
for (const [id, d] of Object.entries(doodles)) {
  if (id === '_') continue;
  seed += 7;
  const s = (d.s ?? []).map((p) => `<path d="${p}" fill="none" stroke="#fff" stroke-width="${d.w ?? 6.4}" stroke-linecap="round" stroke-linejoin="round"/>`);
  const f = (d.f ?? []).map((p) => `<path d="${p}" fill="#fff" stroke="#fff" stroke-width="2.4" stroke-linejoin="round"/>`);
  // 손 떨림(굽은 선) + 크레용 결(가장자리가 살짝 뜯김).
  await shot(id, `<svg viewBox="-4 -4 108 108"><defs><filter id="r" x="-10%" y="-10%" width="120%" height="120%">
    <feTurbulence type="fractalNoise" baseFrequency="0.018" numOctaves="2" seed="${seed}" result="a"/>
    <feDisplacementMap in="SourceGraphic" in2="a" scale="5" xChannelSelector="R" yChannelSelector="G" result="b"/>
    <feTurbulence type="fractalNoise" baseFrequency="0.32" numOctaves="2" seed="${seed + 3}" result="c"/>
    <feDisplacementMap in="b" in2="c" scale="1.7" xChannelSelector="R" yChannelSelector="G"/></filter></defs>
    <g filter="url(#r)">${s.join('')}${f.join('')}</g></svg>`);
}
await browser.close();
