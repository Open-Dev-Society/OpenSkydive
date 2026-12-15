// Optional offline integration check for the connected Vivaldi adapter.
const assert = require('node:assert/strict');
const {spawn} = require('node:child_process');
const {createServer} = require('node:http');
const {createInterface} = require('node:readline');
const {once} = require('node:events');

async function run() {
  const server = createServer((req,res) => {
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.end('<input aria-label="Search"><input type="password" aria-label="Password">' +
      '<button onclick="if(document.querySelector(\'input\').value===\'Blue sky\')this.innerText=\'Verified\'">Play</button>');
  }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const child = spawn(process.execPath, ['Browser.cjs','--headless-test'], {stdio:['pipe','pipe','inherit']});
  const lines = createInterface({input: child.stdout})[Symbol.asyncIterator]();
  async function call(data) {
    child.stdin.write(JSON.stringify(data)+'\n');
    const line = await lines.next();
    assert.ok(!line.done);
    return JSON.parse(line.value);
  }
  const timer = setTimeout(() => child.kill(), 40000);
  try {
    const url = 'http://127.0.0.1:' + server.address().port;
    assert.deepEqual(await call({op:'open', url}), {});
    const {controls} = await call({op:'snapshot'});
    assert.ok(!controls.some(item=>item.label.includes('Password')));
    const field = controls.find(item=>item.label.includes('Search'));
    const play = controls.find(item=>item.label==='button Play');
    assert.deepEqual(await call({op:'act',kind:'type',ref:field.ref,value:'Blue sky'}), {});
    assert.ok((await call({op:'act',kind:'click',ref:play.ref})).error);
    const updated = (await call({op:'snapshot'})).controls.find(item=>item.label==='button Play');
    assert.deepEqual(await call({op:'act',kind:'click',ref:updated.ref}), {});
    assert.ok((await call({op:'snapshot'})).controls.some(item=>item.label==='button Verified'));
    const oldRef = (await call({op:'snapshot'})).controls[0].ref;
    assert.deepEqual(await call({op:'open',url:url+'/here',current:true}), {});
    assert.ok((await call({op:'act',kind:'click',ref:oldRef})).error);
    const next = (await call({op:'snapshot'})).controls.find(item=>item.label==='button Play');
    assert.ok(next);
    assert.deepEqual(await call({op:'act',kind:'click',ref:next.ref}), {});
    console.log('Connected Vivaldi typing, stale reference rejection and click read-back passed');
  } finally {
    clearTimeout(timer);
    child.stdin.end();
    server.close();
  }
}
run().catch(error => { console.error(error); process.exitCode = 1; });
