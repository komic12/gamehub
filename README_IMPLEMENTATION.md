# GameHub by Komic - implementation overview

## Consumer features

- Play Chess, Checkers and Ludo on one device or with friends nearby.
- Challenge the Chess or Checkers computer.
- Create and join rooms with room codes or QR invitations.
- Host or join tournaments with synchronized brackets and standings.
- Keep a local player profile, match history, statistics, achievements and leaderboards.
- Manage saved friends, invitations and personal settings.
- Use a dark charcoal, purple and gold visual identity.

## Current limitations

- There is no cloud account or internet multiplayer backend.
- Nearby play requires compatible devices and suitable local conditions.
- Physical Android-device and tablet testing remains required.
- The app does not display or advertise internal connection details.
- Reconnection is available while the active game host remains available.
- Host migration and recovery after a host app restart are not implemented.

## Development commands

```powershell
flutter pub get
flutter run
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
flutter build appbundle --release
```

Release APK:

```text
build\app\outputs\flutter-apk\app-release.apk
```

Release App Bundle:

```text
build\app\outputs\bundle\release\app-release.aab
```
