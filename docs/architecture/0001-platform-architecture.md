# ADR 0001: Phase 1 platform architecture

- Status: Accepted
- Date: 2026-10-28
- Decision owner: Shams Soomar

## Context

PixelBridge connects Android phones to Windows 11 PCs. Sensitive content must be
mirrored without placing that content in a hosted database.

PixelBridge still needs native Android background execution, dependable push and
diagnostics, trusted billing and entitlement enforcement, and a path to enterprise
identity, AI search, and integrations.

## Decision

The product will use:

- Flutter for the shared product UI and application logic in the Android and
  Windows clients.
- Native Kotlin for Android notification access, foreground/background work,
  battery events, clipboard integration, deep links, and device-specific behavior.
- The Android phone as the source of truth for messages, contacts, photos, music,
  files, notifications, calls, and clipboard content.
- An encrypted direct device transport with a local Windows cache.
- Google or Microsoft identity only for account identity and licensing, not content.
- Firebase Cloud Messaging for push delivery and Firebase Crashlytics for Android
  crash diagnostics.
- Trusted server-side functions for billing verification, entitlement changes,
  pairing, administrative actions, and other operations that must not trust a
  public client.
- Azure services only where they add a clear product capability: enterprise
  identity, AI/search, observability, and future enterprise integrations. Azure is
  not on the critical path for the first store release.

No Supabase or Lovable credentials are embedded in either app. Store credentials,
signing keys, and identity-provider secrets must never be embedded in either app.

## Client boundaries

```text
Android (Flutter + Kotlin) ---- encrypted device transport ---- Windows (Flutter + Win32)
       │                                                        │
       └── optional identity/license/relay service, no content ──┘
```

The transport must use authenticated device keys, explicit user consent per
feature, replay protection, and encrypted payloads. Cloud relay, if enabled,
must forward ciphertext and retain no message or media content.

## Release gates

The architecture is not production-ready until all of the following have evidence:

1. Version-controlled transport protocol and device-key rotation design.
2. Automated tests proving an unpaired device cannot access or mutate content.
3. Single-use, expiring, rate-limited pairing codes validated by the transport.
4. Server-verified Play Store and Microsoft Store purchases and webhook replay
   protection before paid purchases are enabled.
5. Android background notification and battery delivery on a physical Pixel device.
6. Windows tray, launch-at-login, heartbeat, reconnect, and signed MSIX behavior.
7. Privacy policy, retention/deletion behavior, data-safety declarations, telemetry
   consent, and secrets scanning.
8. Reproducible signed builds from a pinned Flutter toolchain and locked packages.

## Consequences

- The current v2 source remains useful and can reach testers sooner.
- No hosted content database is required.
- Azure work is additive and capability-driven, not a pre-release rewrite.
- Direct database access demands rigorous RLS and RPC testing.
- Flutter alone is insufficient for the required Android and Windows lifecycle
  behavior; native platform code is a first-class part of the product.

