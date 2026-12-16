const { chromium } = require('playwright-core');
const assert = require('node:assert/strict');

async function run() {
  const url = process.argv[2] || 'http://127.0.0.1:8146/';
  const browser = await chromium.launch({
    headless: true,
    executablePath: '/Applications/Vivaldi.app/Contents/MacOS/Vivaldi',
    args: ['--disable-vivaldi']
  });
  try {
    for (const width of [1440, 390, 820, 360, 1280]) {
      const page = await browser.newPage({
        viewport: { width, height: 900 },
        colorScheme: width <= 360 || width === 1280 ? 'dark' : 'light',
        reducedMotion: width === 1440 ? 'no-preference' : 'reduce'
      });
      const errors = [];
      page.setDefaultTimeout(6000);
      page.on('pageerror', error => errors.push(error.message));
      page.on('response', r => { if (r.status() >= 400) errors.push(r.url()); });
      const response = await page.goto(url, {timeout: 30000});
      assert.equal(response.status(), 200);
      await page.evaluate(() => document.fonts.ready);
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
      assert.equal(await page.locator('header .github').getAttribute('href'), 'https://github.com/Open-Dev-Society/OpenSkydive');
      await page.locator('.watch').click();
      await page.locator('[data-scene="notes"][aria-pressed]').click();
      await page.locator('[data-scene="notes"].done').waitFor();
      assert.equal(await page.locator('#note').textContent(), 'Pick up the books at four');
      await page.locator('[data-scene="label"][aria-pressed]').click();
      await page.locator('[data-scene="label"].done').waitFor();
      await page.locator('.annotation').waitFor();
      await page.locator('[data-scene="music"][aria-pressed]').click();
      await page.locator('[data-scene="music"].done').waitFor();
      await page.locator('#replay').click();
      await page.locator('[data-scene="music"].done').waitFor();
      await page.locator('[data-model="claude"]').click();
      assert.match(await page.locator('#model-info').innerText(), /Claude Code/);
      await page.locator('[data-model="ollama"]').click();
      assert.equal(await page.locator('.dock [aria-pressed=true]').count(), 1);
      await page.locator('.button').click();
      await page.waitForURL('**/#install');
      assert.match(await page.locator('#commands').textContent(), /git clone https:\/\/github.com\/Open-Dev-Society\/OpenSkydive\.git/);
      assert.equal((await page.locator('#commands').textContent()).split('\n').length, 5);
      await page.locator('.source-option summary').click();
      await page.locator('#copy').click();
      await page.locator('#copy').filter({ hasText: /Copied|Select and copy/ }).waitFor();
      await page.locator('.answers summary').nth(1).click();
      assert.equal(await page.locator('.answers details[open]').count(), 2);
      assert.deepEqual(errors, []);
      console.log('Verified layout, demo, install, GitHub link and FAQ at', width);
      await page.close();
    }
  } finally {
    await browser.close();
  }
}
run().catch(error => { console.error(error); process.exitCode = 1; });
