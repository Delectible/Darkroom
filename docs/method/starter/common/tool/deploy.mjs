// Puts the built site live as this project's own Cloudflare Worker.
//   node tool/deploy.mjs           build must be done already (dist/ or build/web/)
//   node tool/deploy.mjs --pack    only makes build/worker/ (then: npx wrangler dev -c build/worker/wrangler.json)
// The files travel inside the Worker, compressed: Claude's cloud can't upload them separately. 3 MB in all.
// (Packing first worked out in Pawn Takes King.)  server/index.js, if there is one, answers /api/*; see docs/PIPELINE.md.
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {brotliCompressSync, constants} from 'node:zlib';

const root = path.join(import.meta.dirname, '..'), json = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const project = json('project.json'), out = path.join(root, 'build/worker'), stop = m => { console.error(m); process.exit(1); };
const site = ['build/web', 'dist'].map(d => path.join(root, d)).find(d => fs.existsSync(path.join(d, 'index.html'))) ?? stop('Build the site first.');
const TYPES = {html: 'text/html; charset=utf-8', js: 'text/javascript; charset=utf-8', mjs: 'text/javascript; charset=utf-8', css: 'text/css; charset=utf-8', json: 'application/json', webmanifest: 'application/manifest+json', wasm: 'application/wasm', png: 'image/png', jpg: 'image/jpeg', webp: 'image/webp', svg: 'image/svg+xml', ico: 'image/x-icon', txt: 'text/plain; charset=utf-8', xml: 'application/xml', ttf: 'font/ttf', otf: 'font/otf', woff2: 'font/woff2', mp3: 'audio/mpeg'};

fs.rmSync(out, {recursive: true, force: true}); fs.mkdirSync(path.join(out, 'files'), {recursive: true});
let imports = '', map = '', total = 0; const all = createHash('sha1');
const files = fs.readdirSync(site, {recursive: true}).map(f => f.split(path.sep).join('/')).sort()
  // Flutter's drawing engine comes from Google's CDN, as it does by default.
  .filter(f => fs.statSync(path.join(site, f)).isFile() && !f.startsWith('canvaskit') && !['_headers', '_redirects', '.last_build_id'].includes(f));
files.forEach((f, n) => {
  const raw = fs.readFileSync(path.join(site, f)), small = brotliCompressSync(raw, {params: {[constants.BROTLI_PARAM_QUALITY]: 11, [constants.BROTLI_PARAM_LGWIN]: 22}});
  fs.writeFileSync(path.join(out, 'files', n + '.bin'), small); total += small.length; all.update(f).update(raw);
  imports += `import f${n} from './files/${n}.bin';\n`;
  map += `  ${JSON.stringify('/' + f)}: [f${n}, ${JSON.stringify(TYPES[path.extname(f).slice(1)] ?? 'application/octet-stream')}, ${JSON.stringify(createHash('sha1').update(raw).digest('hex').slice(0, 16))}],\n`;
});
if (total > 3e6) stop(`${(total / 1e6).toFixed(1)} MB packed: too big for this way (3 MB). See docs/PIPELINE.md, "A bigger site".`);
const build = all.digest('hex').slice(0, 12), server = fs.existsSync(path.join(root, 'server/index.js'));
fs.writeFileSync(path.join(out, 'worker.js'), `${imports}${server ? "import {api} from '../../server/index.js';\nexport * from '../../server/index.js';\n" : ''}const files = {\n${map}};
const always = {'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'strict-origin-when-cross-origin', 'X-Project': ${JSON.stringify(project.id)}, 'X-Build': ${JSON.stringify(build)}${project.public ? '' : ", 'X-Robots-Tag': 'noindex, nofollow'"}${site.endsWith('web') ? ", 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'credentialless'" : ''}, 'Content-Security-Policy': "frame-ancestors 'self' https://dingodigital.app", 'Access-Control-Allow-Origin': 'https://dingodigital.app'};
// The installed Dingo Digital app opens this site inside its own window, so it's allowed there and nowhere else, and can load it ahead.
const page = {'Cross-Origin-Resource-Policy': 'same-site', Vary: 'Sec-Fetch-Dest, Sec-CH-UA'};
const framed = request => request.headers.get('Sec-Fetch-Dest') === 'iframe' && request.headers.has('Sec-CH-UA') ? {'Cross-Origin-Embedder-Policy': 'credentialless'} : {};
export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url), {pathname} = url;
    // Other addresses (project.json, also) lead to the main one.
    if (${JSON.stringify(project.also ?? [])}.includes(url.hostname)) { url.hostname = ${JSON.stringify(project.site)}; url.protocol = 'https:'; url.port = ''; return Response.redirect(url.href, 301); }
    ${server ? "if (pathname.startsWith('/api/')) return api(request, env, ctx);" : ''}
    if (request.method !== 'GET' && request.method !== 'HEAD') return new Response('Not allowed', {status: 405, headers: always});
    let name; try { name = decodeURIComponent(pathname); } catch { return new Response('Bad address', {status: 400, headers: always}); }
    // An address without a file ending is a page of the app itself.
    const hit = files[name] ?? (name.split('/').pop().includes('.') ? undefined : files['/index.html']);
    if (!hit) return new Response('Not found', {status: 404, headers: always});
    const [body, type, hash] = hit, headers = {...always, ...(type.startsWith('text/html') ? {...page, ...framed(request)} : {}), 'Content-Type': type, ETag: 'W/"' + hash + '"', 'Cache-Control': /-[\\w-]{8,}\\.\\w+$/.test(name) && name.startsWith('/assets/') ? 'public, max-age=31536000, immutable' : 'no-cache'};
    if ((request.headers.get('If-None-Match') ?? '').includes(hash)) return new Response(null, {status: 304, headers});
    return new Response(request.method === 'HEAD' ? null : body, {headers: {...headers, 'Content-Encoding': 'br'}, encodeBody: 'manual'});
  },
};
`);
const extra = server && fs.existsSync(path.join(root, 'server/wrangler.json')) ? json('server/wrangler.json') : {};
fs.writeFileSync(path.join(out, 'wrangler.json'), JSON.stringify({name: project.id, main: 'worker.js', compatibility_date: '2026-12-01', preview_urls: false, workers_dev: !project.site, ...(project.site ? {routes: [project.site, ...(project.also ?? [])].map(pattern => ({pattern, custom_domain: true}))} : {}), rules: [{type: 'Data', globs: ['**/*.bin'], fallthrough: false}], ...extra}, null, 2));
console.log(`${files.length} files, ${(total / 1e3).toFixed(0)} kB packed, build ${build}`);
if (process.argv.includes('--pack')) process.exit(0);

