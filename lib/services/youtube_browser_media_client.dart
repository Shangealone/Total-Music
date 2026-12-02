import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import 'youtube_session.dart';

/// Keep media requests in the browser that obtained the playback proof. Only
/// bounded media ranges cross the bridge; account cookies stay in the browser.
class YoutubeBrowserMediaClient extends http.BaseClient {
  YoutubeBrowserMediaClient(this.controller);
  final InAppWebViewController controller;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.scheme != 'https' ||
        !request.url.host.endsWith('.googlevideo.com') ||
        !['GET', 'HEAD'].contains(request.method)) {
      throw const YoutubeAccountException('Unsupported YouTube media request.');
    }
    final result = await controller
        .callAsyncJavaScript(
          functionBody: youtubeMediaFetchScript,
          arguments: {
            'url': request.url.toString(),
            'method': request.method,
            'range': request.headers['range'],
          },
        )
        .timeout(const Duration(seconds: 15));
    if (result?.error != null || result?.value is! Map) {
      debugPrint('YouTube browser media: ${request.method}, fetch failed');
      throw const YoutubeAccountException(
        'The verified YouTube browser could not retrieve this media. Please try again.',
      );
    }
    final value = result!.value as Map;
    debugPrint('YouTube browser media: ${request.method}, HTTP ${value['status']}');
    final bytes = base64Decode(value['data'] as String);
    return http.StreamedResponse(
      Stream.value(bytes),
      value['status'] as int,
      request: request,
      headers: Map<String, String>.from(value['headers'] as Map),
    );
  }
}

// Executed by callAsyncJavaScript with the named arguments above. Kept as one
// constant so the exact code used on the phone can also be tested in Node.
const youtubeMediaFetchScript = r'''
const target = new URL(url);
const page = window.location;
if (target.protocol !== 'https:' || !target.hostname.endsWith('.googlevideo.com') ||
    page.protocol !== 'https:' || (page.hostname !== 'youtube.com' && !page.hostname.endsWith('.youtube.com'))) {
  throw new Error('Unsupported media origin');
}
if (method !== 'GET' && method !== 'HEAD') throw new Error('Unsupported method');
const probe = method === 'HEAD';
const requestHeaders = {};
if (probe) requestHeaders.Range = 'bytes=0-0';
else if (range) requestHeaders.Range = range;
const response = await fetch(target.href, {
  method: 'GET', headers: requestHeaders, credentials: 'omit', redirect: 'error'
});
const responseHeaders = {};
response.headers.forEach((value, key) => { responseHeaders[key.toLowerCase()] = value; });
if (response.status !== 200 && response.status !== 206) {
  if (response.body) await response.body.cancel();
  return {status: response.status, headers: responseHeaders, data: ''};
}
if (probe) {
  const reader = response.body && response.body.getReader();
  if (reader) { await reader.read(); await reader.cancel(); }
  const contentRange = new RegExp('^bytes [0-9]+-[0-9]+/([0-9]+)$').exec(responseHeaders['content-range'] || '');
  if (contentRange) responseHeaders['content-length'] = contentRange[1];
  return {status: 200, headers: responseHeaders, data: ''};
}
const reader = response.body.getReader();
const chunks = [];
let size = 0;
try {
  while (true) {
    const chunk = await reader.read();
    if (chunk.done) break;
    size += chunk.value.length;
    if (size > 8388608) throw new Error('Media range too large');
    chunks.push(chunk.value);
  }
} finally { await reader.cancel(); }
let binary = '';
for (const chunk of chunks) {
  for (let index = 0; index < chunk.length; index += 16384) {
    binary += String.fromCharCode.apply(null, chunk.subarray(index, index + 16384));
  }
}
return {status: response.status, headers: responseHeaders, data: btoa(binary)};
''';
