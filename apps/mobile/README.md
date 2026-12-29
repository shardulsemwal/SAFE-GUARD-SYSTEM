# safeguard

SafeGuard emergency response system

## Foreground-only iOS location builds

The pinned geolocator Apple Swift Package reads `BYPASS_PERMISSION_LOCATION_ALWAYS`
when packages are resolved. Run Flutter through the wrapper so location builds
request only When In Use authorization:

```sh
sh tool/ios_foreground.sh run
sh tool/ios_foreground.sh build ios
```

Pass any device or non-secret environment arguments after `run` as usual. The
Xcode build guard rejects builds without the flag. After changing geolocator or
resolving Swift packages again, verify the compiled plugin references When In
Use authorization and not Always authorization. Location is checked only on
user request; no background location mode is configured.

Last-known location fallback has passed automated tests. It has not been
physically verified on the iPhone; the device obtained a current location
during the controlled test.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
