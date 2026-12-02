const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const script = fs.readFileSync(path.join(__dirname, '../assets/youtube_playback_bridge.js'), 'utf8');

function integer(value) {
  const result = [];
  while (value > 127) { result.push((value & 127) | 128); value = Math.floor(value / 128); }
  result.push(value);
  return result;
}
function messageField(number, bytes) { return [...integer(number * 8 + 2), ...integer(bytes.length), ...bytes]; }
function fixture(token) {
  const context = [...messageField(2, token), ...messageField(3, Buffer.from('private-playback-cookie'))];
  return new Uint8Array([8, 1, ...messageField(19, context)]);
}
function browser(host = 'www.youtube.com', ad = false) {
  const messages = [];
  const calls = [];
  const response = Promise.resolve('original response');
  class Xhr {
    open(method, url) { this.url = url; }
    send(body) { calls.push({ url: this.url, body }); return 'xhr result'; }
  }
  const window = {
    location: { hostname: host, href: `https://${host}/watch?v=bEjfvakuDBM` },
    fetch(input, init) { calls.push({ input, init }); return response; },
    XMLHttpRequest: Xhr,
    flutter_inappwebview: { callHandler(name, data) { messages.push({ name, data }); return Promise.resolve(); } },
  };
  const sandbox = vm.createContext({ window, document: { querySelector() { return ad ? {} : null; } },
    URL, Uint8Array, ArrayBuffer, WeakMap, Promise, btoa: (value) => Buffer.from(value, 'binary').toString('base64') });
  vm.runInContext(script, sandbox);
  return { window, messages, calls, response, sandbox };
}

test('captures the SABR playback token while preserving the original fetch', () => {
  const app = browser();
  const token = [251, 255, 0, 1, 2];
  const body = fixture(token);
  const result = app.window.fetch('https://rr1.googlevideo.com/videoplayback?ump=1', { method: 'POST', body });
  assert.equal(result, app.response);
  assert.equal(app.calls[0].init.body, body);
  assert.equal(app.messages.length, 1);
  assert.equal(app.messages[0].data.token, Buffer.from(token).toString('base64url'));
  assert.equal(app.messages[0].data.videoId, 'bEjfvakuDBM');
  assert.deepEqual(Object.keys(app.messages[0].data).sort(), ['token', 'videoId']);
  assert.ok(!JSON.stringify(app.messages).includes('private-playback-cookie'));
});

test('keeps native SABR configuration on the page without exporting private request fields', () => {
  const app = browser();
  const context = [...messageField(1, [8, 2]), ...messageField(2, [1, 2, 3]),
    ...messageField(3, Buffer.from('private-playback-cookie'))];
  const body = new Uint8Array([...messageField(5, [4, 5, 6]), ...messageField(19, context)]);
  app.window.fetch('https://rr1.googlevideo.com/videoplayback?ump=1', { method: 'POST', body });
  const native = app.window.__totalMusicSabrContext;
  assert.deepEqual(Array.from(native.clientInfoBytes), [8, 2]);
  assert.deepEqual(Array.from(native.ustreamerBytes), [4, 5, 6]);
  assert.deepEqual(Object.keys(native).sort(), ['clientInfoBytes', 'poToken', 'url', 'ustreamerBytes', 'videoId']);
  assert.deepEqual(Object.keys(app.messages[0].data).sort(), ['token', 'videoId']);
  body.fill(0);
  assert.deepEqual(Array.from(native.ustreamerBytes), [4, 5, 6]);
});

test('handles an ArrayBuffer view with a nonzero offset and XHR transfers', () => {
  const app = browser();
  const body = fixture([1, 2, 3]);
  const padded = new Uint8Array(body.length + 7);
  padded.set(body, 4);
  const view = new Uint8Array(padded.buffer, 4, body.length);
  const xhr = new app.window.XMLHttpRequest();
  xhr.open('POST', 'https://rr1.googlevideo.com/videoplayback');
  assert.equal(xhr.send(view), 'xhr result');
  assert.equal(app.calls[0].body, view);
  assert.equal(app.messages[0].data.token, 'AQID');
});

test('also accepts the older token in the media URL', () => {
  const app = browser();
  app.window.fetch('https://rr1.googlevideo.com/videoplayback?pot=test-token');
  assert.equal(app.messages[0].data.token, 'test-token');
});

test('does not inspect account sign-in bodies or unrelated requests', () => {
  const app = browser();
  for (const url of ['https://accounts.google.com/signin', 'https://external.example/videoplayback',
    'https://googlevideo.com.evil.example/videoplayback', 'http://rr1.googlevideo.com/videoplayback']) {
    app.window.fetch(url, { method: 'POST', body: fixture([1, 2, 3]) });
  }
  assert.equal(app.messages.length, 0);
  const loginPage = browser('accounts.google.com');
  loginPage.window.fetch('https://rr1.googlevideo.com/videoplayback?pot=test-token');
  assert.equal(loginPage.messages.length, 0);
});

test('ad playback never supplies proof for the selected track', () => {
  const app = browser();
  app.window.fetch('https://rr1.googlevideo.com/videoplayback?source=yt_ads&pot=ad-token');
  assert.equal(app.messages.length, 0);
  const adPage = browser('www.youtube.com', true);
  adPage.window.fetch('https://rr1.googlevideo.com/videoplayback?pot=ad-token');
  assert.equal(adPage.messages.length, 0);
});

test('malformed playback data never interrupts the underlying transfer', () => {
  const app = browser();
  for (const body of [new Uint8Array([154, 1, 100, 1]), new Uint8Array([0]),
    new Uint8Array([255, 255, 255]), new Uint8Array(1048577)]) {
    assert.equal(app.window.fetch('https://rr1.googlevideo.com/videoplayback', { method: 'POST', body }), app.response);
  }
  assert.equal(app.messages.length, 0);
  assert.equal(app.calls.length, 4);
});

test('installing the bridge twice does not wrap requests twice', () => {
  const app = browser();
  vm.runInContext(script, app.sandbox);
  app.window.fetch('https://rr1.googlevideo.com/videoplayback?pot=test-token');
  assert.equal(app.messages.length, 1);
  assert.equal(app.calls.length, 1);
});
