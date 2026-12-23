import {existsSync} from 'node:fs';
import {defineConfig} from '@playwright/test';
// Claude's cloud has its own browser, whatever version of Playwright this is.
const cloud = '/opt/pw-browsers/chromium';
// The site as it goes live, packed in its Worker. LIVE=https://… tests the real address instead.
export default defineConfig({
  testDir: 'tests/e2e', timeout: 45_000, workers: 4, reporter: 'list',
  use: {trace: 'off', launchOptions: existsSync(cloud) ? {executablePath: cloud} : {}, baseURL: process.env.LIVE ?? 'http://localhost:8798'},
  webServer: process.env.LIVE ? undefined : {command: 'node tool/deploy.mjs --pack && npx --yes wrangler@4 dev -c build/worker/wrangler.json --port 8798', url: 'http://localhost:8798', timeout: 90_000},
  projects: [
    {name: 'phone', use: {viewport: {width: 390, height: 844}, isMobile: true, hasTouch: true}},
    {name: 'sideways', use: {viewport: {width: 844, height: 390}, isMobile: true, hasTouch: true}},
    {name: 'desktop', use: {viewport: {width: 1280, height: 900}}},
  ],
});
