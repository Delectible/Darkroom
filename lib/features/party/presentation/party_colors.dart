import 'package:flutter/widgets.dart';

/// Party Roll's own colour: a darkroom safelight yellow that nothing else in
/// the app uses, so it always means "your shots go to the event".
abstract final class PartyColors {
  static const safelight = Color(0xFFF2C14E);

  /// Text and marks on the yellow.
  static const ink = Color(0xFF2A1F05);

  /// A dark ground with a yellow cast (panels, the stepped-out chip).
  static const night = Color(0xFF241C08);
}
