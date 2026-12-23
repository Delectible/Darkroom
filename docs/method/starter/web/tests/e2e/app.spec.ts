import {expect, test} from '@playwright/test';

test('opens, draws, and fits the screen', async ({page}) => {
  const wrong: string[] = []; let drawn = false;
  page.on('pageerror', e => wrong.push(e.message));
  page.on('console', m => { if (m.type() === 'error') wrong.push(m.text()); if (m.text() === 'App: first frame') drawn = true; });
  await page.goto('/');
  await expect(page.locator('#app > *').first()).toBeVisible();
  await expect.poll(() => drawn).toBe(true);
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
  expect(wrong).toEqual([]);
});
test('icons and the install file are served', async ({request}) => {
  for (const [f, type] of [['/icon-192.png', 'image/png'], ['/favicon.png', 'image/png'], ['/manifest.webmanifest', 'application/manifest+json']]) {
    const r = await request.get(f); expect(r.status()).toBe(200); expect(r.headers()['content-type']).toBe(type);
  }
  expect((await request.get('/nothing.png')).status()).toBe(404);
});
