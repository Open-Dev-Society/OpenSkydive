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
      await page.locator('#trail-task:checked').waitFor();
      await page.locator('#trail-task').uncheck();
      await page.getByRole('textbox', { name: 'Edit second task' }).fill('Open Calculator');
      await page.getByRole('button', { name: 'Replay checklist demo' }).click();
      await page.locator('#trail-task:checked').waitFor();
      assert.match(await page.locator('#checklist-command').innerText(), /Check off the second task/);
      await page.getByRole('button', { name: 'Circle', exact: true }).click();
      await page.locator('.sun-mark').waitFor();
      await page.getByRole('button', { name: 'Write', exact: true }).click();
      await page.locator('.sun-caption').waitFor();
      assert.equal(await page.locator('.sun-caption').innerText(), 'Golden hour');
      await page.getByRole('button', { name: 'Point', exact: true }).click();
      await page.locator('#hero-download.pointed').waitFor();
      await page.getByRole('button', { name: 'Checklist', exact: true }).click();
      await page.locator('#checklist-demo').waitFor();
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
