import 'dart:io';

// Older set-top boxes often report a phone UI mode even without a touchscreen.
// Keep this fork's Android build usable on those devices as well.
final bool isTvBuild = Platform.isAndroid ||
    const bool.fromEnvironment('KAZUMI_TV');
