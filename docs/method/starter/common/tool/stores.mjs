// Is the app ready to be sent to its store? Says ok=true, or tells Luca the one thing to click.
//   node tool/stores.mjs apple|google      Never fails the build: no key or no app yet only means "not sent".
import {createPrivateKey, sign} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
const {name, appId, id} = JSON.parse(fs.readFileSync(path.join(import.meta.dirname, '../project.json'), 'utf8')), E = process.env;
const end = (ok, title, text = '') => { console.log(ok ? title : `::notice title=${title}::${text.replace(/\n/g, ' ')}`);
  if (E.GITHUB_OUTPUT) fs.appendFileSync(E.GITHUB_OUTPUT, `ok=${ok}\n`); if (E.GITHUB_STEP_SUMMARY) fs.appendFileSync(E.GITHUB_STEP_SUMMARY, `### ${title}\n${text}\n`); process.exit(0); };
const b64 = x => Buffer.from(typeof x === 'string' ? x : JSON.stringify(x)).toString('base64url'), now = Math.floor(Date.now() / 1000);
const jwt = (head, body, key, alg) => { const t = b64(head) + '.' + b64(body); return t + '.' + sign('sha256', Buffer.from(t), alg === 'ES256' ? {key, dsaEncoding: 'ieee-p1363'} : key).toString('base64url'); };

async function apple() {
  if (!E.APPSTORE_KEY || !E.APPSTORE_KEY_ID || !E.APPSTORE_ISSUER_ID || !E.APPLE_TEAM_ID) end(false, 'Not sent to TestFlight', 'The four App Store Connect secrets aren\'t there yet (docs/PIPELINE.md, "Once").');
  const base = E.APPLE_API ?? 'https://api.appstoreconnect.apple.com', token = jwt({alg: 'ES256', kid: E.APPSTORE_KEY_ID, typ: 'JWT'}, {iss: E.APPSTORE_ISSUER_ID, iat: now, exp: now + 600, aud: 'appstoreconnect-v1'}, createPrivateKey(E.APPSTORE_KEY), 'ES256');
  const call = async (p, body) => { const r = await fetch(base + p, {method: body ? 'POST' : 'GET', headers: {Authorization: 'Bearer ' + token, ...(body ? {'Content-Type': 'application/json'} : {})}, body: body && JSON.stringify(body)}), t = await r.text(); if (!r.ok) throw Error(`${r.status} ${t.slice(0, 300)}`); return JSON.parse(t); };
  // The filters also find longer ids that start the same, so compare exactly.
  if ((await call(`/v1/apps?filter[bundleId]=${appId}&fields[apps]=bundleId`)).data.some(a => a.attributes.bundleId === appId)) end(true, 'App Store Connect knows the app');
  if (!(await call(`/v1/bundleIds?filter[identifier]=${appId}`)).data.some(b => b.attributes.identifier === appId)) await call('/v1/bundleIds', {data: {type: 'bundleIds', attributes: {identifier: appId, name: name.replace(/[^\w ]/g, ''), platform: 'IOS'}}});
  end(false, 'One step for Luca: make the app in App Store Connect', `Apple only lets a person do this.\n1. Open https://appstoreconnect.apple.com/apps, tap +, New App.\n2. Platform iOS, name "${name}", bundle ID ${appId} (it's in the list), SKU ${id}.\nThe next build goes to TestFlight by itself.`);
}
async function google() {
  if (!E.PLAY_SERVICE_ACCOUNT_JSON) end(false, 'Not sent to Google Play', 'The PLAY_SERVICE_ACCOUNT_JSON secret isn\'t there yet (docs/PIPELINE.md, "Once").');
  const a = JSON.parse(E.PLAY_SERVICE_ACCOUNT_JSON), at = E.GOOGLE_TOKEN ?? 'https://oauth2.googleapis.com/token', base = E.GOOGLE_API ?? 'https://androidpublisher.googleapis.com';
  const r = await fetch(at, {method: 'POST', body: new URLSearchParams({grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt({alg: 'RS256', typ: 'JWT'}, {iss: a.client_email, scope: 'https://www.googleapis.com/auth/androidpublisher', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 600}, a.private_key)})});
  if (!r.ok) throw Error(`Google sign-in ${r.status}`); const h = {Authorization: 'Bearer ' + (await r.json()).access_token}, edits = `${base}/androidpublisher/v3/applications/${appId}/edits`;
  const e = await fetch(edits, {method: 'POST', headers: {...h, 'Content-Type': 'application/json'}, body: '{}'});
  if (e.ok) { await fetch(`${edits}/${(await e.json()).id}`, {method: 'DELETE', headers: h}); end(true, 'Google Play knows the app'); }
  if (e.status === 404 || e.status === 403) end(false, 'One step for Luca: make the app in Play Console', `Google only lets a person do this, and wants the first file by hand.\n1. Open https://play.google.com/console, Create app, name "${name}".\n2. Internal testing, Create release, upload the .aab from this build's release page (it has the package name ${appId}).\nLater builds go to internal testing by themselves.`);
  throw Error(`Google Play ${e.status}`);
}
try { await (process.argv[2] === 'apple' ? apple() : google()); } catch (e) { end(false, `Not sent: the ${process.argv[2]} check failed`, e.message); }
