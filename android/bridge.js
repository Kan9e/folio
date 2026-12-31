// Folio Android. Only the bundled top-level page receives the native port.
(() => {
  let port, ready, pending;
  const connected = new Promise(resolve => { ready = resolve; });
  window.addEventListener('message', event => {
    if (port || event.data !== 'folio-native' || !event.ports?.length) return;
    if (event.source && event.source !== window) return;
    port = event.ports[0];
    port.onmessage = ({data}) => {
      if (!pending) return;
      const request = pending;
      pending = null;
      const value = JSON.parse(data);
      if (value.error) request.reject(new Error(value.error));
      else request.resolve(value);
    };
    ready();
  });
  async function call(op, args = {}) {
    await connected;
    if (pending) throw new Error('Finish the current file operation first');
    return new Promise((resolve, reject) => {
      pending = {resolve, reject};
      port.postMessage(JSON.stringify({op, ...args}));
    });
  }
  async function save(file) {
    const result = await call('save', {name: file.name, type: file.type, size: file.size});
    if (result.cancelled) return false;
    try {
      const chunk = 192 * 1024;
      for (let start = 0; start < file.size; start += chunk) {
        const bytes = new Uint8Array(await file.slice(start, start + chunk).arrayBuffer());
        let binary = '';
        for (let n = 0; n < bytes.length; n += 8192)
          binary += String.fromCharCode(...bytes.subarray(n, n + 8192));
        await call('write', {data: btoa(binary)});
      }
      await call('finish');
      return true;
    } catch (e) {
      await call('abort').catch(() => {});
      throw e;
    }
  }
  // Do not load an entire directory into the JS heap. library.js requests
  // each item in order. A short signature probe needs only five bytes.
  function book(row) {
    async function get(prefix) {
      const response = await fetch('/_book/' + row.key + (prefix ? '?prefix' : ''), {cache: 'no-store'});
      if (!response.ok) throw new Error('Could not open ' + row.path);
      return response;
    }
    return {
      name: row.path.split('/').pop(), webkitRelativePath: row.path,
      type: row.type, size: row.size,
      slice: (a,b) => ({text: async () => (await (await get(true)).text()).slice(a,b)}),
      async arrayBuffer() {
        const data = await (await get(false)).arrayBuffer();
        this.size = data.byteLength;
        return data;
      }
    };
  }
  document.addEventListener('DOMContentLoaded', () => {
    const app = window.folio;
    if (!app) return;
    let busy = false;
    async function single(fn) {
      if (busy) throw new Error('Another file operation is in progress');
      busy = true;
      try { return await fn(); } finally { busy = false; }
    }
    app.giveFile = file => single(() => save(file));
    app.pickFolder = () => single(async () => {
      const list = await call('folder');
      if (list.cancelled) return;
      try { await app.addFolder(list.files.map(book)); }
      finally { await call('release'); }
    }).catch(err => app.ui.toast(err.message, 5000));
    window.folioBack = () => {
      const active = document.activeElement;
      if (active?.matches('input, textarea, select, [contenteditable=true]')) { active.blur(); return true; }
      if (app.ui.escape()) return true;
      if (app.reader.isOpen || app.peek || app.bookcase.on || app.lexicon.on) {
        app.onKey(new KeyboardEvent('keydown', {key: 'Escape'}));
        return true;
      }
      app.saveNow();
      return false;
    };
  });
})();
