#!/usr/bin/env node
// Starts a project:  node docs/method/starter/new.mjs <folder> --name "Night Garden" --about "One line." [--kind web|flutter]
//   [--id night-garden] [--site night-garden.dingodigital.app | --site none] [--app-id com.dingo.nightgarden] [--colour '#1b1130']
// Files that are already there are kept. START.md says what comes next.
import fs from 'node:fs';
import path from 'node:path';
import {parseArgs} from 'node:util';
const here = import.meta.dirname, stop = m => { console.error(m); process.exit(1); };
const {values: v, positionals: [dir]} = parseArgs({allowPositionals: true, options: Object.fromEntries(['name', 'about', 'kind', 'id', 'site', 'app-id', 'colour'].map(k => [k, {type: 'string'}]))});
if (!dir || !v.name || !v.about) stop('Needs a folder, --name and --about.');
const kind = v.kind ?? 'web'; if (!['web', 'flutter'].includes(kind)) stop('--kind is web or flutter.');
for (const k of ['name', 'about']) if (/[<>"\\$`\n{}]/.test(v[k])) stop(`--${k}: leave out < > " \\ $ \` { }`);
if (v.name.length > 30) stop('--name: 30 characters at most, as in the stores.');
const id = v.id ?? v.name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
if (!/^[a-z][a-z0-9-]{0,48}[a-z0-9]$/.test(id)) stop(`"${id}" won't do as an id: small letters, digits and dashes, starting with a letter. Give --id.`);
const appId = v['app-id'] ?? 'com.dingo.' + id.replace(/-/g, ''), pkg = appId.split('.').pop(), org = appId.split('.').slice(0, -1).join('.');
if (!/^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*){2,}$/.test(appId)) stop('--app-id: like com.dingo.nightgarden, small letters and digits.');
if (/^(new|class|switch|default|native|public|private|static|void|this|super|import|package|interface|enum|test|flutter|dart|int|do|if|for|try|case|else|while|return|final|null|true|false|in|is|var|with|late|assert|break|catch|const|continue|extends|finally|rethrow|throw)$/.test(pkg)) stop(`"${pkg}" is a reserved word for apps. Give --app-id.`);
const colour = (v.colour ?? '#20242c').toLowerCase(); if (!/^#[0-9a-f]{6}$/.test(colour)) stop('--colour: like #1b1130.');
const site = v.site === 'none' ? '' : v.site ?? id + '.dingodigital.app'; if (site && !/^([a-z0-9-]+\.)+[a-z]+$/.test(site)) stop('--site: like name.dingodigital.app.');
const vars = {NAME: v.name, ABOUT: v.about, ID: id, APPID: appId, PKG: pkg, ORG: org, SITE: site, COLOUR: colour, HEX: colour.slice(1).toUpperCase(), DATE: new Date().toISOString().slice(0, 10),
  KIND: kind === 'web' ? 'TypeScript, Preact and Vite; the phone apps are the same pages in Capacitor' : 'Flutter 3.47.8, for the browser, Android and iPhone',
  CHECKS: kind === 'web' ? '`npm run build`, `npm test`, `npm run e2e`' : '`flutter analyze`, `flutter test`', BUILDIT: kind === 'web' ? 'npm run build' : 'flutter build web --release --wasm',
  VERSIONAT: kind === 'web' ? '`package.json`' : '`pubspec.yaml`', XCODE: kind === 'web' ? '-project ios/App/App.xcodeproj -scheme App' : '-workspace ios/Runner.xcworkspace -scheme Runner'};
const html = s => s.replace(/&/g, '&amp;').replace(/'/g, '&#39;'), fit = {'.html': html, '.dart': s => s.replace(/'/g, "\\'"), '.yaml': s => /[:#&'*!|>%@,[\]]/.test(s) ? JSON.stringify(s) : s};
const kept = [], made = [];
const put = (from, to) => {
  const out = path.join(dir, to); if (fs.existsSync(out)) return void kept.push(to);
  fs.mkdirSync(path.dirname(out), {recursive: true});
  if (/\.(bin|png)$/.test(from)) fs.copyFileSync(from, out);
  else { const ext = path.extname(to), f = fit[ext] ?? (s => s);
    let s = fs.readFileSync(from, 'utf8');
    if (to.endsWith('build.yml')) s = s.split('\n').filter(l => !l.startsWith(kind === 'web' ? '%flutter' : '%web')).map(l => l.replace(/^%(web|flutter)/, '')).join('\n');
    fs.writeFileSync(out, s.replace(/\{\{([A-Z]+)\}\}/g, (_, k) => vars[k] === undefined ? stop(`${to}: what is {{${k}}}?`) : f(vars[k]))); }
  made.push(to);
};
for (const part of ['common', kind]) for (const f of fs.readdirSync(path.join(here, part), {recursive: true})) if (fs.statSync(path.join(here, part, f)).isFile()) put(path.join(here, part, f), f.replace(/\.tmpl$/, '').replace(/^gitignore$/, '.gitignore'));
// The whole method, as every project carries it (this starter included).
if (!fs.existsSync(path.join(dir, 'docs/method'))) fs.cpSync(path.join(here, '..'), path.join(dir, 'docs/method'), {recursive: true}); else kept.push('docs/method');
console.log(`${v.name}: ${kind}, ${made.length} files + the method, in ${dir}\n  app id ${appId}\n  address ${site || 'none'}${kept.length ? '\n  already there, kept: ' + kept.join(', ') : ''}\nNext: START.md in docs/method/starter.`);
