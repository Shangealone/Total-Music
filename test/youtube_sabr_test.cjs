const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { pathToFileURL } = require('node:url');

const modulePath = path.join(__dirname, '../tool/youtube_sabr/node_modules/googlevideo/dist/src');
const bundle = fs.readFileSync(path.join(__dirname, '../assets/youtube_sabr.js'), 'utf8');
const config = () => ({
  videoId: 'bEjfvakuDBM', serverAbrStreamingUrl: 'https://rr1.googlevideo.com/videoplayback?ump=1',
  poToken: 'AQID', videoPlaybackUstreamerConfig: 'AQID', durationMs: 4000,
  clientInfo: { clientName: 2, clientVersion: 'test' },
  formats: [
    { itag: 140, lastModified: '1', mimeType: 'audio/mp4; codecs="mp4a.40.2"', bitrate: 128000, approxDurationMs: 4000 },
    { itag: 134, lastModified: '1', mimeType: 'video/mp4; codecs="avc1"', height: 360, bitrate: 128000, approxDurationMs: 4000 },
  ],
});
function browser(host = 'www.youtube.com') {
  const window = { location: { protocol: 'https:', hostname: host } };
  const sandbox = vm.createContext({ window, URL, Headers, Response, ReadableStream,
    Uint8Array, ArrayBuffer, TextEncoder, TextDecoder, AbortController, setTimeout, clearTimeout,
    console, fetch, atob, btoa, Event, EventTarget, CustomEvent });
  vm.runInContext(bundle, sandbox);
  return sandbox.TotalMusicSabr;
}
async function protocolFixture(audio) {
  const protos = await import(pathToFileURL(path.join(modulePath, 'utils/Protos.js')));
  const { CompositeBuffer } = await import(pathToFileURL(path.join(modulePath, 'core/CompositeBuffer.js')));
  const { UmpWriter } = await import(pathToFileURL(path.join(modulePath, 'core/UmpWriter.js')));
  const buffer = new CompositeBuffer();
  const writer = new UmpWriter(buffer);
  writer.write(protos.UMPPartId.FORMAT_INITIALIZATION_METADATA,
    protos.FormatInitializationMetadata.encode({ formatId: { itag: 140, lastModified: '1' },
      mimeType: 'audio/mp4', durationUnits: '4000', durationTimescale: '1000', endTimeMs: '4000', endSegmentNumber: '1' }).finish());
  writer.write(protos.UMPPartId.MEDIA_HEADER, protos.MediaHeader.encode({
    headerId: 0, itag: 140, lmt: '1', sequenceNumber: 0, durationMs: '0', contentLength: '0', isInitSeg: true,
  }).finish());
  writer.write(protos.UMPPartId.MEDIA_END, new Uint8Array([0]));
  writer.write(protos.UMPPartId.MEDIA_HEADER, protos.MediaHeader.encode({
    headerId: 0, itag: 140, lmt: '1', sequenceNumber: 1, durationMs: '4000', contentLength: String(audio.length),
  }).finish());
  writer.write(protos.UMPPartId.MEDIA, new Uint8Array([0, ...audio]));
  writer.write(protos.UMPPartId.MEDIA_END, new Uint8Array([0]));
  return Buffer.concat(buffer.chunks);
}
test('decodes real UMP media records into exact audio bytes and bounds bridge chunks', async () => {
  const audio = new Uint8Array(600000).map((_, index) => index % 251);
  const fixture = await protocolFixture(audio);
  let requests = 0;
  const app = browser();
  await app.open({ ...config(), testFetch: async (url, options) => {
    assert.equal(new URL(url).hostname, 'rr1.googlevideo.com');
    assert.equal(options.credentials, 'omit');
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers.has('cookie'), false);
    assert.equal(options.headers.has('authorization'), false);
    return new Response(requests++ === 0 ? fixture : new Uint8Array([0, 0]), { status: 200, headers: { 'content-type': 'application/vnd.yt-ump' } });
  } }, 140);
  const chunks = [];
  for (let i = 0; i < 20; i++) {
    const value = await app.read();
    assert.equal(value.error, undefined);
    if (value.done) break;
    const chunk = Buffer.from(value.data, 'base64');
    assert.ok(chunk.length <= 262144);
    chunks.push(chunk);
  }
  assert.deepEqual(Buffer.concat(chunks), Buffer.from(audio));
  assert.equal((await app.read()).done, true);
  await app.close();
});
test('a rejected media response fails instead of reporting a completed download', async () => {
  const app = browser();
  await app.open({ ...config(), testFetch: async () => new Response('', { status: 403 }) }, 140);
  const result = await app.read();
  assert.equal(result.error, 'stream_rejected');
  assert.equal(result.done, undefined);
  await app.close();
});
test('rejects non-YouTube pages and unrelated media origins before sending data', async () => {
  let called = false;
  const input = { ...config(), testFetch: async () => { called = true; throw Error(); } };
  await assert.rejects(browser('accounts.google.com').open(input, 140));
  await assert.rejects(browser().open({ ...input, serverAbrStreamingUrl: 'https://googlevideo.com.attacker.test/videoplayback' }, 140));
  assert.equal(called, false);
});
