# PixelBridge — Flutter Developer Handoff

**Scope:** Build, fix and ship the PixelBridge **Android** and **Windows** apps from the `mobile/` and `desktop/` folders in this repository.
**Owner:** Shams Soomar (ssoomar@mnsdynamics.com)
**Date:** 28 Oct 2026

---

## 1. What PixelBridge is

PixelBridge links an Android phone (Pixel 10 first, also Samsung and OnePlus) to a Windows 11 PC. Phase 1 features:

| Feature | Phone app | PC app | Website |
|---|---|---|---|
| Sign in (same account everywhere) | ✅ | ✅ | ✅ |
| Device pairing (QR or 6-digit code) | scans/enters code | shows code | shows or enters code |
| Notification sync | sends | receives + Windows toast | shows list |
| Clipboard sync | send / receive | auto send / receive | send / view |
| Battery monitoring | sends | shows | shows |
| Dashboard | ✅ | ✅ | ✅ |
| Referrals, support tickets | support | referrals, support | ✅ |

Supabase and Lovable are no longer runtime dependencies. The phone is the source of truth; Windows uses temporary local storage only. Direct encrypted transport, Google/Microsoft identity, and store billing remain separate release work.

---

## 2. Architecture

```text
 Android app ─┐                         ┌─ Website (dashboard, pairing, support)
              ├──►  Hosted backend  ◄───┤
 Windows app ─┘   (Postgres + Auth +    └─ Admin (support replies)
                   Realtime, row-level
                   security per user)
```

- **Client store:** `shared_preferences` plus Windows app-data storage for temporary local state.
- **Transport boundary:** `SyncConnection` is the seam for the direct encrypted phone channel.
- **Realtime:** the apps subscribe to inserts and updates on `notifications`, `clipboard_items` and `devices`, filtered by `user_id`.
- **Server-side rules (already enforced, do not re-implement):**
  - Device limit: Free = 2, Pro = 4. Inserting into `devices` fails with *"Your plan allows N devices…"*.
  - Clipboard is Pro-only. Inserting into `clipboard_items` fails with *"Clipboard sync requires PixelBridge Pro"*.
  - Clipboard max 64 KB.
  - Pairing codes are 6 digits, single-use and expire after 5 minutes.
  - Pro = 14-day trial from signup, or lifetime flag (owner account).

### Data the apps use

| Table / function | Used for | Key columns |
|---|---|---|
| `devices` | each phone/PC on the account | `name, model, platform ('android'/'windows'), battery_level, is_charging, is_online, last_seen_at` |
| `notifications` | phone → PC | `device_id, app_name, title, body, posted_at, is_read` |
| `clipboard_items` | both ways | `device_id, content, source_label` |
| `battery_snapshots` | battery history | `device_id, level, is_charging` |
| `profiles` | plan, referral code | `display_name, trial_ends_at, lifetime_pro, referral_code` |
| `support_tickets` + `ticket_messages` | support | `subject, status` / `body, from_staff` |
| `create_pairing_code()` | PC shows code | returns `{code, expires_at}` |
| `claim_pairing_code(_code, _device_id)` | phone confirms code | raises on invalid/expired |

---

## 3. Source layout

```text
mobile/                       Flutter Android app
    lib/core/api.dart         backend client (auth, data, realtime)
    lib/core/models.dart      DTOs + plan rules
    lib/screens/              login, home (devices/plan tabs), support
    lib/services/             battery monitor, native bridge, Play billing (disabled)
    android_overrides/        AndroidManifest.xml + Kotlin (notification listener, clipboard)
    test/models_test.dart
desktop/                      Flutter Windows app (fluent_ui)
    lib/core/                 same api.dart / models.dart
    lib/screens/shell.dart    dashboard, notifications, pairing QR, plan, referrals, support
    lib/services/windows_clipboard.dart
    test/models_test.dart
```

`lib/core/api.dart` and `lib/core/models.dart` are **identical in both apps**. Moving them into a shared Dart package (`packages/pixelbridge_core`) is recommended (see §6).

---

## 4. Setup

### Prerequisites
- Flutter stable 3.24+ (Dart 3.4+)
- **Android:** Android Studio, SDK 35, a physical Android 15 device (Pixel preferred). The emulator can't test notification access well.
- **Windows:** Windows 11, Visual Studio 2022 with "Desktop development with C++".
- A test account: create one on the website, confirm the email, then sign in.

### Android
```bash
cd mobile
flutter create . --platforms=android --org app.pixelbridge --project-name pixelbridge_mobile
cp android_overrides/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
mkdir -p android/app/src/main/kotlin/app/pixelbridge/mobile
cp android_overrides/kotlin/app/pixelbridge/mobile/*.kt android/app/src/main/kotlin/app/pixelbridge/mobile/
# delete the MainActivity.kt that flutter create generated if it is in a different package folder
flutter pub get
flutter test
flutter run
```
- Set `minSdk 26`, `targetSdk 35`, `compileSdk 35` in `android/app/build.gradle`.
- `mobile_scanner` needs camera permission (already in the manifest).

