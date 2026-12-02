const {chromium}=require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const fs=require('fs');const path=require('path');
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 const page=await browser.newPage({viewport:{width:1160,height:1000},deviceScaleFactor:1});
 const errors=[];page.on('pageerror',e=>errors.push(String(e)));
 await page.goto('file:///N:/apps/GamejamWenzhou/build/map_window_review.html');
 const frame=page.frameLocator('iframe');await frame.locator('[data-play]').waitFor({state:'visible'});
 await page.waitForTimeout(800);
 if(!await frame.locator('[data-play]').isEnabled())throw Error('Images not ready');
 const f=page.frames().find(f=>f.parentFrame());
 const out='N:/apps/GamejamWenzhou/build/map_window_review';fs.mkdirSync(out,{recursive:true});
 for(let i=0;i<3;i++){
  await f.evaluate(i=>document.querySelectorAll('#map-window-entry [data-variant]').forEach((s,j)=>s.hidden=i!==j),i);
  const canvas=frame.locator('section:not([hidden]) canvas');
  if(i===0)await canvas.screenshot({path:path.join(out,'initial.png')});
  await frame.locator('section:not([hidden]) .mw-enter').click();await page.waitForTimeout(200);
  if(+await frame.locator('[data-scrub]').inputValue()<=0)throw Error('In-art button did not start');
  await frame.locator('[data-pause]').click();
  const paused=await frame.locator('[data-scrub]').inputValue();await page.waitForTimeout(90);
  if(await frame.locator('[data-scrub]').inputValue()!==paused)throw Error('Pause failed');
  for(const ms of [450,750,1300]){
   await frame.locator('[data-scrub]').evaluate((el,ms)=>{el.value=String(ms);el.dispatchEvent(new Event('input',{bubbles:true}));},ms);
   await canvas.screenshot({path:path.join(out,'ABC'[i]+'-'+ms+'.png')});
  }
  await frame.locator('[data-slow]').check();
  await frame.locator('[data-pause]').click();await page.waitForTimeout(150);
  if(+await frame.locator('[data-scrub]').inputValue()<=1300)throw Error('Resume failed');
  await frame.locator('[data-pause]').click();await frame.locator('[data-slow]').uncheck();
  await frame.locator('[data-scrub]').evaluate(el=>{el.value=el.max;el.dispatchEvent(new Event('input',{bubbles:true}));});
  await canvas.screenshot({path:path.join(out,'ABC'[i]+'-final.png')});
  if(!(await frame.locator('[data-phase]').textContent()).includes('可部署'))throw Error('Did not reach complete');
  await frame.locator('[data-choose]').click();if(!(await frame.locator('[data-status]').textContent()).includes('已记录'))throw Error('Selection failed');
  await frame.locator('[data-play]').click();await page.waitForTimeout(150);
  if(+await frame.locator('[data-scrub]').inputValue()>600)throw Error('Replay did not reset');
  await frame.locator('[data-pause]').click();
 }
 await page.setViewportSize({width:360,height:800});await page.waitForTimeout(100);
 if(await f.evaluate(()=>document.documentElement.scrollWidth>document.documentElement.clientWidth+1))throw Error('360px overflow');
 if(errors.length)throw Error(errors.join('\n'));
 console.log('PASS: three in-art buttons, play/replay, pause/resume, slow mode, scrub, final ready, selection, narrow layout; no script errors');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
