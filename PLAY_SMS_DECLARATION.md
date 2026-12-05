# PixelBridge SMS permission declaration

## Core functionality

PixelBridge is a connected-device companion that lets a user send and receive
the SMS conversations from their Android phone on their paired Windows PC while
the user is working or studying. Messages are transferred over the user’s
direct encrypted phone-to-PC connection.

## Permissions requested

- `READ_SMS`: read the user’s SMS conversation list and message content so it
  can be rendered on the paired Windows PC.
- `RECEIVE_SMS`: receive new SMS events for synchronization.
- `SEND_SMS`: send a message initiated by the user on the paired Windows PC
  through the phone’s cellular service.
- `WRITE_SMS`: persist user-initiated outgoing messages in the phone’s SMS
  provider so the phone’s messaging history remains consistent.

## Data handling

- Access is initiated by an explicit user pairing and permission grant.
- Message content is sent only across the authenticated local phone-to-PC
  connection.
- PixelBridge does not upload SMS content to a cloud database, advertising SDK,
  analytics service, or third party.
- Windows stores synchronized content locally so the user can continue a
  conversation while working at the PC.
- Unpairing or revoking SMS permissions stops synchronization.

## Review notes

The release must be submitted through Google Play’s SMS/Call Log Permissions
Declaration Form under the connected-device companion or cross-device
synchronization use case. Approval is required before publishing this SMS
enabled build. The app should not claim full SMS history on builds that do not
include approved SMS access.