### Windows
```bash
cd desktop
flutter create . --platforms=windows --project-name pixelbridge_desktop
flutter pub get
flutter test
flutter run -d windows
```
- Store packaging: `dart run msix:create` (config is in `pubspec.yaml`). Replace `identity_name` and `publisher` with the values from Partner Center.

### Configuration (`--dart-define`)
| Name | Default | When to change |
|---|---|---|
| `BACKEND_URL` | hosted backend | never, unless told |
| `BACKEND_KEY` | public key | never, unless told |
| `WEBSITE_URL` | preview URL | **set to the published domain before release** (used for referral links, email confirmation, pricing link) |

---

## 5. Known gaps (must read)

The code has **never been compiled**. Expect compile errors and API drift in the packages. Items marked **P0** block a usable Phase 1.

| # | Area | Gap | Priority |
|---|---|---|---|
| 1 | Build | Never built. Fix compile errors, pin package versions, and update deprecated APIs (`fluent_ui`, `mobile_scanner` 5→6, `supabase_flutter`). | P0 |
| 2 | Android notifications | `PixelNotificationListener` only forwards while the Flutter UI is alive (the EventChannel sink is null otherwise). **Needs a foreground service + background Flutter engine, or a native Kotlin upload path**, so notifications sync with the app closed. | P0 |
| 3 | Android battery | Reports only while the app is open (5-minute timer + state changes). Move to the same foreground service or WorkManager (15-minute minimum). | P0 |
| 4 | Android clipboard | Android 10+ blocks background clipboard reads. Phone→PC is **manual** ("Send clipboard to PC" button). PC→phone writes work only while the app is in the foreground. Consider a share-sheet target and a quick-settings tile. | P1 |
| 5 | Sign-up message | `register()` raises the "check your email" notice as an `ApiException`, so it shows in red as an error. Show it as an info state instead. | P1 |
| 6 | Google sign-in | The website offers Google sign-in, the apps do not. Add it via `signInWithOAuth` + deep link, or leave email-only for v1 (decide with owner). | P2 |
| 7 | Pairing QR | The QR holds `pixelbridge://pair?code=XXXXXX`. Phone scan parses `code`. The deep link from the camera app is declared in the manifest but not handled in Dart (`app_links`). | P1 |
| 8 | Windows background | No system tray, no start-with-Windows, and closing the window stops sync. Add `tray_manager` / `window_manager` and a launch-at-login option. | P0 |
| 9 | Windows clipboard | 1-second polling of `Clipboard.getData`. Fine for v1. A native `AddClipboardFormatListener` is better. Loop protection exists (`_last`). | P2 |
| 10 | Online status | `is_online` is set on connect and cleared on clean stop only. A crash or kill leaves it "online". Add a heartbeat (update `last_seen_at` every 60 s), and the UI should treat >3 min as offline. | P1 |
| 11 | Store billing | `play_billing.dart` exists but `api.post()` throws "not available yet". Microsoft Store billing is not implemented. **Pricing is not decided yet — leave purchases hidden for v1.** | Out of scope |
| 12 | Push when closed | No FCM. Not needed if gap #2 is solved with a foreground service. | P2 |
| 13 | Notification filtering | No per-app allow/deny list and no de-duplication of updated notifications (same key posted again). Add a settings screen and key-based de-dupe. | P1 |
| 14 | Sign-out | Sign-out does not remove the device. That's intended, but there is no "remove this device" button in the apps (the website has one). | P2 |
| 15 | Tests | Only model and plan-rule unit tests. Add widget tests for login/pairing and an integration test against a test account. | P1 |
| 16 | Branding | Default Flutter icons, no splash screen. The theme seed colour is teal `#0F9D8A`, to match the website's graphite + teal look. | P1 |

---

## 6. Recommended work order

1. Get both apps compiling and signing in (gap 1, 5).
2. Pairing end-to-end (gap 7) → acceptance tests A1–A6.
3. Android foreground service for notifications + battery (gaps 2, 3) → B, D tests.
4. Windows tray / background (gap 8) → C tests.
5. Clipboard (gap 4) → E tests.
6. Heartbeat / online status (gap 10), notification filtering (gap 13).
7. Optional: extract `pixelbridge_core` shared package, branding (gap 16), tests (gap 15).

---

## 7. Acceptance tests

Run on a **real Pixel (Android 15)** and a **Windows 11 PC**, both signed in to the same test account. "Website" means the dashboard at the preview or published URL. Unless stated, the account is on a Pro trial.

