const {chromium}=require('playwright');const fs=require('fs');
const page0=fs.readFileSync('page.html','utf8');
const wrap=`<!doctype html><html><head><meta charset=utf8><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover"></head><body>${page0}</body></html>`;
// The "server" lives in node so it survives reloads and can be edited by "Claude".
let fired=[],fireErr=null;const fire=(...a)=>{if(fireErr)return fireErr;fired.push(a);return null;};
const store={items:{},asks:{},msgs:{},jots:{},meta:{}};let mode='ok',log=[],pages=new Set();
const seed=()=>{store.items={a:{title:'Corkboard depth',summary:'Shadows from one light, prints curling while they develop.',area:'Corkboard',when:'now',status:'idea',who:'claude',size:'M',order:1,plan:'One\nTwo\nThree',limits:'L1',consider:'',finish:'F'},
 b:{title:'Hold to compare',summary:'See the photo the phone took.',area:'Prints',when:'r27',status:'idea',who:'claude',size:'S',order:2,plan:'P'},
 c:{title:'Look at Neon 800T at night',summary:'Lamps glow red.',area:'Film looks',when:'now',status:'check',who:'you',order:3}};
 store.asks={q:{item:'a',q:'How strong should the shadows be?',options:[{label:'Soft',note:'Like now, a bit deeper'},{label:'Strong'}],pick:'Soft'}};store.msgs={};store.jots={};store.meta={config:{name:'Test planner',groups:[{key:'now',name:'Next update',blurb:'Fixes'},{key:'r27',name:'2.7',blurb:''}],areas:['Corkboard','Prints','Film looks'],devices:['Pixel','iPhone'],versions:['1.2','1.1'],send:'trig_test',since:'2026-01-01T00:00:00Z'}};};seed();
const push=async c=>{for(const p of pages)await p.evaluate(([c,d])=>window.__snap?.(c,d),[c,store[c]]).catch(()=>{});};
const deep=(a,b)=>{for(const k in b)if(b[k]&&typeof b[k]=='object'&&!Array.isArray(b[k])&&a[k]&&typeof a[k]=='object')deep(a[k],b[k]);else a[k]=b[k];return a;};
const init=()=>{const subs={};const mk=(id,d)=>({id,exists:d!==undefined,data:()=>d&&Object.freeze(structuredClone(d)),metadata:{}});
 window.__snap=(c,d)=>(subs[c]||[]).forEach(f=>f.next({docs:Object.entries(d).map(([i,x])=>mk(i,x)),metadata:{fromCache:false}}));
 window.__kill=code=>{for(const c in subs){const l=subs[c];subs[c]=[];l.forEach(f=>f.err({code}))}};
 const db={collection:c=>({limit(){return this},onSnapshot(next,err){const f={next,err};(subs[c]=subs[c]||[]).push(f);window.__get(c).then(d=>window.__snap(c,d));return()=>{subs[c]=subs[c].filter(x=>x!==f)}},
  doc:id=>({set:d=>window.__w('set',c,id,d).then(r=>{if(r)throw{code:r}}),update:d=>window.__w('update',c,id,d).then(r=>{if(r)throw{code:r}}),get:async()=>{const d=await window.__get(c);return mk(id,d[id])}})})};
 window.claude={use:async n=>n==='db'?db:n==='mcp'&&!window.__nomcp?{callTool:async(s,t,i)=>{const r=await window.__fire(s,t,i);if(r)throw{code:r};return{}}}:null};};
