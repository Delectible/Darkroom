const {chromium}=require('playwright');const fs=require('fs');
const page0=fs.readFileSync('page.html','utf8');
const wrap=`<!doctype html><html><head><meta charset=utf8><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover"></head><body>${page0}</body></html>`;
// The "server" lives in node so it survives reloads and can be edited by "Claude".
const store={items:{},asks:{},msgs:{},jots:{},meta:{}};let mode='ok',log=[],pages=new Set();
const seed=()=>{store.items={a:{title:'Corkboard depth',summary:'Shadows from one light, prints curling while they develop.',area:'Corkboard',when:'now',status:'idea',who:'claude',size:'M',order:1,plan:'One\nTwo\nThree',limits:'L1',consider:'',finish:'F'},
 b:{title:'Hold to compare',summary:'See the photo the phone took.',area:'Prints',when:'r27',status:'idea',who:'claude',size:'S',order:2,plan:'P'},
 c:{title:'Look at Neon 800T at night',summary:'Lamps glow red.',area:'Film looks',when:'now',status:'check',who:'you',order:3}};
 store.asks={q:{item:'a',q:'How strong should the shadows be?',options:[{label:'Soft',note:'Like now, a bit deeper'},{label:'Strong'}],pick:'Soft'}};store.msgs={};store.jots={};store.meta={config:{name:'Test planner',groups:[{key:'now',name:'Next update',blurb:'Fixes'},{key:'r27',name:'2.7',blurb:''}],areas:['Corkboard','Prints','Film looks'],devices:['Pixel','iPhone'],versions:['1.2','1.1']}};};seed();
const push=async c=>{for(const p of pages)await p.evaluate(([c,d])=>window.__snap?.(c,d),[c,store[c]]).catch(()=>{});};
const deep=(a,b)=>{for(const k in b)if(b[k]&&typeof b[k]=='object'&&!Array.isArray(b[k])&&a[k]&&typeof a[k]=='object')deep(a[k],b[k]);else a[k]=b[k];return a;};
const init=()=>{const subs={};const mk=(id,d)=>({id,exists:d!==undefined,data:()=>d&&Object.freeze(structuredClone(d)),metadata:{}});
 window.__snap=(c,d)=>(subs[c]||[]).forEach(f=>f.next({docs:Object.entries(d).map(([i,x])=>mk(i,x)),metadata:{fromCache:false}}));
 window.__kill=code=>{for(const c in subs){const l=subs[c];subs[c]=[];l.forEach(f=>f.err({code}))}};
 const db={collection:c=>({limit(){return this},onSnapshot(next,err){const f={next,err};(subs[c]=subs[c]||[]).push(f);window.__get(c).then(d=>window.__snap(c,d));return()=>{subs[c]=subs[c].filter(x=>x!==f)}},
  doc:id=>({set:d=>window.__w('set',c,id,d).then(r=>{if(r)throw{code:r}}),update:d=>window.__w('update',c,id,d).then(r=>{if(r)throw{code:r}}),get:async()=>{const d=await window.__get(c);return mk(id,d[id])}})})};
 window.claude={use:async n=>n==='db'?db:null};};
