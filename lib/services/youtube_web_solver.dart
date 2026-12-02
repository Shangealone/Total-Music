import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
// youtube_explode_dart exposes custom JS solvers but not its EJS base adapter.
// Keep these imports together so a library upgrade can be checked explicitly.
// ignore: implementation_imports
import 'package:youtube_explode_dart/src/reverse_engineering/challenges/ejs/base_ejs_solver.dart';
// ignore: implementation_imports
import 'package:youtube_explode_dart/src/reverse_engineering/challenges/ejs/ejs.dart';
// ignore: implementation_imports
import 'package:youtube_explode_dart/src/reverse_engineering/challenges/js_challenge.dart';

class YoutubeWebSolver extends BaseEJSSolver {
  HeadlessInAppWebView? _webView;
  Future<InAppWebViewController>? _ready;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  @override
  Future<Map<String, String?>> solveBulk(
    String playerUrl,
    Map<JSChallengeType, List<String>> requests,
  ) async {
    try {
      final result = await super.solveBulk(playerUrl, requests);
      debugPrint(
        'YouTube decoder: ${result.values.where((value) => value != null).length}/${requests.values.fold<int>(0, (count, values) => count + values.length)} decoded',
      );
      return result;
    } catch (error) {
      debugPrint('YouTube decoder error: ${error.runtimeType}');
      rethrow;
    }
  }

  Future<InAppWebViewController> _initialize() async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    final loaded = Completer<InAppWebViewController>();
    final webView = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(
        data: '<!doctype html><html><body></body></html>',
      ),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onLoadStop: (controller, _) {
        if (!loaded.isCompleted) loaded.complete(controller);
      },
    );
    _webView = webView;
    await webView.run();
    final controller = await loaded.future.timeout(const Duration(seconds: 15));
    final modules = await EJSBuilder.getJSModules().timeout(
      const Duration(seconds: 20),
    );
    if (_disposed) throw StateError('YouTube decoder was closed.');
    await controller.evaluateJavascript(source: modules);
    final available = await controller.evaluateJavascript(
      source: "typeof jsc === 'function'",
    );
    debugPrint('YouTube decoder ready: ${available == true}');
    if (available != true) throw StateError('YouTube decoder could not start.');
    return controller;
  }

  @override
  Future<String> executeJavaScript(String jsCode) {
    final result = _queue.then((_) async {
      if (_disposed) throw StateError('YouTube decoder was closed.');
      final controller = await (_ready ??= _initialize().catchError((
        Object error,
        StackTrace stackTrace,
      ) async {
        _ready = null;
        await _webView?.dispose();
        _webView = null;
        Error.throwWithStackTrace(error, stackTrace);
      }));
      final value = await controller
          .evaluateJavascript(source: jsCode)
          .timeout(const Duration(seconds: 20));
      if (value is! String) {
        throw StateError('YouTube decoder returned no result.');
      }
      return value;
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_webView?.dispose());
  }
}
