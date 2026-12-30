import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android's share sheet shows a picture for a video only if our provider
/// says beforehand that it has one (ShareThumbnailProvider.kt): 1.3.0 to
/// 2.6.14 could make it but never said so, and the sheet showed a file name.
void main() {
  test('the share provider offers a picture for videos', () {
    final src = File('android/app/src/main/kotlin/com/dingo/darkroom/ShareThumbnailProvider.kt')
        .readAsStringSync();
    expect(src, contains('override fun getStreamTypes('));
    expect(src, contains('FLAG_SUPPORTS_THUMBNAIL'));
    expect(src, contains('override fun openTypedAssetFile('));
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:name=".ShareThumbnailProvider"'));
  });
}