(async()=>{const br=await chromium.launch();let fail=0;const ok=(n,c,x)=>{console.log(c?'ok  ':'FAIL',n,c?'':JSON.stringify(x));if(!c)fail++;};
 const ctx=await br.newContext({viewport:{width:390,height:800},hasTouch:true,isMobile:true,deviceScaleFactor:2});
 await ctx.route('https://x.test/**',r=>r.fulfill({contentType:'text/html',body:wrap}));
 await ctx.exposeFunction('__get',c=>store[c]);
 await ctx.exposeFunction('__w',async(op,c,id,d)=>{log.push([op,c,id,d]);await new Promise(r=>setTimeout(r,80));if(mode!=='ok'&&mode!=='landed')return mode;
   if(op==='update'){if(!store[c][id])return'invalid_argument';deep(store[c][id],d);}else store[c][id]=structuredClone(d);if(mode==='landed')return'unavailable';push(c);return null;});
 await ctx.addInitScript(init);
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
 mode='unavailable';await p.click('#jot');await p.keyboard.type('- first thing\n- second thing');await W(p,100);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s5.png'});await p.click('text=Add as 2 notes');await p.click('.done');await p.click('#tabs >> text=Notes');await W(p,200);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s6.png'});
 ok('notes visible while failing',(await p.locator('#list .card').count())===2);mode='ok';await p.click('#status');await W(p,600);ok('notes saved',Object.keys(store.jots).length===2,store.jots);
 const nt=p.locator('#list textarea').first();await nt.click();await p.keyboard.press('End');await p.keyboard.type(' edited');store.jots.zz={text:'other',state:'new',at:'2027-01-01T00:00:00Z'};await push('jots');await p.keyboard.type(' ok');await W(p,900);ok('edit during insert',Object.values(store.jots).some(j=>j.text==='first thing edited ok'),store.jots);
 // draft
 await p.evaluate(()=>document.activeElement.blur());await W(p,150);
 await p.click('#jot');await p.keyboard.type('half');await p.click('.done');await W(p,100);ok('draft shown',(await p.textContent('#jot')).includes('half'));await p.reload();await W(p,500);ok('draft after reload',(await p.textContent('#jot')).includes('half'));
 await p.click('#tabs >> text=Notes');await p.click('text=Make it an idea >> nth=0');await W(p,400);ok('note became idea',Object.values(store.items).some(i=>i.fromYou));
 await p.click('.sec .chip >> nth=0');await W(p,100);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s7.png'});await p.click('#sheet .main');await W(p,400);ok('message on idea',Object.values(store.msgs).some(m=>m.text.startsWith('Show me options')));
 // claude deletes a doc being edited
 const id=Object.keys(store.items).find(k=>store.items[k].fromYou);await p.locator('.sum textarea').click();await p.keyboard.type('precious words');delete store.items[id];await push('items');await W(p,1300);ok('words rescued',Object.values(store.jots).some(j=>j.text.includes('precious words')),store.jots);
 await p.goto('https://x.test/');await W(p,400);await p.click('#tabs >> text=Batch');await W(p,200);await p.fill('#list .box textarea','one build');await W(p,1000);ok('batch note',store.meta.batch?.note==='one build',store.meta);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/s8.png'});
 for(const w of [360,390,720]){await p.setViewportSize({width:w,height:800});for(const t of['For you','Ideas','Bugs','Notes','Batch','Done']){await p.click('#tabs >> text='+t);await W(p,60);const o=await p.evaluate(()=>document.documentElement.scrollWidth-innerWidth);if(o>0)ok('overflow '+w+t,false,o);}}
 // bugs
 await p.setViewportSize({width:390,height:800});await p.click('#tabs >> text=Bugs');await p.click('text=Report a bug');await W(p,100);await p.keyboard.type('Board jumps when I let go\nIt should stay');await p.click('#sheet .chip:text-is("Can’t use it")');await p.click('#sheet .chip:text-is("Sometimes")');await p.click('#sheet .chip:text-is("Pixel")');await p.fill('#sheet .rep textarea','Error: x\n at y');await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug1.png'});
 await p.click('#sheet .main');await W(p,500);let bg=Object.entries(store.items).find(([,i])=>i.kind==='bug');ok('bug reported',bg&&bg[1].title==='Board jumps when I let go'&&bg[1].summary==='It should stay'&&bg[1].sev==='3'&&bg[1].often==='Sometimes'&&bg[1].device==='Pixel'&&bg[1].version==='1.2'&&bg[1].report.includes('at y'),bg);
 ok('note draft untouched',await p.evaluate(()=>JSON.parse(localStorage['drm.drafts'])._?.text)==='half');ok('ready for another',await p.inputValue('#sheet textarea')===''&&(await p.textContent('#sheet .main'))==='Report bug');await p.click('.done');await W(p,150);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug2.png'});
 await p.click('#list .go');await W(p,300);ok('bug in batch',store.items[bg[0]].status==='go');await p.click('#tabs >> text=Batch');await W(p,150);ok('batch counts bug',(await p.textContent('#list')).includes('1 bug'));
 store.items[bg[0]].status='check';store.items[bg[0]].cause='A timer';await push('items');await p.click('#tabs >> text=Bugs');await p.click('.open >> nth=0');await W(p,200);await p.screenshot({path:(process.env.SHOTS||'/tmp')+'/sbug3.png',fullPage:true});
 await p.selectOption('select[aria-label="How bad"]','1');await W(p,300);ok('severity saved',store.items[bg[0]].sev==='1');
 await p.click('#detail button:text-is("Still happens")');await W(p,400);ok('bug reopened',store.items[bg[0]].status==='idea'&&store.items[bg[0]].back===1&&Object.values(store.msgs).some(m=>m.item===bg[0]));await p.click('.done');await p.click('.back');
 await p.click('#tabs >> text=Ideas');await W(p,100);ok('bugs stay out of ideas',!(await p.textContent('#list')).includes('Board jumps'));
 const n0=log.length;await W(p,2500);ok('no idle writes',log.length===n0);
 await ctx.close();pages.clear();seed();
 const c2=await br.newContext({viewport:{width:1280,height:800},colorScheme:'dark'});await c2.route('https://x.test/**',r=>r.fulfill({contentType:'text/html',body:wrap}));await c2.exposeFunction('__get',c=>store[c]);await c2.exposeFunction('__w',async()=>null);await c2.addInitScript(init);
 const d=await c2.newPage();d.on('pageerror',e=>ok('err '+e.message,false));await d.goto('https://x.test/#i/a');await W(d,500);await d.screenshot({path:(process.env.SHOTS||'/tmp')+'/s9.png'});
 await br.close();console.log('fails',fail);})();
