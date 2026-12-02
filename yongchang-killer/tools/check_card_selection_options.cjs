const { chromium } = require('C:/Users/NananmiRainn/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright');
const fs = require('fs');
(async () => {
  const browser = await chromium.launch({ headless: true, channel: 'msedge' });
  const page = await browser.newPage({ viewport: { width: 1060, height: 800 } });
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto('file:///N:/apps/GamejamWenzhou/build/card-selection-options-review.html');
  const frame = page.frameLocator('iframe');
  await frame.locator('video').first().waitFor();
  const child = page.frames().find(f => f.parentFrame());
  const out = 'N:/apps/GamejamWenzhou/build/card_selection_candidates_20261202/browser';
  fs.mkdirSync(out, { recursive: true });
  for (let i = 0; i < 3; i++) {
    await child.evaluate(i => document.querySelectorAll('[data-variant]').forEach((el, j) => el.hidden = i !== j), i);
    const video = frame.locator('[data-variant]:not([hidden]) video');
    await video.evaluate(async v => {
      if (v.readyState < 2) await new Promise(resolve => v.addEventListener('loadeddata', resolve, { once: true }));
      await v.play();
    });
    await page.waitForTimeout(250);
    const state = await video.evaluate(v => ({ time: v.currentTime, w: v.videoWidth, h: v.videoHeight, duration: v.duration }));
    if (state.time <= 0 || state.w !== 780 || state.h !== 360 || state.duration < 3.9) throw Error(JSON.stringify(state));
    await video.evaluate(v => { v.pause(); v.currentTime = 1.25; });
    await page.waitForTimeout(80);
    await video.screenshot({ path: `${out}/${'ABC'[i]}.png` });
  }
  for (const width of [736, 360]) {
    await page.setViewportSize({ width, height: 800 });
    await page.waitForTimeout(100);
    if (await child.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth + 1)) throw Error(`Overflow ${width}`);
  }
  if (errors.length) throw Error(errors.join('\n'));
  console.log('PASS: all three native videos decode, play and pause at 780x360; 736px/360px layouts fit; no script errors');
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
