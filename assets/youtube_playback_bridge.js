(function () {
  'use strict';
  const host = window.location.hostname;
  if (host !== 'youtube.com' && !host.endsWith('.youtube.com')) return;
  if (window.__totalMusicPlaybackBridge) return;
  window.__totalMusicPlaybackBridge = true;

  function field(bytes, wanted) {
    let offset = 0;
    function integer() {
      let value = 0;
      let multiplier = 1;
      for (let count = 0; count < 10 && offset < bytes.length; count++) {
        const byte = bytes[offset++];
        value += (byte & 127) * multiplier;
        if (!(byte & 128)) return value;
        multiplier *= 128;
      }
      throw new Error('Invalid playback data');
    }
    while (offset < bytes.length) {
      const tag = integer();
      const number = Math.floor(tag / 8);
      const wire = tag & 7;
      if (!number) throw new Error('Invalid playback field');
      if (wire === 2) {
        const length = integer();
        if (!Number.isSafeInteger(length) || length > bytes.length - offset) throw new Error('Invalid playback size');
        const value = bytes.subarray(offset, offset + length);
        offset += length;
        if (number === wanted) return value;
      } else if (wire === 0) {
        integer();
      } else if (wire === 1) {
        offset += 8;
      } else if (wire === 5) {
        offset += 4;
      } else {
        throw new Error('Unsupported playback field');
      }
      if (offset > bytes.length) throw new Error('Incomplete playback data');
    }
    return null;
  }

  function publish(token, sabrContext) {
    if (!token || token.length > 16384) return;
    const videoId = new URL(window.location.href).searchParams.get('v');
    if (!videoId || document.querySelector('.ad-showing')) return;
    if (sabrContext) window.__totalMusicSabrContext = { ...sabrContext, videoId: videoId, poToken: token };
    const message = { videoId: videoId, token: token };
    function deliver() {
      const bridge = window.flutter_inappwebview;
      if (bridge && typeof bridge.callHandler === 'function') {
        Promise.resolve(bridge.callHandler('totalMusicPlaybackToken', message)).catch(function () {});
      }
    }
    if (window.flutter_inappwebview) deliver();
    else window.addEventListener('flutterInAppWebViewPlatformReady', deliver, { once: true });
  }

  function capture(url, body) {
    try {
      const target = new URL(url, window.location.href);
      if (target.protocol !== 'https:' || !target.hostname.endsWith('.googlevideo.com')) return;
      if (target.pathname !== '/videoplayback' || target.searchParams.get('source') === 'yt_ads') return;
      const queryToken = target.searchParams.get('pot');
      if (queryToken) publish(queryToken);
      let bytes;
      if (body instanceof ArrayBuffer) bytes = new Uint8Array(body);
      else if (ArrayBuffer.isView(body)) bytes = new Uint8Array(body.buffer, body.byteOffset, body.byteLength);
      else return;
      if (bytes.length > 1048576) return;
      // VideoPlaybackAbrRequest.streamer_context (19), StreamerContext.po_token (2).
      // Read only the playback proof; no request body or cookies cross the bridge.
      const context = field(bytes, 19);
      const token = context && field(context, 2);
      if (!token || !token.length || token.length > 12288) return;
      let binary = '';
      for (const byte of token) binary += String.fromCharCode(byte);
      publish(btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''), {
        url: target.href,
        clientInfoBytes: field(context, 1)?.slice(),
        ustreamerBytes: field(bytes, 5)?.slice(),
      });
    } catch (_) {
      // Observing a request must never interrupt YouTube's own playback.
    }
  }

  const originalFetch = window.fetch;
  if (originalFetch) window.fetch = function (input, init) {
    const url = typeof input === 'string' || input instanceof URL ? input.toString() : input.url;
    capture(url, init && init.body);
    if (input && typeof input.clone === 'function' && (!init || !init.body)) {
      try {
        const target = new URL(url, window.location.href);
        if (target.protocol === 'https:' && target.hostname.endsWith('.googlevideo.com')) {
          input.clone().arrayBuffer().then(function (body) { capture(url, body); }).catch(function () {});
        }
      } catch (_) {}
    }
    return originalFetch.apply(this, arguments);
  };

  const xhr = window.XMLHttpRequest && window.XMLHttpRequest.prototype;
  if (xhr) {
    const originalOpen = xhr.open;
    const originalSend = xhr.send;
    const urls = new WeakMap();
    xhr.open = function (method, url) {
      urls.set(this, url);
      return originalOpen.apply(this, arguments);
    };
    xhr.send = function (body) {
      capture(urls.get(this), body);
      return originalSend.apply(this, arguments);
    };
  }
})();
