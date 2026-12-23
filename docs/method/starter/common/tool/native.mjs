// Makes the generated Android / iOS project ours: icon, version, signing. The native folders are made fresh for every
// build (Capacitor or Flutter) and never committed.   node tool/native.mjs android|ios     BUILD=<number>
import fs from 'node:fs';
import path from 'node:path';
const root = path.join(import.meta.dirname, '..'), at = (...p) => path.join(root, ...p), read = f => fs.readFileSync(f, 'utf8');
const project = JSON.parse(read(at('project.json'))), what = process.argv[2], flutter = fs.existsSync(at('pubspec.yaml'));
const version = flutter ? read(at('pubspec.yaml')).match(/^version: *([\d.]+)/m)[1] : JSON.parse(read(at('package.json'))).version, build = process.env.BUILD ?? '1';
const change = (file, from, to) => { const s = read(file); if (typeof from === 'string' ? !s.includes(from) : s.search(from) < 0) throw Error(`${path.relative(root, file)}: nothing matched ${from}. The generator changed; update tool/native.mjs.`); fs.writeFileSync(file, s.replace(from, to)); };

if (what === 'android') {
  const res = at('android/app/src/main/res');
  for (const d of fs.readdirSync(res)) if (/^mipmap|^drawable-(port|land)/.test(d)) fs.rmSync(path.join(res, d), {recursive: true});
  const put = (d, f, from) => { fs.mkdirSync(path.join(res, d), {recursive: true}); fs.copyFileSync(at(from), path.join(res, d, f)); };
  put('mipmap-xxxhdpi', 'ic_launcher.png', 'icons/app-1024.png'); put('mipmap-xxxhdpi', 'ic_launcher_round.png', 'icons/app-1024.png'); put('mipmap-xxxhdpi', 'ic_launcher_foreground.png', 'icons/foreground-432.png');
  fs.mkdirSync(path.join(res, 'mipmap-anydpi-v26'), {recursive: true});
  for (const n of ['ic_launcher', 'ic_launcher_round']) fs.writeFileSync(path.join(res, 'mipmap-anydpi-v26', n + '.xml'), '<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/ground"/><foreground android:drawable="@mipmap/ic_launcher_foreground"/></adaptive-icon>\n');
  fs.rmSync(path.join(res, 'values/ic_launcher_background.xml'), {force: true});
  fs.writeFileSync(path.join(res, 'values/ground.xml'), `<?xml version="1.0" encoding="utf-8"?>\n<resources><color name="ground">${project.colour}</color></resources>\n`);
  // The opening screen: our colour, then the app.
  const splash = ['drawable', 'drawable-v21'].map(d => path.join(res, d)).filter(d => fs.existsSync(d));
  for (const d of splash) { for (const f of ['splash.png', 'launch_background.xml']) fs.rmSync(path.join(d, f), {force: true}); fs.writeFileSync(path.join(d, flutter ? 'launch_background.xml' : 'splash.xml'), '<?xml version="1.0" encoding="utf-8"?>\n<layer-list xmlns:android="http://schemas.android.com/apk/res/android"><item android:drawable="@color/ground"/></layer-list>\n'); }
  change(at('android/app/src/main/AndroidManifest.xml'), /android:label="[^"]*"/, `android:label="${project.name.replace(/&/g, '&amp;').replace(/"/g, '&quot;')}"`);
  // Signing: the private upload key when the build has it, else the public test key (installs, but never for a store).
  const test = {file: at('tool/test-key.bin'), pass: 'test-key', alias: 'test'}, key = process.env.KEYSTORE ? {file: process.env.KEYSTORE, pass: null, alias: process.env.KEYSTORE_ALIAS || 'upload'} : test;
  const pass = key.pass ? JSON.stringify(key.pass) : 'System.getenv("KEYSTORE_PASSWORD")';
  if (flutter) {
    const g = at('android/app/build.gradle.kts');
    change(g, /\n(\s*)buildTypes \{/, `\n    signingConfigs { create("ours") { storeFile = file(${JSON.stringify(key.file)}); storePassword = ${pass}; keyAlias = "${key.alias}"; keyPassword = ${pass} } }\n$1buildTypes {`);
    change(g, 'signingConfigs.getByName("debug")', 'signingConfigs.getByName("ours")');
  } else {
    const g = at('android/app/build.gradle');
    change(g, /versionCode \d+/, `versionCode ${build}`); change(g, /versionName "[^"]*"/, `versionName "${version}"`);
    change(g, /\n(\s*)buildTypes \{\s*release \{/, `\n    signingConfigs { ours { storeFile file(${JSON.stringify(key.file)}); storePassword ${pass}; keyAlias "${key.alias}"; keyPassword ${pass} } }\n$1buildTypes {\n        release {\n            signingConfig signingConfigs.ours`);
  }
  console.log(`android ${version} (${build}), signed with the ${process.env.KEYSTORE ? 'upload' : 'public test'} key`);
} else if (what === 'ios') {
  const app = at(flutter ? 'ios/Runner' : 'ios/App/App'), icons = path.join(app, 'Assets.xcassets/AppIcon.appiconset');
  fs.rmSync(icons, {recursive: true}); fs.mkdirSync(icons); fs.copyFileSync(at('icons/app-1024.png'), path.join(icons, 'app.png'));
  fs.writeFileSync(path.join(icons, 'Contents.json'), JSON.stringify({images: [{idiom: 'universal', platform: 'ios', size: '1024x1024', filename: 'app.png'}], info: {author: 'xcode', version: 1}}));
  const plist = path.join(app, 'Info.plist');
  change(plist, /(<key>CFBundleDisplayName<\/key>\s*<string>)[^<]*/, `$1${project.name.replace(/&/g, '&amp;').replace(/</g, '&lt;')}`);
  if (!read(plist).includes('ITSAppUsesNonExemptEncryption')) change(plist, /<dict>/, '<dict>\n\t<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>');
  const pbx = at(flutter ? 'ios/Runner.xcodeproj/project.pbxproj' : 'ios/App/App.xcodeproj/project.pbxproj');
  if (!flutter) { change(pbx, /MARKETING_VERSION = [^;]+;/g, `MARKETING_VERSION = ${version};`); change(pbx, /CURRENT_PROJECT_VERSION = [^;]+;/g, `CURRENT_PROJECT_VERSION = ${build};`); }
  console.log(`ios ${version} (${build})`);
} else throw Error('android or ios?');
