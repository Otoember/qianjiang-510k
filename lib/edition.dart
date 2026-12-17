import 'dart:io';

bool get desktopTable => Platform.isWindows;

/// Set at build time. The app has no switch for changing editions.
const memberOnly = bool.fromEnvironment('QJ_MEMBER');
const appTitle = memberOnly ? '潜江510K成员版' : '潜江510K';