// Cloudflare. In Claude's cloud the saved key is added on the way; elsewhere set CLOUDFLARE_API_TOKEN.
const token = process.env.CLOUDFLARE_API_TOKEN ?? 'proxy-injected', API = process.env.CLOUDFLARE_API ?? 'https://api.cloudflare.com/client/v4';
// curl, not fetch: it follows the proxy settings by itself.
const cf = p => { const r = JSON.parse(execFileSync('curl', ['-s', '-m', '20', '-H', '@-', API + p], {input: 'Authorization: Bearer ' + token}).toString()); return r.success ? r.result ?? [] : stop(`Cloudflare said no (${p}): ${r.errors?.map(e => e.message).join('; ')}. See docs/PIPELINE.md, "Once".`); };
const account = process.env.CLOUDFLARE_ACCOUNT_ID ?? cf('/accounts')[0]?.id ?? stop('No Cloudflare account to see.');
// Never on top of something else: the name and the address must be free, or already this project's.
const taken = cf(`/accounts/${account}/workers/domains`), mine = taken.find(d => d.hostname === project.site), scripts = cf(`/accounts/${account}/workers/scripts`);
if (project.site && mine && mine.service !== project.id) stop(`${project.site} already belongs to "${mine.service}". Not touching it.`);
for (const h of project.also ?? []) { const d = taken.find(x => x.hostname === h); if (d && d.service !== project.id) stop(`${h} already belongs to "${d.service}". Not touching it.`); }
if (project.site && !mine && scripts.some(s => s.id === project.id)) stop(`A Worker called "${project.id}" exists without ${project.site}. Look at it first; if it's this project's, add the address in Cloudflare.`);
if (project.site && !cf('/zones?per_page=50').some(z => project.site === z.name || project.site.endsWith('.' + z.name))) stop(`The domain of ${project.site} isn't in this Cloudflare account (or the key can't see it).`);
execFileSync('npx', ['--yes', 'wrangler@4', 'deploy', '-c', path.join(out, 'wrangler.json')], {stdio: ['ignore', 'inherit', 'inherit'], env: {...process.env, CLOUDFLARE_API_TOKEN: token, CLOUDFLARE_ACCOUNT_ID: account, WRANGLER_SEND_METRICS: 'false', WRANGLER_HIDE_BANNER: 'true'}});
if (!project.site) process.exit(0);
// Live means: the address answers with this very build, five times running (a new one takes a while to reach everywhere).
let good = 0;
for (let i = 0; i < 60 && good < 5; i++) {
  let head = ''; try { head = execFileSync('curl', ['-sI', '-m', '8', `https://${project.site}/`], {stdio: ['ignore', 'pipe', 'ignore']}).toString(); } catch { /* not yet */ }
  good = head.toLowerCase().includes('x-build: ' + build) ? good + 1 : 0; if (good < 5) execFileSync('sleep', ['2']);
}
if (good < 5) stop(`Deployed, but https://${project.site} doesn't show build ${build} yet. Look again in a few minutes.`);
console.log(`Live: https://${project.site}`);
