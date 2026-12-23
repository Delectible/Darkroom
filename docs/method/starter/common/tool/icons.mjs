// Draws every icon from icon.svg (the mark alone, no background, square): node tool/icons.mjs
import fs from 'node:fs';
import {createRequire} from 'node:module';
import path from 'node:path';
// The project's own Playwright, else the one Claude's cloud has for every folder.
const {chromium} = await import('@playwright/test').catch(() => createRequire('/')('playwright'));
const root = path.join(import.meta.dirname, '..'), {colour} = JSON.parse(fs.readFileSync(path.join(root, 'project.json'), 'utf8')), svg = fs.readFileSync(path.join(root, 'icon.svg'), 'utf8');
const cloud = '/opt/pw-browsers/chromium', b = await chromium.launch(fs.existsSync(cloud) ? {executablePath: cloud} : {}), p = await b.newPage();
// [file, size, how much of it the mark fills, with background]
const web = fs.existsSync(path.join(root, 'public')) ? 'public' : 'web';
for (const [file, size, fill, ground] of [['icons/app-1024.png', 1024, .62, true], ['icons/foreground-432.png', 432, .42, false], [web + '/icon-180.png', 180, .66, true], [web + '/icon-192.png', 192, .6, true], [web + '/icon-512.png', 512, .6, true], [web + '/favicon.png', 64, .9, false]]) {
  await p.setViewportSize({width: size, height: size});
  await p.setContent(`<style>*{margin:0}body{width:${size}px;height:${size}px;display:grid;place-items:center;background:${ground ? colour : 'transparent'}}svg{width:${size * fill}px;height:${size * fill}px;display:block}</style>${svg}`);
  fs.mkdirSync(path.join(root, path.dirname(file)), {recursive: true}); await p.screenshot({path: path.join(root, file), omitBackground: !ground});
}
await b.close(); console.log('icons drawn');
