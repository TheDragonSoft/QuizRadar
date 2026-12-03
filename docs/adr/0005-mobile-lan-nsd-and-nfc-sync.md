# ADR-0005: Mobile Ephemeral LAN HTTPS Hosting, Zero-Secret NSD Discovery, and NFC HCE Tap-to-Sync

- **Status:** Accepted
- **Date:** 2026-12-03

## Context

Static `quizradar://pair` QR codes hit the ISO/IEC 18004 capacity ceiling (~2.9 KB) once a student's schedule includes multiple courses, assessments, and study topics. Campus Wi-Fi networks also frequently enable AP client isolation, blocking phone-to-phone LAN IPs even when both devices are on the same SSID, while Desktop↔Android Wi-Fi sync ([ADR-0002](./0002-ephemeral-lan-https-pairing.md)) previously only hosted from Desktop and required scanning a QR code with no local peer discovery.

## Decision

1. **Shared Ephemeral Pinned-TLS LAN HTTPS Server & PIN Client (`core/src/sync/lan_server.rs`):** Move the on-demand TLS pairing server into pure Rust `core/` (gated behind Cargo feature `lan-server`, enabled by default and excluded from `--no-default-features` perf builds) so both Desktop and Android host identical ephemeral HTTPS sessions, and add a PIN-authenticated pinned-TLS client (`Bearer pin:<6-digit-pin>`) alongside the 256-bit QR token (`Bearer <token>`). Both Desktop and Android can either host or connect.
2. **Zero-Secret Ephemeral mDNS/NSD Auto-Discovery (`_quizradar._tcp`):** While a device is actively hosting Wi-Fi sync, Android `NsdManager` may register `_quizradar._tcp` advertising ONLY non-secret public metadata (`v=1`, `fp=<32-byte-SHA-256-cert-fingerprint>`, `name=<device-label>`). Bearer tokens and PINs are **never** broadcast via mDNS/TXT records; connecting peers must enter the host's 6-digit PIN (strict 5-attempt lockout on the server) or scan the QR containing the 256-bit token.
3. **Direct Chunked NFC Tap-to-Sync (Android HCE + Reader Mode):** Android may host an ISO 7816-4 `HostApduService` (`QuizRadarHceService`, AID `F05155495A524144415201`, `android:requireDeviceUnlock="true"`) and enable foreground `NfcAdapter.enableReaderMode` strictly while the Local Sync hub is actively open in NFC mode, streaming raw-DEFLATE compressed `BackupPayload` chunks with CRC-32 verification and zero Play Services dependencies. Both NFC hardware features declare `android:required="false"`.
4. **Incoming Quick Share JSON Sync File:** Extend the existing `ACTION_SEND` ingest filter to accept `application/json` streams and merge them additively via `mergeBackupPayload` (never destructive backup replacement).

## Scope & Guardrails

- Exchanges **data-only** `BackupPayload` JSON exclusively (zero OAuth tokens, refresh tokens, or API keys).
- All LAN sessions remain strictly ephemeral: auto-close after **1 bidirectional sync**, **5 failed PIN attempts**, **16 total rejected attempts**, or **5 minutes**, or immediately on sheet dismissal.
- Keeps `android:usesCleartextTraffic="false"`, `android:allowBackup="false"`, and zero `FOREGROUND_SERVICE` declarations intact.
- HCE returns `69 85` (not ready) whenever no active Local Sync hosting session is open.

## Consequences

- Phone ↔ Phone and Phone ↔ Desktop sync work without cloud relays or QR size limits across Wi-Fi/hotspot (with NSD auto-discovery + PIN or QR) and completely offline (via NFC HCE tap-to-sync or Quick Share `.json` files).
- Shared Rust `lan_server` logic enforces identical SSRF, TLS pinning, constant-time auth, and lockout guarantees across Desktop and Android.
