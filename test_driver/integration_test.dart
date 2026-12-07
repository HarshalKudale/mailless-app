import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Saves the screenshots the test takes into $SHOTS, when set.
Future<void> main() => integrationDriver(
  onScreenshot: (name, bytes, [args]) async {
    final folder = Platform.environment['SHOTS'];
    if (folder != null) await File('$folder/$name.png').writeAsBytes(bytes);
    return true;
  },
);
