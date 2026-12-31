#!/usr/bin/env node
// Собирает заплатки uBlock Origin (GPL-3.0, Raymond Hill) для движка рекламы: без них правила внутри плееров молчат.
// Так же их собирает Brave для своего браузера (brave-core-crx-packager, adBlockRustUtils.js).
//
//     git clone --depth 1 -b <версия> https://github.com/gorhill/uBlock.git <папка>
//     node Tools/shield_pack.mjs <папка>
//
// Кладёт AxrTubeFlutter/shield/patches.json. Телефоны забирают его сами вместе со списками.
import {readFileSync, writeFileSync, mkdirSync} from 'node:fs';
import {dirname, extname, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const home = resolve(process.argv[2] ?? '');
const out = join(dirname(fileURLToPath(import.meta.url)), '../AxrTubeFlutter/shield/patches.json');
const load = (path) => import(pathToFileURL(join(home, path)));
const kinds = {
  '.css': 'text/css', '.gif': 'image/gif', '.html': 'text/html', '.js': 'application/javascript', '.json': 'application/json',
  '.mp3': 'audio/mp3', '.mp4': 'video/mp4', '.png': 'image/png', '.txt': 'text/plain', '.xml': 'text/xml',
};
const list = (one) => one === undefined ? [] : [one].flat();

const {builtinScriptlets} = await load('src/js/resources/scriptlets.js');
const {default: files} = await load('src/js/redirect-resources.js');
const known = new Set(builtinScriptlets.map(({name}) => name));
const scripts = builtinScriptlets.map(({name, aliases, fn, dependencies}) => {
  const needs = list(dependencies).map((one) => typeof one === 'string' ? one : one.name);
  for (const one of needs) if (!known.has(one)) throw new Error(`${name}: нет части ${one}`);
  return {
    name, aliases: list(aliases), kind: {mime: 'application/javascript'},
    content: Buffer.from(fn.toString()).toString('base64'), dependencies: needs,
  };
});
// Пустышки, которым нужны параметры, движок не понимает; google-ima-dai Brave не берёт тоже.
const stubs = [...files].filter(([name, {params}]) => !params && name !== 'google-ima-dai.js').map(([name, {alias}]) => ({
  name, aliases: list(alias), kind: {mime: kinds[extname(name)] ?? 'application/octet-stream'},
  content: readFileSync(join(home, 'src/web_accessible_resources', name)).toString('base64'),
}));
if (scripts.length < 100 || stubs.length < 30) throw new Error(`подозрительно мало: ${scripts.length} и ${stubs.length}`);
mkdirSync(dirname(out), {recursive: true});
writeFileSync(out, JSON.stringify([...stubs, ...scripts]));
console.log(`заплаток ${scripts.length}, пустышек ${stubs.length}`);
