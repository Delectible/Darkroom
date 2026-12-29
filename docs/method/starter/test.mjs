// node --test docs/method/starter/test.mjs     Pretend Apple, Google and Cloudflare; nothing leaves the computer.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import fs from 'node:fs';
import {createServer} from 'node:http';
import os from 'node:os';
import path from 'node:path';
import {after, test} from 'node:test';
const here = import.meta.dirname, tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'starter-')); after(() => fs.rmSync(tmp, {recursive: true, force: true}));
const run = (file, args, env = {}, cwd = tmp) => new Promise(r => execFile('node', [file, ...args], {cwd, env: {...process.env, GITHUB_OUTPUT: '', GITHUB_STEP_SUMMARY: '', ...env}}, (e, out, err) => r({code: e?.code ?? 0, out: out + err})));
const make = (dir, ...args) => run(path.join(here, 'new.mjs'), [dir, '--about', 'A line, with a comma: and more', ...args]);
// answers: [method+path start, status, body]
const pretend = async (answers, go) => { const asked = [], s = createServer((q, r) => { let b = ''; q.on('data', c => b += c).on('end', () => { asked.push([q.method + ' ' + q.url, b, q.headers.authorization]); const a = answers.find(a => (q.method + ' ' + q.url).startsWith(a[0])); r.writeHead(a?.[1] ?? 500).end(JSON.stringify(a?.[2] ?? {})); }); });
  await new Promise(r => s.listen(0, '127.0.0.1', r)); try { return [await go('http://127.0.0.1:' + s.address().port), asked]; } finally { s.close(); } };

