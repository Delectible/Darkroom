#!/usr/bin/env node
// The picture an artifact shows in lists (a page with a database gets none by itself):
//   node docs/method/planner/thumb.mjs "Night Garden" icon.png "#14121c" "#f6efe4" build/planner/thumb.png [Planner] [Font]
import fs from 'node:fs';
import {createRequire} from 'node:module';
const [name, icon, back, ink, out, kind = 'Planner', font = 'Schibsted Grotesk'] = process.argv.slice(2);
if (!out) { console.error('name, icon.png, background, text colour and where to write it.'); process.exit(1); }
const {chromium} = createRequire(import.meta.url)('playwright'), b = await chromium.launch(), p = await b.newPage({viewport: {width: 1200, height: 630}});
const text = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
await p.setContent(`<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=${font.replace(/ /g, '+')}:wght@600;700&display=swap"><style>body{margin:0;height:630px;background:${back};color:${ink};font-family:'${font}',sans-serif;display:flex;align-items:center;gap:64px;padding:0 84px;box-sizing:border-box}img{width:330px;height:330px;border-radius:74px;box-shadow:0 18px 50px #0004}h1{font-size:${name.length > 7 ? 104 : name.length > 6 ? 116 : 140}px;line-height:1;margin:0}p{font-size:60px;margin:20px 0 0;opacity:.75;font-weight:600}</style><img src="data:image/png;base64,${fs.readFileSync(icon).toString('base64')}"><div><h1>${text(name)}</h1><p>${text(kind)}</p></div>`);
await p.evaluate(() => document.fonts.ready); await p.screenshot({path: out}); await b.close();
