const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../lib/services/youtube_browser_media_client.dart'), 'utf8');
const script = source.match(/const youtubeMediaFetchScript = r'''([\s\S]*?)''';/)[1];

function fixture({status = 206, contentRange = 'bytes 0-2/3', chunks = [Uint8Array.of(1, 2, 3)]} = {}) {
  const calls = [];
  let index = 0;
  let cancelled = false;
  const response = {status, headers: new Map([['content-range', contentRange], ['content-length', '3']]),
    body: {cancel: async () => {cancelled = true;}, getReader: () => ({
      read: async () => index < chunks.length ? {done: false, value: chunks[index++]} : {done: true},
      cancel: async () => {cancelled = true;},
    })},
  };
  async function run(overrides = {}) {
    const context = vm.createContext({
      window: {location: {protocol: 'https:', hostname: 'm.youtube.com'}}, URL,
      url: 'https://rr1.googlevideo.com/videoplayback?pot=test-token', method: 'GET', range: 'bytes=0-2',
      fetch: async (url, options) => {calls.push({url, options}); return response;},
      btoa: (binary) => Buffer.from(binary, 'binary').toString('base64'),
      ...overrides,
    });
    return vm.runInContext(`(async function () {${script}})()`, context);
  }
  return {run, calls, cancelled: () => cancelled, reads: () => index};
}

test('preserves exact binary bytes and the requested range without account credentials', async () => {
  const app = fixture({chunks: [Uint8Array.of(0, 251), Uint8Array.of(255, 13, 10)]});
  const result = await app.run();
  assert.deepEqual([...Buffer.from(result.data, 'base64')], [0, 251, 255, 13, 10]);
  assert.equal(result.status, 206);
  assert.equal(app.calls[0].options.headers.Range, 'bytes=0-2');
  assert.equal(app.calls[0].options.credentials, 'omit');
  assert.equal(app.calls[0].options.redirect, 'error');
  assert.ok(!('Cookie' in app.calls[0].options.headers));
  assert.ok(!('Authorization' in app.calls[0].options.headers));
  assert.equal(app.cancelled(), true);
});

test('HEAD validation uses a one-byte GET and reports the complete content size', async () => {
  const app = fixture({contentRange: 'bytes 0-0/1234567', chunks: [Uint8Array.of(1), Uint8Array.of(2)]});
  const result = await app.run({method: 'HEAD'});
  assert.equal(app.calls[0].options.method, 'GET');
  assert.equal(app.calls[0].options.headers.Range, 'bytes=0-0');
  assert.equal(result.status, 200);
  assert.equal(result.headers['content-length'], '1234567');
  assert.equal(result.data, '');
  assert.equal(app.reads(), 1);
  assert.equal(app.cancelled(), true);
});

test('blocked responses stop without reading or exporting an error body', async () => {
  for (const status of [403, 429]) {
    const app = fixture({status});
    const result = await app.run();
    assert.equal(result.status, status);
    assert.equal(result.data, '');
    assert.equal(app.reads(), 0);
    assert.equal(app.cancelled(), true);
  }
});

test('requests cannot run on a sign-in page or fetch an unrelated origin', async () => {
  for (const overrides of [
    {url: 'https://accounts.google.com/signin'},
    {url: 'https://googlevideo.com.external.example/videoplayback'},
    {url: 'http://rr1.googlevideo.com/videoplayback'},
    {method: 'POST'},
    {window: {location: {protocol: 'https:', hostname: 'accounts.google.com'}}},
  ]) {
    const app = fixture();
    await assert.rejects(app.run(overrides));
    assert.equal(app.calls.length, 0);
  }
});

test('range buffering has a fixed ceiling and cancels oversized responses', async () => {
  const app = fixture({chunks: [new Uint8Array(8388609)]});
  await assert.rejects(app.run(), /Media range too large/);
  assert.equal(app.cancelled(), true);
});
