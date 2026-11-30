import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'party_vault.dart';

/// The phone's Party Roll identity: no account, no sign-in. On first use the
/// phone makes an Ed25519 key pair; the private half stays on the phone
/// (PartyVault) and every request to the server is signed with it, so no one
/// can act as someone else. The public half is the member id the server
/// knows, alongside the name from onboarding.
///
/// Losing it (a new phone with no backup) loses nothing that matters:
/// rejoining by the link is always allowed during the event, and a host can
/// hand back the old name and photos ("Is this you?").
class PartyIdentity {
  PartyIdentity._(this._pair, this.publicKey);

  static final _ed = Ed25519();

  final SimpleKeyPair _pair;
  final List<int> publicKey;

  /// The member id: the public key, base64url without padding.
  String get id => base64Url.encode(publicKey).replaceAll('=', '');

  /// The saved identity, or a new one (saved before it's returned).
  static Future<PartyIdentity> load(PartyVault vault) async {
    final saved = await vault.read(PartyVault.key);
    if (saved != null) {
      try {
        final seed = base64Decode(saved);
        if (seed.length == 32) return await _from(await _ed.newKeyPairFromSeed(seed));
      } on FormatException {
        // (a damaged copy: a new identity, and the host can merge)
      }
    }
    final pair = await _ed.newKeyPair();
    final seed = await pair.extractPrivateKeyBytes();
    await vault.write(PartyVault.key, base64Encode(seed));
    return _from(pair);
  }

  static Future<PartyIdentity> _from(SimpleKeyPair pair) async {
    final pub = await pair.extractPublicKey();
    return PartyIdentity._(pair, pub.bytes);
  }

  /// A signature over [message], base64url (requests carry it with the
  /// method, path, time and body hash; the server checks it with [id]).
  Future<String> sign(List<int> message) async {
    final sig = await _ed.sign(message, keyPair: _pair);
    return base64Url.encode(sig.bytes).replaceAll('=', '');
  }

  /// Checks [signature] by the holder of [memberId] (tests; the server does
  /// the same).
  static Future<bool> verify(List<int> message, String signature, String memberId) async {
    List<int> b64(String s) => base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));
    return _ed.verify(
      message,
      signature: Signature(
        b64(signature),
        publicKey: SimplePublicKey(b64(memberId), type: KeyPairType.ed25519),
      ),
    );
  }
}
