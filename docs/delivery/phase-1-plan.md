# Phase 1 delivery plan

## Release objective

Ship a testable Android-to-Windows product with one account, dependable device
pairing, notification delivery, clipboard transfer, battery status, and device
presence. Billing UI remains hidden until store verification is implemented.

## Milestone 0: reproducible baseline

- Commit generated Android and Windows runner projects.
- Pin Flutter and Dart versions and commit `pubspec.lock` files.
- Make analysis, unit tests, Android debug build, and Windows debug build pass.
- Add CI for analysis and tests; add platform builds on compatible runners.
- Replace preview URLs at build time and define development/staging/production
  environments.

## Milestone 1: identity and pairing

- Correct email-confirmation UX and session recovery.
- Add OAuth/deep-link handling only after redirect URLs are defined per environment.
- Make device registration idempotent per account and installation.
- Validate QR and manual pairing, expiry, replay protection, throttling, and removal.
- Add integration tests covering separate users and separate devices.

## Milestone 2: dependable synchronization

- Implement the Android native/background notification upload path.
- Add notification filtering, stable-key de-duplication, retry, and an offline queue.
- Run battery reporting from lifecycle-safe native work.
- Add Windows tray behavior, launch at login, heartbeat, reconnect, and toast actions.
- Add explicit delivery states and user-visible recovery for failed sync.

## Milestone 3: clipboard and privacy

- Preserve manual phone-to-PC clipboard transfer where Android restricts background
  reads; add a share target and optional quick-settings tile.
- Enforce the 64 KB limit on both client and server.
- Prevent echo loops and store only the minimum clipboard history required.
- Add clipboard controls, clear-history behavior, retention, and sensitive-data
  warnings.

## Milestone 4: store-ready commercial shell

- Add branding, accessibility, onboarding, permission education, and diagnostics.
- Add Firebase Crashlytics and opt-in product telemetry.
- Produce signed Android App Bundle and signed Windows MSIX test artifacts.
- Complete privacy, data-safety, notification-listener, and store declarations.
- Keep purchases disabled until server-side Play and Microsoft receipt verification,
  entitlement reconciliation, refunds, cancellation, and webhook replay handling
  pass automated tests.

## Later commercial milestones

- File transfer and photo browsing with resumable encrypted transfers.
- Contacts and call notifications.
- AI search with explicit indexing consent, deletion, tenant isolation, and cost
  controls.
- Enterprise SSO, policy, audit, fleet administration, and integrations.

