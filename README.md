# Malik Fiber — ISP OnlineCER

Malik Fiber is a Flutter mobile application for managing ISP field operations. It uses the OnlineCER mobile API and is organized by functional team so that technicians see the work assigned to them.

## Features

- Bearer-token authentication and secure session storage
- Team-specific dashboards and work queues
- Survey requests, route calculation, voice notes, and survey submission
- Installation requests, inventory lookups, device scanning, and completion workflows
- Fiber splicing, verification, and closing stages
- ONU discovery and authorization workflows
- Tickets and notifications
- Field payment search, invoice review, collection, and collection requests
- Light and dark themes
- Network API override for local or alternative servers
- Lottie feedback animations and offline asset support for bundled images and animations

## Technology

- Flutter 3.35.7 / Dart 3.9.2
- Flutter Riverpod for state management
- GoRouter for navigation
- Dio for REST API communication
- Flutter Secure Storage for authentication tokens
- Freezed and JSON Serializable for models
- OpenStreetMap tiles for route display
- Android SDK 23 or newer

## Requirements

### Android development

Install:

1. **Flutter SDK** — stable channel 3.35.7 or a compatible stable release
2. **Dart SDK** — supplied with Flutter; this project declares Dart `^3.9.2`
3. **Android Studio** with:
   - Android SDK
   - Android SDK Platform Tools
   - Android SDK Command-line Tools
   - Android SDK Platform 36 when available
   - Android Emulator, if needed
4. **Java/JDK** — Android Studio's bundled JDK is sufficient
5. **Git**

On Windows, verify the setup:

```powershell
flutter doctor -v
flutter devices
```

Resolve every Android issue reported by `flutter doctor` before building, including missing SDK command-line tools and Android SDK licenses:

```powershell
flutter doctor --android-licenses
```

## 1. Get the source

```powershell
git clone https://github.com/haiider820/Onlinecer_isp_app.git
cd Onlinecer_isp_app
```

If you already have the project locally, open a terminal in the project root (the folder containing `pubspec.yaml`).

## 2. Install dependencies

```powershell
flutter clean
flutter pub get
```

Generate Freezed and JSON Serializable files only when models or annotations are changed:

```powershell
dart run build_runner build --delete-conflicting-outputs
```

## 3. Configure the API server

The production API URL is defined in `lib/core/constants/app_constants.dart`:

```text
https://ttsn.onlinecer.com/api/mobile
```

If the API server does not require an override, no environment file or additional configuration is needed.

To use another server at startup, pass `API_BASE_URL` with `--dart-define`:

```powershell
flutter run --dart-define=API_BASE_URL=https://your-server.example/api/mobile
```

