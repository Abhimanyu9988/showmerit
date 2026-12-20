// Opens CryptPad like a guest. "new" makes a code pad with a line of text and prints its address; "open <address>" reads the text back.
import { createRequire } from 'module'; const { chromium } = createRequire(process.cwd() + '/')('playwright');
const [what, arg] = process.argv.slice(2), b = await chromium.launch({ channel: 'chrome' }), p = await b.newPage();
p.setDefaultTimeout(90000);
try {
  await p.goto(what === 'new' ? 'http://localhost:3000/code/' : arg);
  const f = p.frameLocator('#sbox-iframe');
  if (what === 'new') {
    const ready = await Promise.race([f.locator('.CodeMirror-code').waitFor().then(() => 'editor'), f.locator('#cp-creation-form button, .cp-creation-create button').first().waitFor().then(() => 'form')]);
    if (ready === 'form') await f.locator('button', { hasText: /^\s*create\s*$/i }).first().click();
  }
  await f.locator('.CodeMirror-code').waitFor(); await p.waitForTimeout(4000);
  if (what === 'new' || what === 'add') { await f.locator('.CodeMirror-code').click(); await p.keyboard.type('walrus before the rebuild'); await p.waitForTimeout(6000); console.log(p.url()); }
  else console.log((await f.locator('.CodeMirror-code').innerText()).replace(/\s+/g, ' ').replace(/^1 /, '').trim());
} catch (e) { await p.screenshot({ path: process.env.SHOT || 'fail.png' }); console.error(String(e).slice(0, 600)); process.exitCode = 1; }
await b.close();
