import { SabrStream } from 'googlevideo/sabr-stream';
import { ClientInfo } from 'googlevideo/protos';
import { EnabledTrackTypes, Logger, LogLevel } from 'googlevideo/utils';

Logger.getInstance().setLogLevels(LogLevel.NONE);
const CHUNK_BYTES = 262144;
let active;

function trustedMedia(url) {
  const parsed = new URL(url);
  if (parsed.protocol !== 'https:' || !parsed.hostname.endsWith('.googlevideo.com')) throw new Error('Unsupported media origin');
  return parsed;
}
function encode(bytes) {
  let binary = '';
  for (let offset = 0; offset < bytes.length; offset += 16384) {
    binary += String.fromCharCode.apply(null, bytes.subarray(offset, offset + 16384));
  }
  return btoa(binary);
}

export async function close() {
  const previous = active;
  active = null;
  if (!previous) return;
  previous.closed = true;
  if (!previous.finished) {
    try { previous.stream.abort(); } catch (_) {}
  }
  try { await previous.reader?.cancel(); } catch (_) {}
}

export async function open(config, tag) {
  await close();
  const page = window.location;
  if (page.protocol !== 'https:' || (page.hostname !== 'youtube.com' && !page.hostname.endsWith('.youtube.com'))) throw new Error('Unsupported playback page');
  const captured = window.__totalMusicSabrContext;
  const useCaptured = captured && captured.videoId === config.videoId;
  const url = trustedMedia(useCaptured ? captured.url : config.serverAbrStreamingUrl);
  const state = { closed: false, finished: false, error: null, pending: null, offset: 0 };
  const nativeFetch = config.testFetch || fetch;
  const stream = new SabrStream({
    serverAbrStreamingUrl: url.href,
    videoPlaybackUstreamerConfig: useCaptured && captured.ustreamerBytes
      ? encode(captured.ustreamerBytes) : config.videoPlaybackUstreamerConfig,
    clientInfo: useCaptured && captured.clientInfoBytes
      ? ClientInfo.decode(captured.clientInfoBytes) : config.clientInfo,
    poToken: useCaptured ? captured.poToken : config.poToken,
    durationMs: config.durationMs,
    formats: config.formats,
    fetch: async (target, options) => {
      trustedMedia(target);
      if (state.closed) throw new Error('Download stopped');
      const headers = new Headers(options.headers || {});
      headers.delete('accept-encoding');
      headers.delete('cookie');
      headers.delete('authorization');
      const response = await nativeFetch(target, { ...options, headers, credentials: 'omit', redirect: 'error' });
      if (response.status !== 200) throw new Error('Media request rejected');
      if (!response.body) throw new Error('Empty media response');
      const network = response.body.getReader();
      let pending;
      let offset = 0;
      // GoogleVideo 4.1.1 exposes its JS controller as a normal property. Pace
      // network reads when more than 32 audio chunks await the Dart consumer.
      const body = new ReadableStream({
        async pull(controller) {
          while (!state.closed && stream.audioController?.desiredSize < -32) {
            await new Promise(resolve => setTimeout(resolve, 20));
          }
          if (state.closed) { await network.cancel(); controller.close(); return; }
          if (!pending) {
            const chunk = await network.read();
            if (chunk.done) { controller.close(); return; }
            pending = chunk.value;
            offset = 0;
          }
          const end = Math.min(offset + 65536, pending.length);
          controller.enqueue(pending.subarray(offset, end));
          offset = end;
          if (offset === pending.length) pending = null;
        },
        cancel() { return network.cancel(); },
      });
      return new Response(body, { status: response.status, headers: response.headers });
    },
  });
  state.stream = stream;
  stream.on('streamProtectionStatusUpdate', value => {
    if (value.status === 3) state.error = 'verification_expired';
  });
  stream.on('reloadPlayerResponse', () => { state.error = 'verification_expired'; });
  stream.on('finish', () => { state.finished = true; });
  const result = await stream.start({ audioFormat: tag, preferMP4: true,
    enabledTrackTypes: EnabledTrackTypes.AUDIO_ONLY, maxRetries: 1, stallDetectionMs: 10000 });
  state.reader = result.audioStream.getReader();
  active = state;
  return { ready: true };
}

export async function read() {
  const state = active;
  if (!state || state.closed) return { error: 'download_stopped' };
  if (state.error) return { error: state.error };
  try {
    if (!state.pending) {
      const next = await state.reader.read();
      if (next.done) return { done: true, data: '' };
      state.pending = next.value;
      state.offset = 0;
    }
    const end = Math.min(state.offset + CHUNK_BYTES, state.pending.length);
    const bytes = state.pending.subarray(state.offset, end);
    state.offset = end;
    if (end === state.pending.length) state.pending = null;
    return { done: false, data: encode(bytes) };
  } catch (_) { return { error: state.error || 'stream_rejected' }; }
}

globalThis.TotalMusicSabr = { open, read, close };
