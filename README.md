# PixelBridge apps (v3 — phone-first private device mode)

> Architecture decision: the phone is the source of truth, Windows keeps only
> a temporary local cache, and the clients do not use Supabase or Lovable. See
> `docs/architecture/0001-platform-architecture.md` and
> `docs/delivery/phase-1-plan.md`.

The apps use local device identity and a direct encrypted phone transport. Messages, contacts, photos, music, files, notifications, and clipboard content are not sent to a cloud database. The Play-safe Android build does not request restricted SMS or call-log permissions.

## Android
```
cd mobile
flutter create . --platforms=android --org app.pixelbridge --project-name pixelbridge_mobile
flutter pub get
flutter run
```
Then copy `android_overrides/AndroidManifest.xml` over `android/app/src/main/AndroidManifest.xml`
and the Kotlin files into `android/app/src/main/kotlin/app/pixelbridge/mobile/`.

## Windows
```
cd desktop
flutter create . --platforms=windows --project-name pixelbridge_desktop
flutter pub get
flutter run -d windows
```

## Pairing
Open the PC app → Pair a phone → a QR code and 6-digit code appear. In the phone app, scan it or type the code.
Pairing uses a short-lived random code and an encrypted Wi-Fi/Bluetooth transport.

## Settings
The Android listing is intended to be a paid one-time download configured in Google Play Console. No subscription or in-app billing code is required.
