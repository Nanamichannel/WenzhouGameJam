const {chromium}=require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const fs=require('fs'),path=require('path');
(async()=>{
 const cap=JSON.parse(fs.readFileSync('N:/apps/GamejamWenzhou/build/initial_deal_candidates/capture.json','utf8'));
 for(let v=0;v<3;v++){
  const frames=cap.frames[v];let previous=Array(6).fill(false);let count=0;
  for(let j=0;j<frames.length;j++){
   for(let i=0;i<6;i++){
    const pose=frames[j][i];
    if(pose[4]&&!previous[i]){count++;if(i!==count-1)throw Error('Cards did not enter sequentially');}
    previous[i]=!!pose[4];
    if(j>0&&pose[4]&&frames[j-1][i][4]){
     const prior=frames[j-1][i];if(Math.hypot(pose[0]-prior[0],pose[1]-prior[1])>130)throw Error('Pose discontinuity');
    }
   }
  }
  if(count!==6)throw Error('Did not deal all six');
  for(let i=0;i<6;i++){
   const p=frames.at(-1)[i],c=cap.cards[i].center;
   if(Math.hypot(p[0]-c[0],p[1]-c[1])>.01||Math.abs(p[2])>.001||p[3]!==1)throw Error('Bad landing');
  }
 }
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 const page=await browser.newPage({viewport:{width:1160,height:990},deviceScaleFactor:1});const errors=[];page.on('pageerror',e=>errors.push(String(e)));
 await page.goto('file:///N:/apps/GamejamWenzhou/build/initial_deal_candidates_review.html');
 const frame=page.frameLocator('iframe');await frame.locator('[data-play]').waitFor({state:'visible'});await page.waitForTimeout(700);
 if(!await frame.locator('[data-play]').isEnabled())throw Error('Not ready');
 const f=page.frames().find(f=>f.parentFrame()),out='N:/apps/GamejamWenzhou/build/initial_deal_candidates';
 for(let i=0;i<3;i++){
  await f.evaluate(i=>document.querySelectorAll('#initial-deal-options [data-variant]').forEach((s,j)=>s.hidden=j!==i),i);
  await frame.locator('[data-play]').click();await page.waitForTimeout(170);
  if(+await frame.locator('[data-scrub]').inputValue()<=0)throw Error('Play failed');
  await frame.locator('[data-pause]').click();const stopped=await frame.locator('[data-scrub]').inputValue();await page.waitForTimeout(90);
  if(await frame.locator('[data-scrub]').inputValue()!==stopped)throw Error('Pause failed');
  await frame.locator('[data-scrub]').evaluate(el=>{el.value='370';el.dispatchEvent(new Event('input',{bubbles:true}));});
  await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'ABC'[i]+'-flight.png')});
  await frame.locator('[data-slow]').check();await frame.locator('[data-pause]').click();await page.waitForTimeout(200);
  const later=+await frame.locator('[data-scrub]').inputValue();if(later<=370||later>520)throw Error('Slow mode failed');
  await frame.locator('[data-pause]').click();await frame.locator('[data-slow]').uncheck();
  await frame.locator('[data-scrub]').evaluate(el=>{el.value=el.max;el.dispatchEvent(new Event('input',{bubbles:true}));});
  await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'ABC'[i]+'-final.png')});
  await frame.locator('[data-choose]').click();if(!(await frame.locator('[data-status]').textContent()).includes('已记录'))throw Error('Choice failed');
 }
 await page.setViewportSize({width:360,height:800});await page.waitForTimeout(70);
 if(await f.evaluate(()=>document.documentElement.scrollWidth>document.documentElement.clientWidth+1))throw Error('Narrow overflow');
 if(errors.length)throw Error(errors.join('\n'));
 await browser.close();console.log('PASS: three native curves continuous, six sequential cards, exact landing; play/pause/scrub/slow/choice; 360px no overflow; no script errors');
})().catch(e=>{console.error(e);process.exit(1)});
