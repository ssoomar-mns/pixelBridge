# PixelBridge Privacy Policy (release draft)

**Effective date:** 2026-10-30

PixelBridge mirrors selected Android device data to a paired Windows PC over a direct, encrypted local connection. PixelBridge does not use Supabase, Lovable, an advertising SDK, or a cloud content database.

## Data handled

With the user's permission, the Android app can read contacts, notifications, photos, videos, audio metadata, files, battery/Wi-Fi status, and clipboard content so those items can be displayed on the paired PC. The app may store a short-lived local cache on each device to make the interface responsive. Pairing tokens and credentials are stored using Android Keystore or Windows DPAPI.

PixelBridge's Google Play build does **not** request or access SMS or call-log permissions. Those restricted permissions are not required for installation or pairing.

## Sharing and retention

Data is transmitted only between the paired Android device and Windows PC using authenticated AES-GCM encryption over the local Wi-Fi or Bluetooth connection. PixelBridge does not sell data or share it with advertisers. The user can unpair a device and clear the local cache from the app; uninstalling the app removes its local storage.

## Security

Pairing uses a short-lived one-time code and a high-entropy token. The token is not sent as plaintext application data. Transport messages are authenticated and encrypted. Users should pair only with a trusted PC and use the latest release.

## Contact and changes

For privacy questions, contact the publisher through the support email configured in the Google Play Console. This draft must be published at a stable HTTPS URL and linked from the Play listing before submission. Updates to this policy will be posted at that URL.
