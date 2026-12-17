// Private, line-delimited pipe to the app. Only a fresh temporary profile is
// controlled. Do not attach to the user's existing browser or expose a port.
const { chromium } = require('playwright-core');
const { createInterface } = require('node:readline');
let context, page, generation = 0, lastPage, lastURL, refs = new Map();
let task;
const options = {timeout: 4500};

async function open(url, reuse = false) {
  const target = new URL(url);
  if (!['https:', 'http:'].includes(target.protocol) || target.username || target.password)
    throw Error('Only web pages are supported.');
  if (!context) {
    context = await chromium.launchPersistentContext('', {
      executablePath: '/Applications/Vivaldi.app/Contents/MacOS/Vivaldi',
      headless: process.argv.includes("--headless-test"), chromiumSandbox: true, timeout: 30000, viewport: null,
      args: ['--disable-vivaldi','--no-default-browser-check']
    });
    context.on('close', () => process.exit(0));
    context.setDefaultTimeout(5000);
    context.on('page', p => { page = p; });
  }
  page = reuse && page ? await current() :
    context.pages().find(p=>p.url()==='about:blank') ?? await context.newPage();
  refs.clear();
  lastPage = lastURL = undefined;
  if (task) task.page = page;
  else await page.bringToFront();
  await page.goto(target.href, {waitUntil:'domcontentloaded',timeout:28000});
}

async function current() {
  if (!context) throw Error('Open a connected window first.');
  if (task) {
    if (!task.page || task.page.isClosed()) throw Error('The task’s tab was closed.');
    return task.page;
  }
  for (const p of context.pages()) {
    if (await p.evaluate(()=>document.visibilityState === 'visible' && document.hasFocus()).catch(()=>false)) { page = p; break; }
  }
  if (!page || page.isClosed() || !/^https?:/.test(page.url()))
    throw Error('Select an ordinary web page in the connected Vivaldi window.');
  return page;
}

function postText(element) {
  const article = element.closest('article,[role="article"]');
  if (!article || /^(promoted|sponsored|ad)$/im.test(article.innerText)) return '';
  const body = article.querySelector('[data-testid="tweetText"],[data-post-text]');
  if (body) return body.innerText.trim().slice(0,3000);
  const copy = article.cloneNode(true);
  copy.querySelectorAll('button,[role="button"],[role="checkbox"],time').forEach(node => node.remove());
  return (copy.textContent || '').trim().slice(0,3000);
}

async function snapshot(posts = false) {
  const p = await current();
  const tree = await p.locator('body').ariaSnapshot({mode:'ai',boxes:true,timeout:5000});
  const [width, height] = await p.evaluate(() => [innerWidth, innerHeight]);
  const controls = [], parents = [], rows = new Map();
  refs.clear();
  generation++;
  lastPage = p;
  lastURL = p.url();
  for (const line of tree.split('\n')) {
    if (/^\s*- \/url: .*?(?:youtu\.be\/|\/(?:watch\?|shorts\/|reels?\/|videos?\/))/.test(line)
        && controls.at(-1)?.label.startsWith('link ')) controls.at(-1).video = 'true';
    const match = line.match(/^\s*-\s+(.+?)\s+\[ref=((?:f\d+)?e\d+)\](.*)$/);
    if (!match) continue;
    const [,head,id,tail] = match;
    const depth = line.search(/\S/);
    while (parents.length && parents.at(-1).depth >= depth) parents.pop();
    const parent = parents.at(-1) ?? {};
    const node = {depth, section:parent.section ?? '', row:parent.row};
    if (/^(main|navigation|table|grid|list|toolbar)\b/.test(head))
      node.section = (node.section + ' / ' + head.replaceAll('"','')).slice(-100).replace(/^ \/ /,'');
    if (/^(row|listitem)\b/.test(head)) {
      node.row = id;
      rows.set(id, head.match(/"([^"]+)"/)?.[1] ?? '');
    }
    parents.push(node);
    if (/^(cell|gridcell|heading|link)\b/.test(head) && node.row && !rows.get(node.row)
        && !/password|passcode|credit card|security code/i.test(head))
      rows.set(node.row,head.match(/"([^"]+)"/)?.[1] ?? '');
    if (!/^(button|link|tab|radio|checkbox|switch|combobox|option|textbox|searchbox|menuitem|heading|spinbutton|slider|treeitem)\b/.test(head)) continue;
    if (/password|passcode|credit card|security code/i.test(head)) continue;
    const ref = '@web'+generation+':'+id;
    refs.set(ref,id);
    const box = tail.match(/\[box=([^\]]+)\]/)?.[1].split(',').map(Number);
    const [x,y,w,h] = box ?? [0,0,0,0];
    const visible = w>0 && h>0 && x+w/2>=0 && x+w/2<width && y+h/2>=0 && y+h/2<height;
    const label = head.replace(/ \[(active|pressed|checked|selected)\]/g, '').replaceAll('"','');
    controls.push({ref,section:node.section,row:node.row,enabled:String(!(head+tail).includes('[disabled]')),
      focused:String(head.includes('[active]')),visible:String(visible),selected:String(/\[(pressed|selected|checked)\]/.test(head)),
      label:(label+((head+tail).includes('[disabled]')?' disabled':'')).slice(0,170)});
    if (controls.length >= 400) break;
  }
  for (const c of controls) {
    if (c.row) c.rowTitle = rows.get(c.row).slice(0,120);
  }
  if (posts) {
    const reactions = controls.filter(c => /^(?:button|checkbox) .*\b(?:un)?like\b/i.test(c.label));
    reactions.sort((a,b) => Number(b.visible === 'true') - Number(a.visible === 'true'));
    await Promise.all(reactions.slice(0,30).map(async c => {
      const text = await p.locator('aria-ref='+refs.get(c.ref)).evaluate(postText);
      if (text) { c.post = text; c.pageURL = p.url(); }
    }));
  }
  return {host:new URL(p.url()).host,controls};
}

