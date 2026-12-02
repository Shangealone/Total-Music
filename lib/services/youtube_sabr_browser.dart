import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'youtube_sabr_playback.dart';
import 'youtube_session.dart';

class YoutubeSabrBrowser {
  YoutubeSabrBrowser(this.controller);
  final InAppWebViewController controller;
  static Future<String>? _module;

  Future<Map> _call(
    String body, {
    Map<String, dynamic> arguments = const {},
  }) async {
    final result = await controller
        .callAsyncJavaScript(functionBody: body, arguments: arguments)
        .timeout(const Duration(seconds: 15));
    if (result?.error != null || result?.value is! Map) {
      throw const YoutubeAccountException(
        'YouTube could not provide this audio stream. Please try again.',
      );
    }
    final value = result!.value as Map;
    if (value['error'] != null) {
      final expired = value['error'] == 'verification_expired';
      debugPrint(
        'YouTube audio stream error: ${expired ? 'verification_expired' : 'stream_rejected'}',
      );
      throw YoutubeAccountException(
        expired
            ? 'YouTube playback verification expired. Retry Download to refresh it.'
            : 'YouTube could not provide this audio stream. Please try again.',
      );
    }
    return value;
  }

  Stream<List<int>> getStream(YoutubeSabrPlayback playback, int tag) async* {
    final module = await (_module ??= rootBundle.loadString(
      'assets/youtube_sabr.js',
    ));
    await controller.evaluateJavascript(source: module);
    await _call(
      'return await TotalMusicSabr.open(config, tag);',
      arguments: {'config': playback.config, 'tag': tag},
    );
    var bytes = 0;
    try {
      while (true) {
        final next = await _call('return await TotalMusicSabr.read();');
        if (next['done'] == true) break;
        final chunk = base64Decode(next['data'] as String);
        bytes += chunk.length;
        if (chunk.isNotEmpty) yield chunk;
      }
      if (bytes == 0) {
        throw const YoutubeAccountException(
          'YouTube returned an empty audio stream. Please try again.',
        );
      }
      debugPrint('YouTube audio stream completed: $bytes bytes');
    } finally {
      try {
        await controller.callAsyncJavaScript(
          functionBody: 'await TotalMusicSabr.close();',
        );
      } catch (_) {}
    }
  }
}
