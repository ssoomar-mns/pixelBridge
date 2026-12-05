# Google Play release checklist

## Completed in source

- Removed `READ_SMS`, `READ_CALL_LOG`, and Play Billing permissions from the release manifest.
- Removed the in-app subscription/purchase code; the app is intended to be priced as a paid download in Play Console.
- Target SDK is Android API 36.
- Release builds fail closed unless a production/upload keystore is explicitly configured.
- Pairing codes are random and expire after five minutes.
- Pairing tokens and local credentials use Android Keystore or Windows DPAPI.
- LAN and Bluetooth payloads use authenticated AES-GCM encryption.

## Required before submission

- Configure Play App Signing and build a signed production AAB with a non-debug upload key.
- Publish `privacy-policy.md` at a public HTTPS URL and add it to the Play Console and in-app support/settings.
- Complete Data Safety, App Content, content rating, target-audience, and permission declarations accurately.
- Provide a support email and account/data deletion instructions if any account data is introduced.
- Test on supported Android versions and at least one Pixel device plus a non-Pixel Android device over Wi-Fi and Bluetooth.
- Capture store screenshots from the signed release build and provide a short feature description.

## Feature limitation

The Play-safe build intentionally does not read SMS or call history because Google Play restricts those permissions to default-handler or approved exception use cases. Messaging and call-log mirroring must not be advertised as available until a compliant default-handler/approved-exception design is implemented.