// In this isolated window page coordinates may differ from desktop coordinates.
// Anchor the indicator to the same Playwright locator that receives the action.
let lastTip;
async function indicate(el, center = false) {
  if (!center) await el.scrollIntoViewIfNeeded(options);
  lastTip = await el.evaluate(async (element, {start, center}) => {
    const rect = element.getBoundingClientRect();
    const x = center ? innerWidth/2 : rect.left + rect.width/2;
    const y = center ? innerHeight/2 : rect.top + rect.height/2;
    const dx = (start?.x ?? innerWidth/2) - x, dy = (start?.y ?? 0) - y;
    const indicator = document.createElement('div');
    indicator.setAttribute('aria-hidden', 'true');
    indicator.style.cssText = 'all:initial;position:fixed;pointer-events:none;z-index:2147483647;'
      + 'width:22px;height:22px;background:linear-gradient(140deg,#46e5ff,#5943ee);'
      + 'clip-path:polygon(0 0,100% 36%,60% 59%,38% 100%);'
      + 'left:' + x + 'px;top:' + y + 'px';
    document.documentElement.appendChild(indicator);
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const animation = indicator.animate([
      {transform: 'translate(' + dx + 'px,' + dy + 'px)'},
      {transform: 'translate(' + dx*0.5 + 'px,' + (dy*0.5-24) + 'px)'},
      {transform: 'none'}
    ], {duration: reduced ? 0 : Math.min(330, 135 + Math.hypot(dx,dy)/6), easing: 'ease-in-out'});
    try {
      await animation.finished;
      indicator.animate([{opacity: 1}, {opacity: 0}], {delay: 230, duration: 140})
        .finished.finally(() => indicator.remove());
    } catch { indicator.remove(); }
    return {x,y};
  }, {start:lastTip, center}, options);
}

async function scrollPage(p, direction, reel) {
  if (!['up','down','left','right'].includes(direction)) throw Error('Invalid direction');
  await indicate(p.locator('body'), true);
  if (p !== await current()) throw Error('The page changed.');
  const distance = await p.evaluate(reel => reel ? innerHeight * 0.89 : 420, reel);
  await p.mouse.move(...await p.evaluate(() => [innerWidth / 2, innerHeight / 2]));
  const horizontal = direction==='left'||direction==='right';
  const amount = ['down','right'].includes(direction) ? distance : -distance;
  const frames = await p.evaluate(() => matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 10);
  let sent = 0;
  for (let n = 1; n <= frames; n++) {
    const t = n/frames;
    const next = Math.round(amount*t*t*(3-2*t));
    await p.mouse.wheel(horizontal ? next-sent : 0, horizontal ? 0 : next-sent);
    sent = next;
  }
  refs.clear();
  return {};
}

async function act({ref,kind,value='',like=false,post='',row='',rowTitle='',label=''}) {
  const p = await current();
  if (lastPage!==p || lastURL!==p.url() || !refs.has(ref))
    throw Error('The page changed. Ask again to use its current controls.');
  const el = p.locator('aria-ref='+refs.get(ref));
  const original = refs.get(ref);
  refs.clear();
  if (['click','doubleClick','rightClick','type','point'].includes(kind)) {
    await indicate(el);
    if (lastPage!==await current() || lastURL!==p.url()) throw Error('Page changed during action.');
  }
  if (row) {
    const fresh = await snapshot();
    const target = fresh.controls.find(c => refs.get(c.ref) === original);
    refs.clear();
    if (!target || target.row !== row || target.rowTitle !== rowTitle || target.label !== label ||
        target.visible !== 'true' || target.enabled !== 'true' || lastPage !== p)
      throw Error('That row changed. No action taken.');
  }
  if (like) {
    if (post && await el.evaluate(postText) !== post) throw Error('The post changed. No action taken.');
    const safe = await el.evaluate(e => {
      const r = e.getBoundingClientRect();
      const hit = document.elementFromPoint(r.x+r.width/2, r.y+r.height/2);
      const name = (e.getAttribute('aria-label') || e.innerText || '').trim();
      return r.width>0 && r.height>0 && e.contains(hit) && e.getAttribute('aria-pressed')!=='true'
        && e.getAttribute('aria-checked')!=='true' && !e.checked
        && /\blike\b/i.test(name) && !/\bunlike\b/i.test(name);
    });
    if (!safe) throw Error('The Like button changed. No action taken.');
  }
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
    case 'pin': {
      task = undefined;
      task = {id: input.id, page: await current()};
      return {};
    }
    case 'unpin':
      if (task?.id === input.id) task = undefined;
      return {};
    case 'open':await open(input.url, input.current);return {};
    case 'snapshot':return snapshot(input.posts);
    case 'scroll':return scrollPage(await current(), input.direction, input.reel);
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