let ok;
/* The send button: one tap wakes Claude, with everything saved first; no way through offers the copied message. */
async function sending(p,bg){const W=ms=>p.waitForTimeout(ms),b='#list button:text-is("Send to Claude")';
 fireErr='tool_error';await p.click(b);await W(500);ok('failed send says so',(await p.textContent('#toast')).includes('Copy instead')&&!store.meta.sent,store.meta.sent);fireErr=null;
 await p.click(b);await p.click(b).catch(()=>{});await W(700);const[s,t,i]=fired[0]||[];
 const due=Date.parse(i.run_once_at)-Date.now();ok('sent once',fired.length===1&&s==='Claude Code Remote'&&t==='update_trigger'&&i.trigger_id==='trig_test'&&i.enabled===true,fired);ok('timed for a coming whole minute',due>5e3&&due<8e4&&/:00Z$/.test(i.run_once_at),i);
 ok('says what',/Fix first, 1 open bug: Board jumps/.test(store.meta.sent?.text)&&/Build: Corkboard/.test(store.meta.sent?.text)&&/Show me before pushing\. one build/.test(store.meta.sent?.text),store.meta.sent?.text);
 ok('sent is kept',store.meta.sent?.ids.includes(bg[0]));ok('push and note are for one send',!store.meta.batch.note&&!store.meta.batch.after,store.meta.batch);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/ssent.png'});
 ok('nothing left to send',await p.isVisible('#list button:text-is("Send again")')&&!await p.isVisible('#sendb'));
 store.asks.q.answer='Soft';store.asks.q.answeredAt=new Date(Date.now()+1000).toISOString();await push('asks');await W(200);ok('an answer can be sent',(await p.textContent('#list')).includes('1 answer from you')&&await p.isVisible(b));}
/* Sending again says what is chosen now, never an old "push". */
async function again(ctx,open){seed();store.items.goer={title:'Build me',status:'go',who:'claude',when:'next',order:1,goAt:'2026-12-01T00:00:00Z'};store.meta.batch={after:'Push when it’s ready'};const p=await open(ctx),W=ms=>p.waitForTimeout(ms);await W(400);await p.click('#tabs >> text=For Claude');await W(150);
 await p.locator('[data-fk=send]').first().click();await W(700);ok('push was chosen once',/Push when it/.test(store.meta.sent?.text),store.meta.sent);await p.locator('[data-fk=send]').first().click();await W(700);ok('sent again without the old push',/Show me before pushing/.test(store.meta.sent?.text),store.meta.sent);await p.close();pages.delete(p);}
/* Skills: everything Claude can be set to work on, and a Start that wakes the project's session. */
async function skills(ctx,open){seed();const p=await open(ctx),W=ms=>p.waitForTimeout(ms);await W(400);await p.click('#tabs >> text=Skills');await W(150);
 ok('five skills, also when empty',await p.evaluate(()=>['Try-out','Deep dive','Brainstorm','Spar','Finish'].every(t=>[...document.querySelectorAll('#list .head')].some(x=>x.textContent.startsWith(t)))));
 const d=n=>({title:'Dive '+n,why:'It still stutters.',prompt:n===2?'Make it fast.':'/deep-dive Make it fast '+n,ideas:['Huge boards']});
 store.meta.deepdive=d(9);await push('meta');await W(200);ok('an older planner still shows its one dive',(await p.textContent('#list')).includes('Dive 9'));
 store.meta.skills={dive:[d(1),d(2),d(3)],brainstorm:[{title:'The first five minutes',why:'Few ideas there.',prompt:'What a new person meets'}],spar:[],at:'2026-12-01T00:00:00Z',by:'claude'};await push('meta');await W(200);
 const t=await p.textContent('#list');ok('three dives and a brainstorm',['Dive 1','Dive 2','Dive 3','The first five minutes'].every(x=>t.includes(x))&&!t.includes('Dive 9'),t);ok('what waits to be tried is counted',/\d+ things? to try/.test(t),t);
 ok('prompt folded',!await p.isVisible('.dive .prompt'));const c=p.locator('.dive',{hasText:'Dive 2'});await c.locator('summary').click();ok('prompt can be read, with its command',(await c.locator('.prompt').textContent())==='/deep-dive Make it fast.');
 await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sskills.png',fullPage:true});
 const calls=async()=>fired.length,n0=await calls();await c.locator('.top .b').click();await W(100);ok('one tap only asks',await calls()===n0&&(await c.locator('.top .b').textContent())==='Tap again to start');
 await c.locator('.top .b').click();await W(500);ok('two taps wake the session',await calls()===n0+1,await calls());ok('what was started is written down',store.meta.run?.text==='/deep-dive Make it fast.'&&store.meta.run.skill==='dive'&&store.meta.run.startedAt===null,store.meta.run);ok('the next batch is left alone',!store.meta.sent?.text?.includes('deep-dive'));
 const own=p.locator('.own',{has:p.locator('[aria-label^="Spar"]')});await own.locator('.b').click();ok('own words: empty starts nothing',(await own.locator('.b').textContent())==='Start');await own.locator('textarea').fill('the intro is meh');await own.locator('.b').click();await own.locator('.b').click();await W(500);ok('own words are sent',store.meta.run?.text==='/spar the intro is meh',store.meta.run);ok('and cleared after',await p.locator('[aria-label^="Spar"]').inputValue()==='');
 await p.close();pages.delete(p);}
