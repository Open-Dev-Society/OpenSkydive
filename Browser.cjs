// Private, line-delimited pipe to the app. Only a fresh temporary profile is
// controlled. Do not attach to the user's existing browser or expose a port.
const { chromium } = require('playwright-core');
const { createInterface } = require('node:readline');
let context, page, generation = 0, lastPage, lastURL, refs = new Map();
const options = {timeout: 4500};

async function open(url) {
  const target = new URL(url);
  if (!['https:', 'http:'].includes(target.protocol) || target.username || target.password)
    throw Error('Only web pages are supported.');
  if (!context) {
    context = await chromium.launchPersistentContext('', {
      executablePath: '/Applications/Vivaldi.app/Contents/MacOS/Vivaldi',
      headless: false, chromiumSandbox: true, timeout: 30000, viewport: null,
      args: ['--disable-vivaldi','--no-default-browser-check']
    });
    context.on('close', () => process.exit(0));
    context.setDefaultTimeout(5000);
    context.on('page', p => { page = p; });
  }
  page = context.pages().find(p=>p.url()==='about:blank') ?? await context.newPage();
  await page.bringToFront();
  await page.goto(target.href, {waitUntil:'domcontentloaded',timeout:28000});
}

async function current() {
  if (!context) throw Error('Open a connected window first.');
  for (const p of context.pages()) {
    if (await p.evaluate(()=>document.visibilityState === 'visible' && document.hasFocus()).catch(()=>false)) { page = p; break; }
  }
  if (!page || page.isClosed() || !/^https?:/.test(page.url()))
    throw Error('Select an ordinary web page in the connected Vivaldi window.');
  return page;
}

async function snapshot() {
  const p = await current();
  const tree = await p.locator('body').ariaSnapshot({mode:'ai',timeout:5000});
  const controls = [];
  refs.clear();
  generation++;
  lastPage = p;
  lastURL = p.url();
  for (const line of tree.split('\n')) {
    const match = line.match(/^\s*-\s+(.+?)\s+\[ref=(e\d+)\](.*)$/);
    if (!match) continue;
    const [,head,id,tail] = match;
    if (!/^(button|link|tab|radio|checkbox|switch|combobox|option|textbox|searchbox|menuitem|heading|spinbutton|slider|treeitem)\b/.test(head)) continue;
    if (/password|passcode|credit card|security code/i.test(head)) continue;
    const ref = '@web'+generation+':'+id;
    refs.set(ref,id);
    controls.push({ref,label:(head.replaceAll('"','')+(tail.includes('[disabled]')?' disabled':'')).slice(0,170)});
    if (controls.length >= 400) break;
  }
  return {host:new URL(p.url()).host,controls};
}

async function act({ref,kind,value=''}) {
  const p = await current();
  if (lastPage!==p || lastURL!==p.url() || !refs.has(ref))
    throw Error('The page changed. Ask again to use its current controls.');
  const el = p.locator('aria-ref='+refs.get(ref));
  refs.clear();
  if (kind==='click') await el.click(options);
  else if (kind==='doubleClick') await el.dblclick(options);
  else if (kind==='rightClick') await el.click({...options,button:'right'});
  else if (kind==='type') {
    if (await el.evaluate(e=>e.type==='password'||e.autocomplete?.startsWith('cc-'))) throw Error('Use this field yourself.');
    await el.fill(value,options);
  } else if(kind==='scroll') {
    await el.scrollIntoViewIfNeeded(options);
    await p.mouse.wheel(0,value==='up'?-490:490);
  } else if(kind==='point') {
    await el.scrollIntoViewIfNeeded(options);
    await el.evaluate(e=>e.animate([{outline:'4px solid #008eff'},{outline:'4px solid #008eff'},{outline:'0 solid transparent'}],{duration:4000}));
  } else throw Error('Unsupported page action.');
  return {};
}

async function handle(input) {
  switch(input.op) {
    case 'open':await open(input.url);return {};
    case 'snapshot':return snapshot();
    case 'act':return act(input);
    case 'press': {
      const p = await current();
      if(p!==lastPage||p.url()!==lastURL) throw Error('The active page changed.');
      const keys={tab:'Tab',return:'Enter',escape:'Escape',space:'Space',up:'ArrowUp',down:'ArrowDown',left:'ArrowLeft',right:'ArrowRight',delete:'Backspace',cmd:'Meta',ctrl:'Control',shift:'Shift',alt:'Alt'};
      await p.keyboard.press(input.value.split('+').map(k=>keys[k]||k).join('+')); return {};
    }
    default:throw Error('Unknown browser request.');
  }
}
async function main(){
  for await (const line of createInterface({input:process.stdin})) {
    try {console.log(JSON.stringify(await handle(JSON.parse(line))))}
    catch (err) {console.log(JSON.stringify({error:String(err.message).split('\n')[0].slice(0,210)}))}
  }
  await context?.close();
}
main().catch(()=>process.exit(1));
