import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where Party Roll keeps what must outlive a reinstall or a new phone: the
/// phone's secret key, an invite still waiting to be opened, and the events
/// it joined.
///
/// iPhone: the keychain (AppDelegate PartyVault), synced with iCloud
/// Keychain, kept when the app is deleted, restored from an encrypted backup
/// or Quick Start. Android: Google Block Store for the key (made for this:
/// survives a reinstall, moves with Google's restore to a new phone) plus a
/// backed-up preferences file for all three (PartyVault.kt).
///
/// The app's own preferences hold a copy too, read first and used where
/// there's no native side (tests, other platforms).
class PartyVault {
  PartyVault(this._prefs);

  static const _channel = MethodChannel('darkroom/party');
  static const key = 'key';
  static const invite = 'invite';
  static const events = 'events';

  final SharedPreferencesWithCache? _prefs;

  static String _pref(String name) => 'party.vault.$name';

  /// Native first (the copy that survives), then the app's own.
  Future<String?> read(String name) async {
    try {
      final v = await _channel.invokeMethod<String>('get', name);
      if (v != null && v.isNotEmpty) return v;
    } on MissingPluginException {
      // (no native side)
    } on PlatformException catch (e) {
      debugPrint('PartyVault get $name: $e');
    }
    return _prefs?.getString(_pref(name));
  }

  Future<void> write(String name, String? value) async {
    try {
      await _channel.invokeMethod<bool>('set', {'name': name, 'value': value});
    } on MissingPluginException {
      // (no native side)
    } on PlatformException catch (e) {
      debugPrint('PartyVault set $name: $e');
    }
    if (value == null) {
      await _prefs?.remove(_pref(name));
    } else {
      await _prefs?.setString(_pref(name), value);
    }
  }

  /// Every key this keeps in the app's preferences (PrefKeys.all).
  static Set<String> get prefKeys => {_pref(key), _pref(invite), _pref(events)};
}