test('both kinds come out complete', async () => {
  for (const kind of ['web', 'flutter']) {
    const d = path.join(tmp, kind), r = await make(d, '--name', "Tom's Crème Tea", '--kind', kind); assert.equal(r.code, 0, r.out);
    const p = JSON.parse(fs.readFileSync(path.join(d, 'project.json'))); assert.deepEqual([p.id, p.appId, p.site, p.apps, p.public], ['tom-s-creme-tea', 'com.dingo.tomscremetea', 'tom-s-creme-tea.dingodigital.app', false, false]);
    for (const f of ['CLAUDE.md', 'tool/test-key.bin', 'docs/CHANGELOG.md', 'docs/PIPELINE.md', 'docs/method/METHOD.md', 'docs/method/starter/new.mjs', '.gitignore', '.github/workflows/build.yml']) assert.ok(fs.existsSync(path.join(d, f)), f);
    for (const f of fs.readdirSync(d, {recursive: true})) if (!f.startsWith('docs/method') && fs.statSync(path.join(d, f)).isFile() && !f.endsWith('.bin')) assert.ok(!/\{\{[A-Z]+\}\}|^%(web|flutter)/m.test(fs.readFileSync(path.join(d, f), 'utf8')), 'leftover in ' + f);
  }
});
test('feels like an app: opens inside Dingo Digital, and only there', async () => {
  for (const [kind, dist, page] of [['web', 'dist', 'index.html'], ['flutter', 'build/web', 'web/index.html']]) {
    const d = path.join(tmp, 'feel-' + kind); await make(d, '--name', 'Feel', '--kind', kind);
    const html = fs.readFileSync(path.join(d, page), 'utf8'), own = [...html.matchAll(/<!-- FIRST-FRAME[\s\S]*?-->\s*([\s\S]*?)\s*<!-- \/FIRST-FRAME -->/g)].map(m => m[1]).join('\n');
    assert.match(own, /id="ff"/); assert.match(own, /<!-- MARK -->/); assert.doesNotMatch(own, /<script|https?:/);
    fs.mkdirSync(path.join(d, dist), {recursive: true}); fs.writeFileSync(path.join(d, dist, 'index.html'), html); assert.equal((await run('tool/deploy.mjs', ['--pack'], {}, d)).code, 0);
    const w = path.join(d, 'build/worker/try.mjs'); fs.writeFileSync(w, fs.readFileSync(path.join(d, 'build/worker/worker.js'), 'utf8').replace(/^import f(\d+) .*$/gm, 'const f$1 = "x";'));
    const ask = async headers => (await (await import(w)).default.fetch({url: 'https://feel.dingodigital.app/', method: 'GET', headers: new Headers(headers)})).headers, h = await ask({'sec-ch-ua': 'x', 'sec-fetch-dest': 'iframe'});
    assert.equal(h.get('content-security-policy'), "frame-ancestors 'self' https://dingodigital.app"); assert.equal(h.get('cross-origin-embedder-policy'), 'credentialless'); assert.equal(h.get('cross-origin-resource-policy'), 'same-site'); assert.equal(h.get('x-frame-options'), null);
    if (kind === 'web') assert.equal((await ask({})).get('cross-origin-embedder-policy'), null);
  }
});
test('the planner is ready to publish', async () => {
  const d = path.join(tmp, 'plan'); await make(d, '--name', "Tom's Tea"); const r = await run('docs/method/planner/make.mjs', [], {}, d); assert.equal(r.code, 0, r.out);
  const html = fs.readFileSync(path.join(d, 'build/planner/index.html'), 'utf8'), s = JSON.parse(fs.readFileSync(path.join(d, 'build/planner/steps.json'))); assert.match(html, /^<!doctype html>/i); assert.ok(html.includes("<title>Tom's Tea planner</title>"));
  assert.equal(s.planner[0].path, 'meta/config'); assert.equal(s.hub.path, 'apps/tom-s-tea');
});
test('files that are there stay; bad names are refused', async () => {
  const d = path.join(tmp, 'old'); fs.mkdirSync(d); fs.writeFileSync(path.join(d, 'README.md'), 'mine');
  const r = await make(d, '--name', 'Old'); assert.equal(fs.readFileSync(path.join(d, 'README.md'), 'utf8'), 'mine'); assert.match(r.out, /kept: README.md/);
  for (const a of [['--name', 'A <b>'], ['--name', '2048'], ['--name', 'Switch'], ['--name', 'x'.repeat(31)], ['--name', 'Ok', '--colour', 'red'], ['--name', 'Ok', '--site', 'https://x']]) { const n = path.join(tmp, 'no'); assert.equal((await make(n, ...a)).code, 1, a.join(' ')); assert.ok(!fs.existsSync(n)); }
});
const site = async name => { const d = path.join(tmp, name); await make(d, '--name', name); fs.mkdirSync(path.join(d, 'dist')); fs.writeFileSync(path.join(d, 'dist/index.html'), '<p>hi'); return d; };
test('publishing never lands on something else', async () => {
  const d = await site('Mine'), go = answers => pretend([['GET /accounts?', 200, {success: true, result: []}], ...answers], u => run('tool/deploy.mjs', [], {CLOUDFLARE_API: u, CLOUDFLARE_ACCOUNT_ID: 'a', CLOUDFLARE_API_TOKEN: 't', PATH: process.env.PATH, no_proxy: '127.0.0.1'}, d));
  const ok = r => ({success: true, result: r}), D = 'GET /accounts/a/workers/domains', S = 'GET /accounts/a/workers/scripts';
  let [r] = await go([[D, 200, ok([{hostname: 'mine.dingodigital.app', service: 'other'}])], [S, 200, ok([])]]); assert.equal(r.code, 1); assert.match(r.out, /already belongs to "other"/);
  [r] = await go([[D, 200, ok([])], [S, 200, ok([{id: 'mine'}])]]); assert.equal(r.code, 1); assert.match(r.out, /exists without/);
  [r] = await go([[D, 200, ok([])], [S, 200, ok([])], ['GET /zones', 200, ok([{name: 'other.app'}])]]); assert.equal(r.code, 1); assert.match(r.out, /isn't in this Cloudflare account/);
  [r] = await go([[D, 403, {success: false, errors: [{message: 'no rights'}]}]]); assert.equal(r.code, 1); assert.match(r.out, /no rights/);
});
test('more addresses lead to the main one, and are never taken from another', async () => {
  const d = await site('Many'), f = path.join(d, 'project.json'); fs.writeFileSync(f, JSON.stringify({...JSON.parse(fs.readFileSync(f)), also: ['www.many.app']}));
  assert.equal((await run('tool/deploy.mjs', ['--pack'], {}, d)).code, 0);
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(d, 'build/worker/wrangler.json'))).routes.map(r => r.pattern), ['many.dingodigital.app', 'www.many.app']);
  const w = path.join(d, 'build/worker/try.mjs'); fs.writeFileSync(w, fs.readFileSync(path.join(d, 'build/worker/worker.js'), 'utf8').replace(/^import f(\d+) .*$/gm, 'const f$1 = "x";'));
  const r = await (await import(w)).default.fetch(new Request('https://www.many.app/a?b=1')); assert.deepEqual([r.status, r.headers.get('location')], [301, 'https://many.dingodigital.app/a?b=1']);
  const [no] = await pretend([['GET /accounts/a/workers/domains', 200, {success: true, result: [{hostname: 'www.many.app', service: 'other'}]}], ['GET /accounts/a/workers/scripts', 200, {success: true, result: []}]], u => run('tool/deploy.mjs', [], {CLOUDFLARE_API: u, CLOUDFLARE_ACCOUNT_ID: 'a', CLOUDFLARE_API_TOKEN: 't', no_proxy: '127.0.0.1'}, d));
  assert.equal(no.code, 1); assert.match(no.out, /www.many.app already belongs to "other"/);
});
test('Apple: ready, not made yet, and no key', async () => {
  const d = await site('Shop'), key = generateKeyPairSync('ec', {namedCurve: 'P-256'}).privateKey.export({type: 'pkcs8', format: 'pem'}), out = path.join(tmp, 'o1');
  const go = (answers, more = {}) => pretend(answers, u => { fs.writeFileSync(out, ''); return run('tool/stores.mjs', ['apple'], {APPLE_API: u, APPSTORE_KEY: key, APPSTORE_KEY_ID: 'K', APPSTORE_ISSUER_ID: 'I', APPLE_TEAM_ID: 'T', GITHUB_OUTPUT: out, ...more}, d); });
  const id = b => ({data: b.map(x => ({attributes: {bundleId: x, identifier: x}}))}), said = () => fs.readFileSync(out, 'utf8').trim();
  await go([['GET /v1/apps', 200, id(['com.dingo.shop'])]]); assert.equal(said(), 'ok=true');
  let [r, asked] = await go([['GET /v1/apps', 200, id(['com.dingo.shopping'])], ['GET /v1/bundleIds', 200, id([])], ['POST /v1/bundleIds', 201, {}]]);
  assert.equal(said(), 'ok=false'); assert.match(r.out, /make the app in App Store Connect/); assert.match(asked.at(-1)[1], /"identifier":"com.dingo.shop"/); assert.equal(asked[0][2].split('.').length, 3);
  [r, asked] = await go([], {APPSTORE_KEY: ''}); assert.equal(said(), 'ok=false'); assert.equal(asked.length, 0); assert.equal(r.code, 0);
  [r] = await go([['GET /v1/apps', 401, {}]]); assert.equal(said(), 'ok=false'); assert.match(r.out, /check failed::401/);
});
test('Google: ready, not made yet', async () => {
  const d = await site('Play'), sa = JSON.stringify({client_email: 'a@b', private_key: generateKeyPairSync('rsa', {modulusLength: 2048}).privateKey.export({type: 'pkcs8', format: 'pem'})}), out = path.join(tmp, 'o2'), P = '/androidpublisher/v3/applications/com.dingo.play/edits';
  const go = answers => pretend([['POST /token', 200, {access_token: 'x'}], ...answers], u => { fs.writeFileSync(out, ''); return run('tool/stores.mjs', ['google'], {GOOGLE_API: u, GOOGLE_TOKEN: u + '/token', PLAY_SERVICE_ACCOUNT_JSON: sa, GITHUB_OUTPUT: out}, d); });
  let [r, asked] = await go([['POST ' + P, 200, {id: '7'}], ['DELETE ' + P + '/7', 204]]); assert.equal(fs.readFileSync(out, 'utf8').trim(), 'ok=true', r.out); assert.equal(asked.at(-1)[0], 'DELETE ' + P + '/7');
  [r] = await go([['POST ' + P, 404, {}]]); assert.equal(fs.readFileSync(out, 'utf8').trim(), 'ok=false'); assert.match(r.out, /make the app in Play Console/);
});
