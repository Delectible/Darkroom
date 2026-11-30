import 'dart:math' as math;

/// Party Roll invites: one code, three ways in. The QR and the link are the
/// same web address (it opens the app when it's installed, else a page with
/// the store buttons and the web gallery); the code alone can be typed.
///
///   https://darkroomcamera.app/p/<code>   (QR, share sheet)
///   darkroom://party/<code>                (the app's own link)
///
/// Codes are 10 characters of Crockford base32 (no I, L, O or U: nothing
/// to misread), about 50 bits: too many to guess, with the server limiting
/// tries. Shown as two groups of five.
abstract final class PartyInvite {
  static const host = 'darkroomcamera.app';
  static const length = 10;
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static String linkFor(String code) => 'https://$host/p/$code';

  /// A fresh random code.
  static String newCode([math.Random? random]) {
    final r = random ?? math.Random.secure();
    return String.fromCharCodes([for (var i = 0; i < length; i++) _alphabet.codeUnitAt(r.nextInt(32))]);
  }

  /// "7KQMX TW2PA" for reading out.
  static String display(String code) =>
      code.length == length ? '${code.substring(0, 5)} ${code.substring(5)}' : code;

  /// A typed or pasted code, cleaned up (case, spaces, dashes, look-alike
  /// letters), or null if it can't be one. A whole pasted link works too.
  static String? normalize(String typed) {
    final fromLink = codeOf(Uri.tryParse(typed.trim()));
    if (fromLink != null) return fromLink;
    final b = StringBuffer();
    for (final c in typed.toUpperCase().split('')) {
      final m = switch (c) {
        'O' => '0',
        'I' || 'L' => '1',
        _ => c,
      };
      if (_alphabet.contains(m)) {
        b.write(m);
      } else if (!' -_.'.contains(c)) {
        return null;
      }
    }
    return b.length == length ? b.toString() : null;
  }

  /// The invite code in a link (any of ours), or null.
  static String? codeOf(Uri? uri) {
    if (uri == null) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String? raw;
    if ((uri.scheme == 'https' || uri.scheme == 'http') && (uri.host == host || uri.host == 'www.$host')) {
      if (segs.length >= 2 && segs[0] == 'p') raw = segs[1];
    } else if (uri.scheme == 'darkroom') {
      // darkroom://party/<code>, darkroom://open/party/<code>
      final parts = [if (uri.host.isNotEmpty && uri.host != 'open') uri.host, ...segs];
      if (parts.length >= 2 && parts[0] == 'party') raw = parts[1];
    }
    if (raw == null) return null;
    final up = raw.toUpperCase();
    return up.length == length && up.split('').every(_alphabet.contains) ? up : null;
  }
}
