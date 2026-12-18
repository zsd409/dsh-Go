import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../remote/secret_store.dart';

const inkflyAdminCookieName = 'inkfly_admin';
const _ownerPasskeyName = 'inkfly_owner_passkey';

class InkflyCookieStore {
  InkflyCookieStore(this._secrets);
  final SecretStore _secrets;

  Future<String?> read() => _secrets.read(inkflyAdminCookieName);
  Future<void> write(String? value) {
    final cookie = value?.trim() ?? '';
    if (cookie.isEmpty) return _secrets.delete(inkflyAdminCookieName);
    if (RegExp(r'[\x00-\x20\x7f;,]').hasMatch(cookie)) {
      throw const FormatException('Invalid admin cookie');
    }
    return _secrets.write(inkflyAdminCookieName, cookie);
  }

  Future<String?> readOwnerPasskey() => _secrets.read(_ownerPasskeyName);

  Future<void> writeOwnerPasskey(String? value) =>
      value == null || value.isEmpty ? _secrets.delete(_ownerPasskeyName) : _secrets.write(_ownerPasskeyName, value);

  Future<String?> readOwnerToken() async {
    final passkey = await readOwnerPasskey();
    return passkey == null ? null : sha256.convert(utf8.encode('ql-v2:$passkey')).toString().substring(0, 32);
  }
}

class InkflyCookieBridge {
  const InkflyCookieBridge({this.setCookie});
  final Future<void> Function(WebViewCookie)? setCookie;

  Future<bool> inject(String? value) async {
    if (setCookie == null && WebViewPlatform.instance == null) return false;
    try {
      final write = setCookie ?? WebViewCookieManager().setCookie;
      await write(WebViewCookie(name: inkflyAdminCookieName, value: value ?? '', domain: '.inkfly.icu', path: '/'))
          .timeout(const Duration(seconds: 2));
      return true;
    } catch (_) {
      // The WebView backend can be registered without platform cookie support.
      return false;
    }
  }
}
// ~ Inkfly