/* For you: what needs doing on top; news below, gone once seen. */
async function forYou(ctx,open){const at='2026-12-01T00:00:00Z';seed();store.items.b.claudeAt=at;store.items.b.claudeNote='Works in the print view too.';
 store.asks.q2={item:'a',q:'And the light?',options:[{label:'Left'},{label:'Right'}],pick:'Left'};
 const p=await open(),W=ms=>p.waitForTimeout(ms),L=()=>p.textContent('#list');await p.click('#tabs >> text=For you');await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/syou.png',fullPage:true});
 let x=await L();ok('order',x.indexOf('Questions')<x.indexOf('Try these')&&x.indexOf('Try these')<x.indexOf('News from Claude'),x);
 ok('one question at a time',await p.locator('#list .ask').count()===1&&x.includes('1 more after this'));const q=await p.textContent('.ask h3');await p.click('text=Skip for now');await W(150);ok('skip',await p.textContent('.ask h3')!==q);
 await p.click('text=pick for all 2');await W(500);ok('all picks',store.asks.q.answer==='Soft'&&store.asks.q2.answer==='Left');
 await p.click('#list button:text-is("Not right")');await W(400);ok('not right goes to Claude',store.items.c.status==='go'&&store.items.c.who==='claude'&&await p.isVisible('#sheet'));await p.click('.done');
 await W(1800);ok('news stays while you read',(await L()).includes('News from Claude')&&!store.items.b.seenAt);await p.click('#tabs >> text=Ideas');await W(400);ok('news seen',!!store.items.b.seenAt);await p.click('#tabs >> text=For you');await W(150);ok('news gone',!(await L()).includes('News from Claude'),await L());
 for(const k of['a','b'])Object.assign(store.items[k],{claudeAt:'2030-01-01T00:00:00Z',claudeNote:'More'});store.items.a.status='idea';await push('items');await W(200);await p.click('text=Got it, all 2');await W(500);ok('all news cleared at once',!!store.items.a.seenAt&&store.items.a.seenAt!==undefined);
 pages.delete(p);await p.close();}
