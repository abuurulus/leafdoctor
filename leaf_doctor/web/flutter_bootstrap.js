{{flutter_js}}
{{flutter_build_config}}

// No service worker: Flutter's caches the old app and shows an update only one reload late (or never on a
// farmer's phone). The server sends Cache-Control: no-cache instead, so a new version shows on the next visit.
_flutter.loader.load();
