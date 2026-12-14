import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';

class WebViewFeatureService {
  WebViewFeatureService._();

  static bool? _isDocumentStartScriptSupported;

  static Future<void> initialize() async {
    if (Platform.isAndroid) {
      try {
        _isDocumentStartScriptSupported = await PlatformWebViewFeature.static()
            .isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
            .timeout(const Duration(seconds: 4));
      } catch (error) {
        // Some TV firmware omits WebView. Rules not using it can still run.
        _isDocumentStartScriptSupported = false;
        debugPrint('WebView feature detection unavailable: $error');
      }
    }
  }

  static bool get isDocumentStartScriptSupported =>
      _isDocumentStartScriptSupported ?? false;
}
