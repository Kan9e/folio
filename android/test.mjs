import vm from 'node:vm';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';

const listeners = {}, ops = [], written = [], received = [];
let cancel = false, fail = false;
const payload = Buffer.from('A sample chapter');
const port = { postMessage(message) {
  const msg = JSON.parse(message);
  ops.push(msg.op);
  let response = {};
  if (msg.op === 'write') {
    if (fail) response = {error:'No space'};
    else written.push(Buffer.from(msg.data, 'base64'));
  }
  if (msg.op === 'save' && cancel) response = {cancelled:true};
  if (msg.op === 'folder') response = {files:[{path:'中文/子目录/书.txt', key:'123', type:'text/plain'}]};
  queueMicrotask(() => port.onmessage({data:JSON.stringify(response)}));
}};
const app = {
  async addFolder([item]) {
    received.push(item.webkitRelativePath, await item.slice(0,5).text(),
      Buffer.from(await item.arrayBuffer()).toString(), item.size);
  },
  ui:{toast(e){ throw Error(e); }}
};
const dom = {folio:app, addEventListener:(name,fn) => listeners[name]=fn};
vm.runInNewContext(readFileSync('android/bridge.js','utf8'), {
  window:dom, document:dom, btoa, fetch: async url => {
    assert.ok(url.startsWith('/_book/123'));
    return new Response(url.includes('?prefix') ? payload.subarray(0,5) : payload);
  }
});
listeners.message({data:'folio-native',ports:[port]});
listeners.DOMContentLoaded();
const bytes = Buffer.alloc(1024 * 1024 + 33);
for (let i=0;i<bytes.length;i++) bytes[i] = i % 251;
const file = Object.assign(new Blob([bytes], {type:'application/zip'}), {name:'备份.zip'});
assert.equal(await app.giveFile(file), true);
assert.deepEqual(Buffer.concat(written), bytes);
assert.equal(ops.at(-1), 'finish');
cancel = true;
assert.equal(await app.giveFile(file), false);
assert.equal(ops.at(-1), 'save');
cancel = false;
fail = true;
await assert.rejects(app.giveFile(file), /No space/);
assert.equal(ops.at(-1), 'abort');
await app.pickFolder();
assert.deepEqual(received,['中文/子目录/书.txt', 'A sam', payload.toString(), payload.length]);
assert.equal(ops.at(-1), 'release');
console.log('OK: multi-chunk export, cancellation, failed write, nested folder, lazy byte reads.');
