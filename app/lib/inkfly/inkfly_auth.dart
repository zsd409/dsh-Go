import 'package:webview_flutter/webview_flutter.dart';

import '../remote/secret_store.dart';

const _cookieName = 'inkfly_admin';

class InkflyCookieStore {
  InkflyCookieStore(this._secrets);
  final SecretStore _secrets;

  Future<String?> read() => _secrets.read(_cookieName);
  Future<void> write(String? value) {
    final cookie = value?.trim() ?? '';
    if (cookie.isEmpty) return _secrets.delete(_cookieName);
    if (RegExp(r'[\x00-\x20\x7f;,]').hasMatch(cookie)) {
      throw const FormatException('Invalid admin cookie');
    }
    return _secrets.write(_cookieName, cookie);
  }
}

class InkflyCookieBridge {
  const InkflyCookieBridge({this.setCookie});
  final Future<void> Function(WebViewCookie)? setCookie;

  Future<bool> inject(String? value) async {
    if (setCookie == null && WebViewPlatform.instance == null) return false;
    try {
      final write = setCookie ?? WebViewCookieManager().setCookie;
      await write(WebViewCookie(name: _cookieName, value: value ?? '', domain: '.inkfly.icu', path: '/'))
          .timeout(const Duration(seconds: 2));
      return true;
    } catch (_) {
      // The WebView backend can be registered without platform cookie support.
      return false;
    }
  }
}
// ~ Inkfly
