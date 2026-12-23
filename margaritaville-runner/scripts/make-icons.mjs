// Renders PNG icons from public/icons/icon.svg. Development only (uses Playwright).
import { createRequire } from 'node:module';
import { readFile, writeFile } from 'node:fs/promises';
const { chromium } = createRequire(import.meta.url)('playwright');
const root = new URL('../public/icons/', import.meta.url);
const svg = await readFile(new URL('icon.svg', root), 'utf8');
const square = svg.replace('rx="112" fill="#040805"', 'rx="0" fill="#040805"');
const browser = await chromium.launch();
async function render(file, size, markup, scale = 1) {
  const page = await browser.newPage({ viewport: { width: size, height: size }, deviceScaleFactor: 1 });
  const inner = Math.round(size * scale), pad = Math.round((size - inner) / 2);
  await page.setContent(`<style>html,body{margin:0;background:transparent}div{width:${size}px;height:${size}px;background:${scale < 1 ? '#040805' : 'transparent'};position:relative}svg{position:absolute;left:${pad}px;top:${pad}px;width:${inner}px;height:${inner}px}</style><div>${markup}</div>`);
  await writeFile(new URL(file, root), await page.screenshot({ type: 'png', omitBackground: true }));
  await page.close();
}
await render('icon-192.png', 192, svg);
await render('icon-512.png', 512, svg);
await render('icon-maskable-512.png', 512, square, 0.8);
await render('apple-touch-icon.png', 180, square);
await browser.close();
console.log('icons ready');
