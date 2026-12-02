const {chromium}=require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const fs=require('fs');const path=require('path');
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 const page=await browser.newPage({viewport:{width:1160,height:1000},deviceScaleFactor:1});
 const errors=[];page.on('pageerror',e=>errors.push(String(e)));
 await page.goto('file:///N:/apps/GamejamWenzhou/build/victory_reward_review.html');
 const frame=page.frameLocator('iframe');await frame.locator('[data-play]').waitFor();
 const f=page.frames().find(f=>f.parentFrame());
 await frame.locator('video').first().evaluate(v=>v.readyState>=2?Promise.resolve():new Promise(resolve=>v.addEventListener('loadeddata',resolve,{once:true})));
 const out='N:/apps/GamejamWenzhou/build/victory_reward_browser';fs.mkdirSync(out,{recursive:true});
 for(let i=0;i<3;i++){
  await f.evaluate(i=>document.querySelectorAll('#victory-reward-options [data-variant]').forEach((s,j)=>s.hidden=i!==j),i);
  const video=frame.locator('section:not([hidden]) video');
  await frame.locator('[data-play]').click();await page.waitForTimeout(220);
  const metadata=await video.evaluate(v=>({time:v.currentTime,w:v.videoWidth,h:v.videoHeight,duration:v.duration}));
  if(metadata.time<=0||metadata.w!==854||metadata.h!==480||metadata.duration<4.5)throw Error('Playback or video dimensions invalid '+JSON.stringify(metadata));
  await frame.locator('[data-pause]').click();const paused=await video.evaluate(v=>v.currentTime);
  await page.waitForTimeout(90);if(await video.evaluate(v=>v.currentTime)!==paused)throw Error('Pause failed');
  await frame.locator('[data-scrub]').evaluate(el=>{el.value='2650';el.dispatchEvent(new Event('input',{bubbles:true}));});
  await page.waitForTimeout(80);await video.screenshot({path:path.join(out,'ABC'[i]+'-mid.png')});
  await frame.locator('[data-slow]').check();await frame.locator('[data-pause]').click();await page.waitForTimeout(130);
  if(await video.evaluate(v=>v.playbackRate)!==.4)throw Error('Slow mode failed');
  if(await video.evaluate(v=>v.currentTime)<=2.65)throw Error('Resume after scrub failed');
  await frame.locator('[data-pause]').click();await frame.locator('[data-slow]').uncheck();
  await frame.locator('[data-scrub]').evaluate(el=>{el.value=el.max;el.dispatchEvent(new Event('input',{bubbles:true}));});
  await page.waitForTimeout(100);await video.screenshot({path:path.join(out,'ABC'[i]+'-final.png')});
  await frame.locator('[data-choose]').click();if(!(await frame.locator('[data-status]').textContent()).includes('已记录'))throw Error('Choose failed');
  await frame.locator('[data-play]').click();await page.waitForTimeout(150);
  if(await video.evaluate(v=>v.currentTime)>.65)throw Error('Replay did not restart');
  await frame.locator('[data-pause]').click();
 }
 await page.setViewportSize({width:360,height:800});await page.waitForTimeout(100);
 if(await f.evaluate(()=>document.documentElement.scrollWidth>document.documentElement.clientWidth+1))throw Error('Narrow overflow');
 await page.screenshot({path:path.join(out,'narrow.png')});
 if(errors.length)throw Error(errors.join('\n'));
 console.log('PASS: all 3 videos decode; play/replay, pause/resume, slow mode, scrub, final frame, choose and 360px layout; no script errors');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