/* Every theme: contrast of the pairs that carry text, and pictures. */
async function themes(br){const dir='themes/';for(const f of fs.readdirSync(dir)){const both=/prefers-color-scheme/.test(fs.readFileSync(dir+f,'utf8')),bg=[];for(const scheme of['light','dark']){seed();store.items.b.claudeAt='2026-12-01T00:00:00Z';
 const c=await br.newContext({viewport:{width:390,height:800},colorScheme:scheme});await c.route('https://x.test/**',r=>r.fulfill({contentType:'text/html',body:wrap.replace(/<style id="theme">.*?<\/style>/s,()=>'<style id="theme">'+fs.readFileSync(dir+f,'utf8')+'</style>')}));
 await c.exposeFunction('__get',c=>store[c]);await c.exposeFunction('__w',async()=>null);await c.exposeFunction('__fire',fire);await c.addInitScript(init);const p=await c.newPage();await p.goto('https://x.test/');await p.waitForTimeout(700);
 const low=await p.evaluate(()=>{const lum=x=>{const n=parseInt(x.slice(1),16);return[16,8,0].map(s=>(n>>s&255)/255).map(v=>v<=.03928?v/12.92:((v+.055)/1.055)**2.4).reduce((a,v,i)=>a+v*[.2126,.7152,.0722][i],0)},out=[];
  for(const el of[document.body,document.querySelector('header')]){const g=getComputedStyle(el),v=k=>g.getPropertyValue('--'+k).trim();for(const[a,b]of el.tagName==='HEADER'?[['ink','bg'],['soft','bg'],['mark','bg'],['ok','bg'],['warn','bg']]:[['ink','bg'],['ink','card'],['soft','bg'],['soft','card'],['pen','card'],['pen','pen-bg'],['mark','card'],['ok','card'],['ok','bg'],['warn','warn-bg'],['ink','ok-bg'],['btn-ink','btn']]){
   const h=x=>x.length===4?'#'+[...x.slice(1)].map(c=>c+c).join(''):x,[x,y]=[lum(h(v(a))),lum(h(v(b)))].sort((m,n)=>n-m),r=(x+.05)/(y+.05);if(!(r>=4.5))out.push(el.tagName+' '+a+'/'+b+' '+r.toFixed(2));}}
  if(document.documentElement.scrollWidth>innerWidth)out.push('too wide');return out;});
 ok('theme '+f+' '+scheme,!low.length,low);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/t-'+f.replace('.css','')+'-'+scheme+'.png'});bg.push(await p.evaluate(()=>getComputedStyle(document.body).backgroundColor));await c.close();}ok('its own colours day and night '+f,(bg[0]===bg[1])!==both,bg);}}
(async()=>{const br=await chromium.launch();let fail=0;ok=(n,c,x)=>{console.log(c?'ok  ':'FAIL',n,c?'':JSON.stringify(x));if(!c)fail++;};
 if(process.argv[2]==='themes'){await themes(br);await br.close();return console.log('fails',fail);}
 const ctx=await br.newContext({viewport:{width:390,height:800},hasTouch:true,isMobile:true,deviceScaleFactor:2});
 await ctx.route('https://x.test/**',r=>r.fulfill({contentType:'text/html',body:wrap}));
 await ctx.exposeFunction('__get',c=>store[c]);
 await ctx.exposeFunction('__w',async(op,c,id,d)=>{log.push([op,c,id,d]);await new Promise(r=>setTimeout(r,80));if(mode!=='ok'&&mode!=='landed')return mode;
   if(op==='update'){if(!store[c][id])return'invalid_argument';deep(store[c][id],d);}else store[c][id]=structuredClone(d);if(mode==='landed')return'unavailable';push(c);return null;});
 await ctx.exposeFunction('__fire',fire);await ctx.addInitScript(init);
 const open=async()=>{const p=await ctx.newPage();p.setDefaultTimeout(3000);p.on('pageerror',e=>{ok('page error '+e.message,false)});p.on('console',m=>m.type()==='error'&&!/font|ERR_/i.test(m.text())&&console.log('console',m.text()));pages.add(p);await p.goto('https://x.test/');await p.waitForTimeout(500);return p;};
 const st=p=>p.textContent('#status span');const W=(p,ms)=>p.waitForTimeout(ms);
 let p=await open();ok('opens saved',await st(p)==='Saved',await st(p));
 await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s1.png'});
 // answer a question + undo
 await p.click('.opt >> nth=1');await W(p,300);ok('answer saved',store.asks.q.answer==='Strong');await p.click('#toast button');await W(p,300);ok('undo answer',store.asks.q.answer===null,store.asks.q);
 await p.click('#tabs >> text=Ideas');await W(p,100);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s2.png'});
 await p.click('.go >> nth=0');await W(p,300);ok('go',store.items.a.status==='go');
 await p.click('.open >> nth=0');await W(p,300);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s3.png',fullPage:true});
 // type in a point while claude changes the same list
 const pts=p.locator('.sec:has(h2:text-is("Plan")) .pt textarea');
 await pts.nth(1).click();await p.keyboard.press('End');await p.keyboard.type(' more',{delay:40});
 store.items.a.plan='One\nTwo\nThree\nClaude four';await push('items');
 await p.keyboard.type(' words',{delay:40});ok('focus kept',await pts.nth(1).inputValue()==='Two more words',await pts.nth(1).inputValue());
 await W(p,1300);ok('merged both',store.items.a.plan.split('\n').sort().join()===['One','Two more words','Three','Claude four'].sort().join(),store.items.a.plan);
 await p.keyboard.type('!');await W(p,1100);ok('still both after more typing',store.items.a.plan.includes('Claude four')&&store.items.a.plan.includes('words!'),store.items.a.plan);
 await p.keyboard.press('Enter');await p.keyboard.type('New point');await W(p,1100);ok('enter splits',store.items.a.plan.includes('Two more words!\nNew point'),store.items.a.plan);
 await p.keyboard.press('Home');await p.keyboard.press('Backspace');await W(p,1100);ok('backspace joins',store.items.a.plan.includes('words!New point'),store.items.a.plan);
 // title conflict
 const ti=p.locator('.title textarea');await ti.click();await p.keyboard.press('End');await p.keyboard.type('X');store.items.a.title='Claude title';await push('items');await W(p,1300);
 ok('title kept mine',store.items.a.title==='Corkboard depthX',store.items.a.title);ok('other version kept',Object.values(store.msgs).some(m=>m.text.includes('Claude title')),store.msgs);
 // failing saves, reload, recover
 mode='unavailable';await ti.click();await p.keyboard.press('End');await p.keyboard.type('Y');await W(p,1500);ok('says kept',await st(p)==='Kept on this device',await st(p));
 await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s4.png'});
 pages.delete(p);await p.close();p=await open();await W(p,300);ok('draft survives reload',(await p.evaluate(()=>Object.keys(localStorage).filter(k=>k.startsWith('drm.o:')).length))===1);
 mode='ok';await p.click('#status');await W(p,600);ok('sent after recovery',store.items.a.title==='Corkboard depthXY',store.items.a.title);ok('saved again',await st(p)==='Saved',await st(p));
 // write lands but reports failure, keep typing
 await p.click('#tabs >> text=Ideas');await p.click('.open >> nth=0');mode='landed';const lm=p.locator('.sec:has(h2:text-is("Limits")) .pt textarea').first();await lm.click();await p.keyboard.press('End');await p.keyboard.type('abc');await W(p,900);await push('items');mode='ok';await p.keyboard.type('def');await W(p,4500);
 ok('no duplicate after half failure',store.items.a.limits==='L1abcdef',store.items.a.limits);
 // listener dies
 await p.evaluate(()=>window.__kill('unavailable'));await W(p,200);store.items.b.title='Changed while gone';await W(p,3600);await p.click('.back');await W(p,200);ok('resubscribed',(await p.textContent('#list')).includes('Changed while gone'));
 // jot + split + offline
 mode='unavailable';await p.click('#jot');await p.keyboard.type('- first thing\n- second thing');await W(p,100);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s5.png'});await p.click('text=Add as 2 notes');await p.click('.done');await p.click('#tabs >> text=For Claude');await W(p,200);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s6.png'});
 ok('notes visible while failing',(await p.locator('#list .card:has-text("Make it an idea")').count())===2);mode='ok';await p.click('#status');await W(p,600);ok('notes saved',Object.keys(store.jots).length===2,store.jots);
 const nt=p.locator('#list .card:has-text("Make it an idea") textarea').first();await nt.click();await p.keyboard.press('End');await p.keyboard.type(' edited');store.jots.zz={text:'other',state:'new',at:'2027-01-01T00:00:00Z'};await push('jots');await p.keyboard.type(' ok');await W(p,900);ok('edit during insert',Object.values(store.jots).some(j=>j.text==='first thing edited ok'),store.jots);
 // draft
 await p.evaluate(()=>document.activeElement.blur());await W(p,150);
 await p.click('#jot');await p.keyboard.type('half');await p.click('.done');await W(p,100);ok('draft shown',(await p.textContent('#jot')).includes('half'));await p.reload();await W(p,500);ok('draft after reload',(await p.textContent('#jot')).includes('half'));
 await p.click('#tabs >> text=For Claude');await p.click('text=Make it an idea >> nth=0');await W(p,400);ok('note became idea',Object.values(store.items).some(i=>i.fromYou));
 await p.click('.sec .chip >> nth=0');await W(p,100);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s7.png'});await p.click('#sheet .main');await W(p,400);ok('message on idea',Object.values(store.msgs).some(m=>m.text.startsWith('Show me options')));
 // claude deletes a doc being edited
 const id=Object.keys(store.items).find(k=>store.items[k].fromYou);await p.locator('.sum textarea').click();await p.keyboard.type('precious words');delete store.items[id];await push('items');await W(p,1300);ok('words rescued',Object.values(store.jots).some(j=>j.text.includes('precious words')),store.jots);
 await p.goto('https://x.test/');await W(p,400);await p.click('#tabs >> text=For Claude');await W(p,200);await p.fill('#list .box textarea','one build');await W(p,1000);ok('batch note',store.meta.batch?.note==='one build',store.meta);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s8.png'});
 for(const w of [360,390,720]){await p.setViewportSize({width:w,height:800});for(const t of['For you','For Claude','Ideas','Bugs','Done']){await p.click('#tabs >> text='+t);await W(p,60);const o=await p.evaluate(()=>document.documentElement.scrollWidth-innerWidth);if(o>0)ok('overflow '+w+t,false,o);}}
 // bugs
 await p.setViewportSize({width:390,height:800});await p.click('#tabs >> text=Bugs');await p.click('text=Report a bug');await W(p,100);await p.keyboard.type('Board jumps when I let go\nIt should stay');await p.click('#sheet .chip:text-is("Can’t use it")');await p.click('#sheet .chip:text-is("Sometimes")');await p.click('#sheet .chip:text-is("Pixel")');await p.fill('#sheet .rep textarea','Error: x\n at y');await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug1.png'});
 await p.click('#sheet .main');await W(p,500);let bg=Object.entries(store.items).find(([,i])=>i.kind==='bug');ok('bug reported',bg&&bg[1].title==='Board jumps when I let go'&&bg[1].summary==='It should stay'&&bg[1].sev==='3'&&bg[1].often==='Sometimes'&&bg[1].device==='Pixel'&&bg[1].version==='1.2'&&bg[1].report.includes('at y'),bg);
 ok('note draft untouched',await p.evaluate(()=>JSON.parse(localStorage['drm.drafts'])._?.text)==='half');ok('ready for another',await p.inputValue('#sheet textarea')===''&&(await p.textContent('#sheet .main'))==='Report bug');await p.click('.done');await W(p,150);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug2.png'});
 await p.click('#list button:text-is("Not now")');await W(p,300);ok('bug put off',store.items[bg[0]].later===true);await p.click('#tabs >> text=For Claude');await W(p,150);ok('put off bug stays home',!(await p.textContent('#list')).includes('1 bug'));await p.click('#tabs >> text=Bugs');await p.click('#list button:text-is("Fix it now")');await W(p,300);await p.click('#tabs >> text=For Claude');await W(p,150);ok('open bug goes along by itself',(await p.textContent('#list')).includes('1 bug to fix first'));
 await sending(p,bg);
 store.items[bg[0]].status='check';store.items[bg[0]].cause='A timer';await push('items');await p.click('#tabs >> text=Bugs');await p.click('.open >> nth=0');await W(p,200);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug3.png',fullPage:true});
 await p.selectOption('select[aria-label="How bad"]','1');await W(p,300);ok('severity saved',store.items[bg[0]].sev==='1');
 await p.click('#detail button:text-is("Not right")');await W(p,400);ok('bug reopened',store.items[bg[0]].status==='idea'&&store.items[bg[0]].back===1&&Object.values(store.msgs).some(m=>m.item===bg[0]));await p.click('.done');await p.click('.back');
 await p.click('#tabs >> text=Ideas');await W(p,100);ok('bugs stay out of ideas',!(await p.textContent('#list')).includes('Board jumps'));
 const n0=log.length;await W(p,2500);ok('no idle writes',log.length===n0);
 await p.close();pages.delete(p);await forYou(ctx,open);await again(ctx,open);await skills(ctx,open);await ctx.close();pages.clear();seed();
 const c2=await br.newContext({viewport:{width:1280,height:800},colorScheme:'dark'});await c2.route('https://x.test/**',r=>r.fulfill({contentType:'text/html',body:wrap}));await c2.exposeFunction('__get',c=>store[c]);await c2.exposeFunction('__w',async()=>null);await c2.exposeFunction('__fire',fire);await c2.addInitScript(init);
 const d=await c2.newPage();d.on('pageerror',e=>ok('err '+e.message,false));await d.goto('https://x.test/#i/a');await W(d,500);await d.screenshot({path:(process.env.SHOTS||'/tmp')+'/s9.png'});
 await br.close();console.log('fails',fail);})();
