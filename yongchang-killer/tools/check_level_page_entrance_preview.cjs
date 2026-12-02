const {chromium}=require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const fs=require('fs');
const path=require('path');
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 const page=await browser.newPage({viewport:{width:1160,height:1020},deviceScaleFactor:1});
 const errors=[];page.on('pageerror',e=>errors.push(String(e)));
 await page.goto('file:///N:/apps/GamejamWenzhou/build/level_page_entrance_review.html');
 const frame=page.frameLocator('iframe');
 await frame.locator('[data-play]').waitFor({state:'visible'});
 await frame.locator('[data-play]').isEnabled().then(async enabled=>{if(!enabled)await page.waitForTimeout(1600);});
 const out='N:/apps/GamejamWenzhou/build/level_page_entrance_review';fs.mkdirSync(out,{recursive:true});
 for(let i=0;i<3;i++){
  // Use the actual carousel choice when present; otherwise preserve its hidden-section contract.
  const realFrame=page.frames().find(f=>f.parentFrame());
  await realFrame.evaluate(index=>{document.querySelectorAll('#level-page-entrance [data-variant]').forEach((s,j)=>s.hidden=j!==index);},i);
  await frame.locator('[data-play]').click();
  await page.waitForTimeout(220);
  const first=await frame.locator('[data-scrub]').inputValue();
  if(+first<=0)throw Error('Play failed: '+i);
  await frame.locator('[data-pause]').click();
  const stop=await frame.locator('[data-scrub]').inputValue();
  await page.waitForTimeout(110);
  if(await frame.locator('[data-scrub]').inputValue()!==stop)throw Error('Pause failed');
  await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'ABC'[i]+'-opening.png')});
  await frame.locator('[data-scrub]').evaluate(el=>{el.value='1050';el.dispatchEvent(new Event('input',{bubbles:true}));});
  await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'ABC'[i]+'-middle.png')});
  await frame.locator('[data-pause]').click();
  await page.waitForTimeout(1750);
  const final=await frame.locator('[data-scrub]').inputValue();
  const max=await frame.locator('[data-scrub]').getAttribute('max');
  if(final!==max)throw Error('Incomplete: '+i+' '+final+'/'+max);
  await frame.locator('[data-choose]').click();
  if(!(await frame.locator('[data-status]').textContent()).includes('已记录'))throw Error('Choice failed');
  if(i===0){
   const material=await realFrame.evaluate(()=>{
    const slider=document.querySelector('[data-scrub]');
    const canvas=document.querySelector('section:not([hidden]) canvas');
    const sample=(ms,region)=>{slider.value=String(ms);slider.dispatchEvent(new Event('input',{bubbles:true}));return canvas.getContext('2d').getImageData(...region).data.slice();};
    const same=(a,b)=>a.length===b.length&&a.every((v,n)=>v===b[n]);
    const region=[1275,465,112,90];
    const early=sample(1100,region),late=sample(1950,region);
    const settled=sample(1830,[0,0,1536,864]),ending=sample(1950,[0,0,1536,864]);
    slider.value='1100';slider.dispatchEvent(new Event('input',{bubbles:true}));
    return {paperStable:same(early,late),endingStable:same(settled,ending)};
   });
   if(!material.paperStable||!material.endingStable)throw Error('Material changed at the end: '+JSON.stringify(material));
   await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'A-materials.png')});
  }
 }
 await frame.locator('section:not([hidden]) canvas').screenshot({path:path.join(out,'final.png')});
 await page.setViewportSize({width:360,height:800});await page.waitForTimeout(100);
 const overflow=await page.frames().find(f=>f.parentFrame()).evaluate(()=>document.documentElement.scrollWidth>document.documentElement.clientWidth+1);
 if(overflow)throw Error('Narrow overflow');
 if(errors.length)throw Error(errors.join('\n'));
 console.log('PASS: play/pause/scrub/resume/select; A paper unchanged from 1.10s to end; settled 1.83s identical to end; 360px no overflow; no script errors');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