Use the same setting for debug builds, tests, profile builds, and releases:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://your-server.example/api/mobile
```

The server URL must include the `/api/mobile` suffix when it is part of the backend route structure.

### Local development

The project includes a local URL constant:

```text
http://127.0.0.1:8000/api/mobile
```

Run against it from Windows desktop or Chrome:

```powershell
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/mobile
```

For an Android emulator, `127.0.0.1` refers to the emulator itself. Use the host machine address from the emulator:

```powershell
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/mobile
```

For a physical Android device, replace `10.0.2.2` with the computer's LAN IP address and make sure the device can reach port `8000`. Plain HTTP is allowed by the current Android manifest. HTTPS is recommended for production.

## 4. Run the application

List connected devices:

```powershell
flutter devices
```

Run in debug mode:

```powershell
flutter run
```

Run on a specific device:

```powershell
flutter run -d <device-id>
```

The app starts at the boot/login flow. Sign in with credentials provided by the API/backend administrator. Dashboard and available workflows depend on the signed-in user's team permissions.

## Android setup

The Android package currently uses:

- Package ID: `com.example.isp_onlinecer`
- Minimum SDK: 23 (Android 6.0)
- App label: `ISP 360`
- Internet, camera, microphone, fine location, and coarse location permissions

Before distributing a production build, change the package ID in `android/app/build.gradle.kts` and in the Android project structure.

The app currently declares these runtime permissions:

- Camera — barcode/MAC scanning
- Microphone — survey voice recording
- Fine and coarse location — route and location features
- Internet — API communication and map tiles

Android prompts for location, camera, and microphone access only when the relevant feature is used.

### Debug APK

```powershell
flutter build apk --debug
```

### Release APK

```powershell
flutter build apk --release
```

### Split release APKs by CPU architecture

```powershell
flutter build apk --release --split-per-abi
```

Generated APK files are located under:

```text
build/app/outputs/flutter-apk/
```

### App bundle for Google Play

```powershell
flutter build appbundle --release
```

The generated bundle is under:

```text
build/app/outputs/bundle/release/
```

## Android release signing

The current release configuration uses the Android debug signing key. This is suitable for internal testing only and is not appropriate for Play Store distribution.

Before production release:

1. Create a private upload keystore.
2. Store the keystore and passwords outside source control.
3. Add signing values to `android/key.properties`.
4. Update `android/app/build.gradle.kts` to load and use the release signing configuration.
5. Test the signed release on a physical device.
6. Use the same upload key for future releases.

Never commit the keystore or keystore passwords.

## iOS and web notes

An iOS project and web entry point are present in the repository. The Android implementation is the primary verified mobile target. iOS and web builds may require additional platform configuration and feature-specific browser or Apple permissions, especially for camera, location, secure storage, audio recording, and background data access.

The app is not currently a desktop application configuration target for Windows, despite Flutter's desktop tooling being detected on some development machines.

## Quality checks

Run the static analyzer:

```powershell
flutter analyze
```

Run all tests:

```powershell
flutter test
```

Run a specific test file:

```powershell
flutter test test/survey/survey_flow_test.dart
```

Format Dart source files:

```powershell
dart format lib test
```

## Project structure

```text
lib/
├── core/                 App constants, networking, router, storage, and theme
├── features/             Authentication and functional team features
├── models/               API models and generated model code
├── shared/               Shared widgets and common UI components
└── main.dart             Application entry point

assets/
├── images/               Logos and bundled images
├── lottie/               Loading, empty-state, and success animations
└── fonts/                Additional font assets

test/                     Widget, repository, routing, and flow tests
android/                  Android platform project
ios/                      iOS platform project
web/                      Web platform entry point
```

## API dependency

The app requires a compatible OnlineCER backend. It does not contain or start the backend server.

Successful setup requires:

- A reachable API URL
- Valid user accounts
- Backend team assignments
- Working connection-request endpoints
- Server access to any required inventory, route, payment, and notification data
- HTTPS certificates or HTTP networking configured as appropriate

Authentication uses the bearer token returned by the login endpoint. The app sends the token automatically in API authorization headers.

## Troubleshooting

### `flutter pub get` fails

- Check internet access to pub.dev.
- Run `flutter doctor -v`.
- Remove stale build state with `flutter clean`, then run `flutter pub get` again.

### Android licenses are missing

```powershell
flutter doctor --android-licenses
```

### Device is not detected

- Enable USB debugging on the Android device.
- Install or start an Android emulator.
- Restart the ADB server:

```powershell
adb kill-server
adb start-server
flutter devices
```

### API requests fail on a physical device

- Confirm the mobile device is on the same network as the server.
- Replace `127.0.0.1` or `10.0.2.2` with the server computer's LAN IP.
- Confirm the server port is open through the firewall.
- Confirm the API base URL already includes `/api/mobile`.
- Use HTTPS for a deployed production server.

### Camera, location, or microphone does not work

- Grant the permission in Android app settings.
- Reinstall the app after a permission manifest change.
- Test on a physical device if the emulator hardware feature is unavailable.

### Fonts do not appear immediately

The app uses Google Fonts through `google_fonts`. An internet connection is needed for initial font retrieval and caching. Bundled assets and API access are otherwise independent of Firebase setup.

## Security notes

- Do not commit API keys, keystores, passwords, private tokens, or secret configuration files.
- Keep production API URLs and credentials outside screenshots and source control where possible.
- Replace the debug Android signing configuration before Play Store distribution.
- Use HTTPS for production servers and keep the Android cleartext setting limited to development builds.

## Version

- Application version: `1.0.0+1`
- Package name: `isp_onlinecer`
