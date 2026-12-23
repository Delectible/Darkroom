// The page's engine against the app's reference pictures (test/fixtures/fe2),
// in Chromium: node tool/web_test/check.js page.html [half]
const fs = require('fs'), path = require('path'), { chromium } = require('playwright');
const root = path.join(__dirname, '../..'), dir = path.join(root, 'test/fixtures/fe2');
const url = (f) => 'data:image/png;base64,' + fs.readFileSync(path.join(dir, f)).toString('base64');
(async () => {
  const b = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const p = await b.newPage();
  p.on('pageerror', (e) => console.log('page error', e.message));
  await p.setContent(fs.readFileSync(process.argv[2], 'utf8'), { waitUntil: 'domcontentloaded' });
  const pack = JSON.parse(fs.readFileSync(path.join(root, 'assets/film_engine/fe2.json'), 'utf8'));
  const shaders = {};
  for (const f of fs.readdirSync(path.join(root, 'shaders/fe2'))) shaders[f.slice(0, -5)] = fs.readFileSync(path.join(root, 'shaders/fe2', f), 'utf8');
  let bad = 0;
  for (const c of JSON.parse(fs.readFileSync(path.join(dir, 'manifest.json'), 'utf8'))) {
    const r = await p.evaluate(async ({ c, pack, shaders, a, b, precision }) => {
      const load = async (u) => {
        const i = new Image();
        i.src = u;
        await i.decode();
        const k = document.createElement('canvas');
        [k.width, k.height] = [i.width, i.height];
        const x = k.getContext('2d', { alpha: false });
        x.drawImage(i, 0, 0);
        return [k, x.getImageData(0, 0, i.width, i.height).data];
      };
      const [src] = await load(a), [, want] = await load(b);
      globalThis.eng ??= new Engine(document.createElement('canvas').getContext('webgl2'), shaders, precision);
      const r = await eng.develop(src, src.width, src.height, { pack, stock: c.stock, shot: c.shot, seed: c.seed, proxy: c.proxy });
      let max = 0, sum = 0, off = 0;
      for (let i = 0; i < want.length; i++) {
        const d = Math.abs(want[i] - r.pixels[i]);
        max = Math.max(max, d);
        sum += d;
        if (d > 1) off++;
      }
      return { max, mean: sum / want.length, off: off / want.length, meter: r.meter, precision: eng.precision };
    }, { c, pack, shaders, a: url(c.name + '_in.png'), b: url(c.name + '_out.png'), precision: process.argv[3] || 'auto' });
    const m = Math.max(Math.abs(r.meter.ref - c.meter.ref), Math.abs(r.meter.white - c.meter.white), ...r.meter.mean.map((v, i) => Math.abs(v - c.meter.mean[i])));
    const ok = r.precision === 'half' ? r.mean < 0.5 && r.max <= 8 : r.max <= 2 && r.mean < 0.05;
    if (!ok) bad++;
    console.log(ok ? 'ok ' : 'BAD', c.name, r.precision, `max ${r.max} mean ${r.mean.toFixed(4)} >1: ${(r.off * 100).toFixed(3)}% meter off ${m.toExponential(1)}`);
  }
  await b.close();
  process.exit(bad ? 1 : 0);
})();
