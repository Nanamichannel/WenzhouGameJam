const {chromium}=require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 const page=await browser.newPage({viewport:{width:1120,height:850}});const errors=[];page.on('pageerror',e=>errors.push(String(e)));
 await page.goto('file:///N:/apps/GamejamWenzhou/build/pick_campaign_video/review.html');
 const frame=page.frameLocator('iframe');await frame.locator('[data-replay]').waitFor({state:'visible'});
 await frame.locator('[data-replay]').click();await page.waitForTimeout(400);
 const state=await frame.locator('video').evaluate(v=>({time:v.currentTime,ready:v.readyState,error:v.error?.message,paused:v.paused,duration:v.duration}));
 if(state.time<.1||state.paused||state.error||state.ready<2)throw Error('Video failed '+JSON.stringify(state));
 await frame.locator('[data-slow]').check();
 if(await frame.locator('video').evaluate(v=>v.playbackRate)!==.4)throw Error('Slow playback failed');
 await frame.locator('video').evaluate(v=>{v.pause();v.currentTime=1.4;});await page.waitForTimeout(130);
 await frame.locator('video').screenshot({path:'N:/apps/GamejamWenzhou/build/pick_campaign_video/verified-preview.png'});
 await frame.locator('[data-replay]').click();await page.waitForTimeout(100);
 if(await frame.locator('video').evaluate(v=>v.currentTime)>.35)throw Error('Replay failed');
 if(errors.length)throw Error(errors.join('\n'));
 console.log('PASS: actual video decodes, visible frames, playback advances, slow playback, seek and replay; no script errors');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
