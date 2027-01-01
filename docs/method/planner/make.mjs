#!/usr/bin/env node
// Makes a project's planner ready to publish:  node docs/method/planner/make.mjs     (reads project.json, or --name "Night Garden")
// Its look: themes/<id>.css (--theme <id>), or a header in the project's own colour.
// Writes build/planner/index.html and build/planner/steps.json; the calls to make are printed. README.md: what the data means.
import fs from 'node:fs';
import path from 'node:path';
const at = process.argv.indexOf('--name'), root = process.cwd(), file = path.join(root, 'project.json'), project = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
const name = at > 0 ? process.argv[at + 1] : project.name; if (!name) { console.error('No project.json here: give --name.'); process.exit(1); }
const out = path.join(root, 'build/planner'), now = new Date().toISOString(), text = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;'); fs.mkdirSync(out, {recursive: true});
const arg = k => process.argv.includes(k) ? process.argv[process.argv.indexOf(k) + 1] : undefined, theme = path.join(import.meta.dirname, 'themes', (arg('--theme') || project.id || 'none') + '.css');
const own = c => { if (!/^#[0-9a-f]{6}$/i.test(c || '')) return ''; const [r, g, b] = [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16) / 255).map(v => v <= .03928 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4), ink = .2126 * r + .7152 * g + .0722 * b > .18 ? '#111' : '#fff'; return `header{--bg:${c};--ink:${ink};--soft:${ink};--mark:${ink};--ok:${ink};--warn:${ink};--pen:${ink};color:var(--ink)}`; };
const look = fs.existsSync(theme) ? fs.readFileSync(theme, 'utf8') : own(project.colour);
const page = fs.readFileSync(path.join(import.meta.dirname, 'page.html'), 'utf8').replace(/<title>[^<]*<\/title>/, () => `<title>${text(name)} planner</title>`).replace(/<style id="theme">.*?<\/style>/s, () => `<style id="theme">${look}</style>`);
// The title and the picture come first: an app that only reads the start of a page then knows what to call it.
const head = `<title>${text(name)} planner</title>\n<link rel="artifact-thumbnail" href="thumb.png">\n`;
fs.writeFileSync(path.join(out, 'index.html'), '<!DOCTYPE html>\n<html lang="en"><head><meta charset="utf-8">\n' + head + '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n<style>:root{padding-top:env(safe-area-inset-top,0px)}</style>\n' + page.replace(/<title>[^<]*<\/title>\n?/, ''));
const item = (title, summary, more) => ({title, summary, area: 'App', when: 'next', status: 'idea', who: 'claude', size: 'S', at: now, claudeAt: now, ...more});
const planner = [
  {op: 'set', path: 'meta/config', data: {name: name + ' planner', areas: ['App', 'Look', 'Site', 'Data'], devices: ['Pixel', 'iPhone', 'Computer'], versions: ['0.1.0'], send: '<the scheduled task’s id, step 3>', since: now,
    groups: [{key: 'next', name: 'Next update', blurb: 'What comes after the first version.'}, {key: 'later', name: 'Later', blurb: 'Good ideas without a date.'}]}},
  {op: 'set', path: 'items/first-look', data: item('Try the first version', 'On your phone, from the Dingo Digital app.', {status: 'check', who: 'you', order: 1})},
  {op: 'set', path: 'meta/skills', data: {dive: [1, 2, 3].map(() => ({title: '', why: '', prompt: '', ideas: []})), brainstorm: [], spar: [], finish: [], tryout: [], at: now, by: 'claude'}},
];
const icon = path.join(root, 'icons/hub-96.png'), site = project.site;
const hub = project.id && {op: 'set', path: 'apps/' + project.id, data: {order: 50, name, what: project.about, short: '0.1.0', version: '0.1.0', released: 'Anyone with the address', links: site ? [{label: site, url: `https://${site}/`, ok: true}] : [], session: '<this session’s title>', planner: '<the planner’s link>', counts: {try: 1, questions: 0, bugs: 0, go: 0}, waits: [], checkedAt: '<now, UTC>',
  ...(fs.existsSync(icon) ? {icon: 'data:image/png;base64,' + fs.readFileSync(icon).toString('base64')} : {})}};
fs.writeFileSync(path.join(out, 'steps.json'), JSON.stringify({planner, hub}, null, 1));
console.log(`${name} planner, in build/planner/.
1. node docs/method/planner/thumb.mjs "${name}" <icon.png> <background> <text colour> build/planner/thumb.png, and look at it.
   publish_files: index.html and thumb.png from build/planner, title "${name} planner", icon "checklist".
2. declare_capabilities: {"db":{},"user":{},"assets":{},"dictation":{},"mcp":{"servers":[{"server":"Claude Code Remote","tools":["update_trigger"]}]}}
3. create_trigger for the Send button: no cron and no time (it only runs when tapped), into this session, name "Planner: send to ${name}",
   prompt: "The Send button on the ${name} planner (<its link>), or a Start on its Skills tab was tapped. What was asked is in its database: the newest of meta/sent and meta/run without startedAt, field text (it lands a second or two later). Read docs/method/planner/README.md, 'When Send wakes you', then do it."
   Its id goes in \`send\` in steps.json, and three real deep dives, a brainstorm, a spar and a finish in meta/skills (README, “The Skills tab”). db_write on it: \`planner\` in steps.json, plus an items/ doc for each thing left out of the first version.
4. The planner’s link goes in CLAUDE.md.${hub ? `
5. Once the site is live: db_write \`hub\` in steps.json to the hub page (slug 8c47e07f-abb0-4a0e-b792-8def0a10bcd8), blanks filled in. That gives it a tab there, planner included.` : ''}`);