### A. Sign-in and pairing
| ID | Steps | Expected |
|---|---|---|
| A1 | Sign up in the phone app with a new email | Shows "check your email" as info (not an error). After confirming, sign-in works. |
| A2 | Sign in on the PC app with the same account | Dashboard shows the user's name and "Pro" (trial). |
| A3 | PC: Pair a phone → Show code | QR code and 6-digit code appear, with "Expires in 5 minutes". |
| A4 | Phone: Scan QR **or** Enter code | "Paired with your PC". Both devices are listed in both apps **and** on the website within 5 s. |
| A5 | Enter the same code again | Error: "Pairing code is invalid or expired". |
| A6 | Wait 5 min 10 s, then enter a fresh but expired code | Same error. |
| A7 | Sign out and in again on the phone | Reuses the same device entry. No duplicate device on the website. |

### B. Notifications
| ID | Steps | Expected |
|---|---|---|
| B1 | First launch on the phone | Banner asks for notification access, and "Allow" opens the system settings. |
| B2 | Send a WhatsApp/SMS to the phone, app in foreground | Windows toast "<App>: <title>" within 3 s, and it appears in the PC list and on the website. |
| B3 | Same, with the phone app **swiped away / screen off for 10 min** | Still arrives within 10 s (needs gap 2 fixed). |
| B4 | Click a notification on the PC | Marked read. The unread count drops on the PC and the website. |
| B5 | Ongoing/system notifications (music, charging) | Not forwarded. |

### C. Windows app lifecycle
| ID | Steps | Expected |
|---|---|---|
| C1 | Close the PC window | App stays in the system tray and keeps receiving (needs gap 8). |
| C2 | Reboot the PC with launch-at-login on | App starts minimised and is signed in. |
| C3 | Kill the PC app | Within 3 min the website shows the PC as offline (needs gap 10). |

### D. Battery
| ID | Steps | Expected |
|---|---|---|
| D1 | Plug in / unplug the phone | PC and website show the new % and "Charging"/"On battery" within 10 s. |
| D2 | Leave the phone idle for 30 min, app in background | Battery updated at least every 15 min (needs gap 3). |

### E. Clipboard
| ID | Steps | Expected |
|---|---|---|
| E1 | Copy text on the PC | Appears on the website clipboard page and in the phone's clipboard within 3 s (phone app in foreground). |
| E2 | Copy on the phone → tap "Send clipboard to PC" | PC clipboard updated. Ctrl+V pastes it. |
| E3 | Send text larger than 64 KB | Clear error. Nothing sent. |
| E4 | Copy the same text twice on the PC | Sent once (no echo loop between devices). |
| E5 | Account on the **Free** plan (trial ended) | Clipboard send shows "Clipboard sync is a Pro feature", and the PC auto-sync turns itself off. |

### F. Plan limits
| ID | Steps | Expected |
|---|---|---|
| F1 | Free account with 2 devices, add a 3rd | Error "Your plan allows 2 devices…". |
| F2 | Pro account (trial or lifetime) | Up to 4 devices allowed, and the 5th is refused. |
| F3 | Owner account ssoomar@mnsdynamics.com | Shows "Pro (lifetime)", no expiry. |

### G. Support and referrals
| ID | Steps | Expected |
|---|---|---|
| G1 | Phone: Support → new request | Appears on the website support page. |
| G2 | Admin replies on the website | Reply shows in the app as "PixelBridge Support", and the status reads "Waiting on you". |
| G3 | PC: Refer friends | Shows the code and share link. Signing up through the link adds +1 "signed up". |

### H. Security
| ID | Steps | Expected |
|---|---|---|
| H1 | Sign in as user B | Sees none of user A's devices, notifications, clipboard or tickets. |
| H2 | Grep the release build for secrets | Only the public backend key is present. No other keys. |

**Definition of done for Phase 1:** all of A, B, D, E, F, G and H pass, plus C1–C2. Failures in rows marked "needs gap N" are acceptable only if gap N is logged as deferred and agreed with the owner.

---

## 8. Release checklist
- [ ] `WEBSITE_URL` set to the published domain
- [ ] App icons, name "PixelBridge", splash screen
- [ ] Android: signed release AAB, Play Console listing, a **notification listener permission declaration** with a privacy policy URL (Play reviews this permission strictly), and the data-safety form
- [ ] Windows: MSIX signed with the Partner Center identity, store listing
- [ ] Privacy policy page on the website (to be written — not yet built)
- [ ] Store purchases stay hidden until pricing is finalised

## 9. Contacts and access the developer needs
- Test account(s) on the website (owner creates them)
- Google Play Console and Microsoft Partner Center access (owner)
- Questions about backend data or rules → ask the owner, who relays to the web build
