//! Ephemeral, on-demand LAN HTTPS pairing server & pinned-TLS client
//! ([ADR-0002](../../../docs/adr/0002-ephemeral-lan-https-pairing.md),
//! [ADR-0005](../../../docs/adr/0005-mobile-lan-nsd-and-nfc-sync.md)).
//!
//! Security & privacy invariants:
//! - Never runs at startup or as a background daemon — only started when the
//!   student explicitly opens Wi-Fi Sync on Desktop or Android.
//! - Generates a fresh per-session self-signed X.509 certificate (SAN = local
//!   LAN IPv4) and pins its 32-byte SHA-256 fingerprint.
//! - Authenticates `POST /pair` in constant time with either a single-use
//!   256-bit random bearer token (`Bearer <token>`) or a 6-digit one-time PIN
//!   (`Bearer pin:<6digits>`), locking out immediately after 5 invalid PIN
//!   attempts or 16 total rejected attempts.
//! - Exchanges **data-only `BackupPayload` JSON** (structurally token-free):
//!   merges the peer's payload locally and returns the newly merged payload in
//!   one round-trip.
//! - Auto-closes immediately after 1 completed bidirectional sync, lockout,
//!   timeout (5 minutes), or `stop()`.

use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use chrono::{Local, Utc};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, SignatureScheme};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::{oneshot, Mutex};
use tokio_rustls::{TlsAcceptor, TlsConnector};

use crate::store::backup::{BackupPayload, MergeReport, REFUSE_TRUNCATE_BYTES};
use crate::store::Store;
use crate::sync::pair::{build_lan_pair_uri, is_allowed_lan_ipv4, parse_lan_pair_uri};
use crate::sync::qr::{encode_qr_matrix, QrMatrix};

/// Maximum lifetime of an ephemeral LAN pairing session (5 minutes).
pub const LAN_PAIR_SESSION_TTL: Duration = Duration::from_secs(300);

const MAX_HTTP_HEADER_BYTES: usize = 16 * 1024;
const MAX_REJECTED_ATTEMPTS: usize = 16;
const MAX_PIN_FAILURES: usize = 5;
const CLIENT_CONNECT_TIMEOUT: Duration = Duration::from_secs(8);
const CLIENT_IO_TIMEOUT: Duration = Duration::from_secs(25);

static FALLBACK_LAN_RT: OnceLock<Result<tokio::runtime::Handle, String>> = OnceLock::new();

fn resolve_lan_tokio_handle() -> Result<tokio::runtime::Handle, String> {
    if let Ok(handle) = tokio::runtime::Handle::try_current() {
        return Ok(handle);
    }
    let res = FALLBACK_LAN_RT.get_or_init(|| {
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| format!("Failed to initialize LAN runtime: {e}"))?;
        let handle = rt.handle().clone();
        std::thread::Builder::new()
            .name("quizradar-lan-rt".to_string())
            .spawn(move || {
                rt.block_on(std::future::pending::<()>());
            })
            .map_err(|e| format!("Failed to spawn LAN runtime thread: {e}"))?;
        Ok(handle)
    });
    res.clone()
}

/// Session metadata returned to the host UI so it can render the QR code,
/// 6-digit PIN, and countdown timer.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanPairSessionInfo {
    pub uri: String,
    pub host: String,
    pub port: u16,
    pub fingerprint_b64url: String,
    pub pin: String,
    pub expires_at_iso: String,
    pub ttl_seconds: u64,
    pub qr: QrMatrix,
}

/// Response body returned over TLS from `POST /pair` to the connecting peer.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LanPairExchangeResponse {
    pub payload: BackupPayload,
    pub merge_report: MergeReport,
}

/// Lifecycle events emitted to the host shell.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum LanPairEvent {
    Completed {
        #[serde(rename = "mergeReport")]
        merge_report: MergeReport,
    },
    Expired {
        reason: String,
    },
}

struct ActiveLanSession {
    cancel_tx: Option<oneshot::Sender<()>>,
}

impl Drop for ActiveLanSession {
    fn drop(&mut self) {
        if let Some(tx) = self.cancel_tx.take() {
            let _ = tx.send(());
        }
    }
}

/// Holds at most one active ephemeral LAN pairing session.
#[derive(Clone, Default)]
pub struct LanPairManager {
    active: Arc<Mutex<Option<ActiveLanSession>>>,
}

impl LanPairManager {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Stops any currently active pairing session immediately.
    pub async fn stop(&self) {
        let mut guard = self.active.lock().await;
        if let Some(mut session) = guard.take() {
            if let Some(tx) = session.cancel_tx.take() {
                let _ = tx.send(());
            }
        }
    }

    /// Starts an ephemeral LAN HTTPS session using `"quizradar-desktop"` as the
    /// response `client_device_id` and auto-detecting the host's private IPv4.
    pub async fn start<F>(&self, store: Store, on_event: F) -> Result<LanPairSessionInfo, String>
    where
        F: Fn(LanPairEvent) + Send + Sync + 'static,
    {
        self.start_with_device(store, "quizradar-desktop".to_string(), on_event)
            .await
    }

    /// Starts an ephemeral LAN HTTPS session on the auto-detected private IPv4
    /// with the caller's device identifier.
    pub async fn start_with_device<F>(
        &self,
        store: Store,
        source_device: String,
        on_event: F,
    ) -> Result<LanPairSessionInfo, String>
    where
        F: Fn(LanPairEvent) + Send + Sync + 'static,
    {
        let host = detect_lan_ipv4().ok_or_else(|| {
            "Could not detect a private Wi-Fi/LAN IPv4 address. Connect both devices to the same Wi-Fi network or mobile hotspot, or use NFC / Sync Link instead.".to_string()
        })?;
        self.start_for_host_with_device(store, host, LAN_PAIR_SESSION_TTL, source_device, on_event)
            .await
    }

    /// Starts a session advertising `host` using `"quizradar-desktop"` (test/Desktop compat).
    pub async fn start_for_host<F>(
        &self,
        store: Store,
        host: Ipv4Addr,
        ttl: Duration,
        on_event: F,
    ) -> Result<LanPairSessionInfo, String>
    where
        F: Fn(LanPairEvent) + Send + Sync + 'static,
    {
        self.start_for_host_with_device(store, host, ttl, "quizradar-desktop".to_string(), on_event)
            .await
    }

    /// Starts a session advertising `host` with a custom `source_device` label.
    pub async fn start_for_host_with_device<F>(
        &self,
        store: Store,
        host: Ipv4Addr,
        ttl: Duration,
        source_device: String,
        on_event: F,
    ) -> Result<LanPairSessionInfo, String>
    where
        F: Fn(LanPairEvent) + Send + Sync + 'static,
    {
        if !is_allowed_lan_ipv4(host) {
            return Err(format!(
                "Refusing to start LAN pairing on non-private address {host}."
            ));
        }

        // Stop any prior session cleanly before opening a new one.
        self.stop().await;

        let token = generate_session_token()?;
        let pin = generate_pairing_pin()?;
        let (cert_der, key_der, fingerprint) = generate_ephemeral_cert(host)?;
        let fingerprint_b64url = URL_SAFE_NO_PAD.encode(fingerprint);
        let tls_config = build_tls_server_config(cert_der, key_der)?;
        let acceptor = TlsAcceptor::from(Arc::new(tls_config));
        let rt_handle = resolve_lan_tokio_handle()?;

        let bind_ip = if host.is_loopback() {
            IpAddr::V4(Ipv4Addr::LOCALHOST)
        } else {
            IpAddr::V4(Ipv4Addr::UNSPECIFIED)
        };
        let (bind_tx, bind_rx) = oneshot::channel::<Result<(TcpListener, u16), String>>();
        rt_handle.spawn(async move {
            let res = TcpListener::bind(SocketAddr::new(bind_ip, 0))
                .await
                .map_err(|e| format!("Failed to bind ephemeral LAN pairing socket: {e}"))
                .and_then(|listener| {
                    let port = listener
                        .local_addr()
                        .map_err(|e| format!("Failed to inspect ephemeral pairing port: {e}"))?
                        .port();
                    Ok((listener, port))
                });
            let _ = bind_tx.send(res);
        });
        let (listener, port) = bind_rx
            .await
            .map_err(|_| "LAN pairing bind task terminated unexpectedly.".to_string())??;

        let uri = build_lan_pair_uri(host, port, &token, &fingerprint)?;
        let qr = encode_qr_matrix(&uri)?;
        let expires_at = Utc::now()
            + chrono::Duration::from_std(ttl).unwrap_or_else(|_| chrono::Duration::seconds(300));

        let (cancel_tx, cancel_rx) = oneshot::channel::<()>();
        {
            let mut guard = self.active.lock().await;
            *guard = Some(ActiveLanSession {
                cancel_tx: Some(cancel_tx),
            });
        }

        let active_ref = Arc::clone(&self.active);
        let on_event = Arc::new(on_event);
        let loop_pin = pin.clone();
        rt_handle.spawn(async move {
            run_pairing_loop(
                listener,
                acceptor,
                store,
                token,
                loop_pin,
                source_device,
                ttl,
                cancel_rx,
                on_event,
            )
            .await;
            let mut guard = active_ref.lock().await;
            *guard = None;
        });

        Ok(LanPairSessionInfo {
            uri,
            host: host.to_string(),
            port,
            fingerprint_b64url,
            pin,
            expires_at_iso: expires_at.to_rfc3339(),
            ttl_seconds: ttl.as_secs(),
            qr,
        })
    }
}

/// Queries the OS routing table via an unbound UDP socket connect (sends zero packets)
/// to find the primary private IPv4 address on the active LAN/Wi-Fi interface.
#[must_use]
pub fn detect_lan_ipv4() -> Option<Ipv4Addr> {
    for probe in [
        "192.0.2.1:80",
        "10.255.255.1:80",
        "172.16.0.1:80",
        "192.168.0.1:80",
    ] {
        if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
            if sock.connect(probe).is_ok() {
                if let Ok(SocketAddr::V4(addr)) = sock.local_addr() {
                    let ip = *addr.ip();
                    if ip.is_private() || ip.is_link_local() {
                        return Some(ip);
                    }
                }
            }
        }
    }
    None
}

/// Connects to an active ephemeral LAN HTTPS peer using a scanned or pasted
/// `quizradar://lan?...` URI, performs certificate fingerprint pinning and a
/// bidirectional payload exchange, and returns the peer's payload and merge report.
pub async fn exchange_with_lan_uri(
    uri: &str,
    local_payload: &BackupPayload,
) -> Result<LanPairExchangeResponse, String> {
    let parsed = parse_lan_pair_uri(uri)?;
    exchange_with_lan_peer(
        &parsed.host,
        parsed.port,
        &parsed.token,
        &parsed.fingerprint_b64url,
        local_payload,
    )
    .await
}

/// Connects to an active ephemeral LAN HTTPS peer using explicit host, port,
/// auth secret (either raw `<token>` or `"pin:<6digits>"`), and expected 32-byte
/// Base64URL SHA-256 certificate fingerprint.
pub async fn exchange_with_lan_peer(
    host: &str,
    port: u16,
    auth_secret: &str,
    fingerprint_b64url: &str,
    local_payload: &BackupPayload,
) -> Result<LanPairExchangeResponse, String> {
    let ip: Ipv4Addr = host
        .trim()
        .parse()
        .map_err(|_| "LAN peer host must be a valid IPv4 address.".to_string())?;
    if !is_allowed_lan_ipv4(ip) {
        return Err(format!(
            "Refusing LAN pairing to non-local address {ip} (only private Wi-Fi/hotspot IPv4 addresses are allowed)."
        ));
    }
    if port < 1024 {
        return Err(format!("Invalid ephemeral pairing port {port}."));
    }
    let trimmed_secret = auth_secret.trim();
    if trimmed_secret.is_empty() {
        return Err("Missing pairing token or PIN.".to_string());
    }

    let fp_bytes = URL_SAFE_NO_PAD
        .decode(fingerprint_b64url.trim().as_bytes())
        .map_err(|_| "Invalid peer certificate fingerprint encoding.".to_string())?;
    if fp_bytes.len() != 32 {
        return Err("Peer TLS certificate fingerprint must be 32 bytes.".to_string());
    }
    let mut expected_fp = [0u8; 32];
    expected_fp.copy_from_slice(&fp_bytes);

    let body = serde_json::to_vec(local_payload)
        .map_err(|e| format!("Failed to serialize local sync payload: {e}"))?;
    if body.len() > REFUSE_TRUNCATE_BYTES {
        return Err("Local sync payload exceeds 32 MB limit.".to_string());
    }

    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let cfg = ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|e| format!("Failed to configure TLS client: {e}"))?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedSha256Verifier { expected_fp }))
        .with_no_client_auth();
    let connector = TlsConnector::from(Arc::new(cfg));

    let addr = SocketAddr::new(IpAddr::V4(ip), port);
    let tcp = tokio::time::timeout(CLIENT_CONNECT_TIMEOUT, tokio::net::TcpStream::connect(addr))
        .await
        .map_err(|_| {
            format!(
                "Could not reach peer on local Wi-Fi ({ip}:{port}). Campus Wi-Fi may block device-to-device traffic — try a mobile hotspot, NFC, or Share Sync File instead."
            )
        })?
        .map_err(|e| {
            format!(
                "Could not connect to peer at {ip}:{port} ({e}). Make sure Wi-Fi Sync is active on the other device."
            )
        })?;

    let server_name = ServerName::IpAddress(IpAddr::V4(ip).into());
    let mut tls = tokio::time::timeout(CLIENT_CONNECT_TIMEOUT, connector.connect(server_name, tcp))
        .await
        .map_err(|_| "TLS handshake with peer timed out.".to_string())?
        .map_err(|e| {
            format!(
                "Peer TLS certificate verification failed ({e}). Ensure the QR code / NSD entry matches the active session."
            )
        })?;

    let req = format!(
        "POST /pair HTTP/1.1\r\nHost: {ip}:{port}\r\nAuthorization: Bearer {trimmed_secret}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    tokio::time::timeout(CLIENT_IO_TIMEOUT, async {
        tls.write_all(req.as_bytes())
            .await
            .map_err(|e| format!("Failed sending sync request: {e}"))?;
        tls.write_all(&body)
            .await
            .map_err(|e| format!("Failed sending sync payload: {e}"))?;
        tls.flush()
            .await
            .map_err(|e| format!("Failed flushing TLS stream: {e}"))?;

        let mut raw = Vec::new();
        let max_response = MAX_HTTP_HEADER_BYTES + REFUSE_TRUNCATE_BYTES + 1024;
        let mut chunk = [0u8; 4096];
        loop {
            let n = tls
                .read(&mut chunk)
                .await
                .map_err(|e| format!("Failed reading peer sync response: {e}"))?;
            if n == 0 {
                break;
            }
            if raw.len().saturating_add(n) > max_response {
                return Err("Peer sync response exceeds 32 MB limit.".to_string());
            }
            raw.extend_from_slice(&chunk[..n]);
        }

        let header_end = find_header_end(&raw)
            .ok_or_else(|| "Malformed HTTP response from peer.".to_string())?;
        let header_str = std::str::from_utf8(&raw[..header_end])
            .map_err(|_| "Invalid UTF-8 headers from peer.".to_string())?;
        let status_line = header_str.lines().next().unwrap_or_default();
        let status_code = status_line
            .split_whitespace()
            .nth(1)
            .and_then(|s| s.parse::<u16>().ok())
            .unwrap_or(0);
        let resp_body = &raw[header_end + 4..];

        if status_code == 401 {
            return Err(
                "Wi-Fi sync token or PIN was rejected (or the session closed).".to_string(),
            );
        }
        if !(200..300).contains(&status_code) {
            let snippet = String::from_utf8_lossy(resp_body);
            let short: String = snippet.chars().take(160).collect();
            return Err(format!(
                "Peer rejected Wi-Fi sync (HTTP {status_code}): {short}"
            ));
        }

        serde_json::from_slice::<LanPairExchangeResponse>(resp_body)
            .map_err(|e| format!("Invalid sync response JSON from peer: {e}"))
    })
    .await
    .map_err(|_| "Wi-Fi sync exchange timed out waiting for peer response.".to_string())?
}

fn generate_session_token() -> Result<String, String> {
    let mut raw = [0u8; 32];
    getrandom::getrandom(&mut raw)
        .map_err(|e| format!("Failed to generate pairing session entropy: {e}"))?;
    Ok(URL_SAFE_NO_PAD.encode(raw))
}

fn generate_pairing_pin() -> Result<String, String> {
    const LIMIT: u32 = (u32::MAX / 1_000_000) * 1_000_000;
    loop {
        let mut raw = [0u8; 4];
        getrandom::getrandom(&mut raw)
            .map_err(|e| format!("Failed to generate pairing PIN entropy: {e}"))?;
        let val = u32::from_le_bytes(raw);
        if val < LIMIT {
            return Ok(format!("{:06}", val % 1_000_000));
        }
    }
}

fn generate_ephemeral_cert(
    host: Ipv4Addr,
) -> Result<(CertificateDer<'static>, PrivateKeyDer<'static>, [u8; 32]), String> {
    let mut params = rcgen::CertificateParams::new(Vec::<String>::new())
        .map_err(|e| format!("Failed to initialize ephemeral TLS params: {e}"))?;
    params.subject_alt_names = vec![rcgen::SanType::IpAddress(IpAddr::V4(host))];
    let key_pair = rcgen::KeyPair::generate()
        .map_err(|e| format!("Failed to generate ephemeral TLS keypair: {e}"))?;
    let cert = params
        .self_signed(&key_pair)
        .map_err(|e| format!("Failed to self-sign ephemeral TLS certificate: {e}"))?;
    let cert_der = cert.der().clone();
    let digest = Sha256::digest(cert_der.as_ref());
    let mut fp = [0u8; 32];
    fp.copy_from_slice(&digest);
    let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_pair.serialize_der()));
    Ok((cert_der, key_der, fp))
}

fn build_tls_server_config(
    cert_der: CertificateDer<'static>,
    key_der: PrivateKeyDer<'static>,
) -> Result<rustls::ServerConfig, String> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    rustls::ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .map_err(|e| format!("Failed to configure TLS protocol versions: {e}"))?
        .with_no_client_auth()
        .with_single_cert(vec![cert_der], key_der)
        .map_err(|e| format!("Failed to install ephemeral TLS certificate: {e}"))
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

#[derive(Debug)]
struct PinnedSha256Verifier {
    expected_fp: [u8; 32],
}

impl ServerCertVerifier for PinnedSha256Verifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        let actual = Sha256::digest(end_entity.as_ref());
        if constant_time_eq(actual.as_slice(), &self.expected_fp) {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(rustls::Error::General(
                "TLS certificate SHA-256 fingerprint mismatch".to_string(),
            ))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &rustls::crypto::ring::default_provider().signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        rustls::crypto::ring::default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

enum ConnectionOutcome {
    Synced(MergeReport),
    PinRejected,
    Rejected,
}

#[allow(clippy::too_many_arguments)]
async fn run_pairing_loop<F>(
    listener: TcpListener,
    acceptor: TlsAcceptor,
    store: Store,
    expected_token: String,
    expected_pin: String,
    source_device: String,
    ttl: Duration,
    mut cancel_rx: oneshot::Receiver<()>,
    on_event: Arc<F>,
) where
    F: Fn(LanPairEvent) + Send + Sync + 'static,
{
    let deadline = tokio::time::sleep(ttl);
    tokio::pin!(deadline);
    let mut rejected_attempts = 0usize;
    let mut pin_failures = 0usize;

    loop {
        tokio::select! {
            _ = &mut cancel_rx => {
                return;
            }
            _ = &mut deadline => {
                on_event(LanPairEvent::Expired {
                    reason: "Local Wi-Fi sync session timed out after 5 minutes.".to_string(),
                });
                return;
            }
            accepted = listener.accept() => {
                let Ok((tcp_stream, _peer_addr)) = accepted else {
                    continue;
                };
                let exchange_fut = tokio::time::timeout(
                    Duration::from_secs(25),
                    handle_tls_connection(
                        tcp_stream,
                        &acceptor,
                        &store,
                        &expected_token,
                        &expected_pin,
                        &source_device,
                    ),
                );
                let outcome = tokio::select! {
                    _ = &mut cancel_rx => {
                        return;
                    }
                    _ = &mut deadline => {
                        on_event(LanPairEvent::Expired {
                            reason: "Local Wi-Fi sync session timed out after 5 minutes.".to_string(),
                        });
                        return;
                    }
                    res = exchange_fut => res.unwrap_or(ConnectionOutcome::Rejected),
                };

                match outcome {
                    ConnectionOutcome::Synced(report) => {
                        on_event(LanPairEvent::Completed { merge_report: report });
                        return;
                    }
                    ConnectionOutcome::PinRejected => {
                        pin_failures += 1;
                        rejected_attempts += 1;
                        if pin_failures >= MAX_PIN_FAILURES {
                            on_event(LanPairEvent::Expired {
                                reason: "Local Wi-Fi sync closed after 5 invalid PIN attempts.".to_string(),
                            });
                            return;
                        }
                        if rejected_attempts >= MAX_REJECTED_ATTEMPTS {
                            on_event(LanPairEvent::Expired {
                                reason: "Local Wi-Fi sync closed after too many invalid attempts.".to_string(),
                            });
                            return;
                        }
                    }
                    ConnectionOutcome::Rejected => {
                        rejected_attempts += 1;
                        if rejected_attempts >= MAX_REJECTED_ATTEMPTS {
                            on_event(LanPairEvent::Expired {
                                reason: "Local Wi-Fi sync closed after too many invalid attempts.".to_string(),
                            });
                            return;
                        }
                    }
                }
            }
        }
    }
}

async fn handle_tls_connection(
    tcp_stream: tokio::net::TcpStream,
    acceptor: &TlsAcceptor,
    store: &Store,
    expected_token: &str,
    expected_pin: &str,
    source_device: &str,
) -> ConnectionOutcome {
    let Ok(mut stream) = acceptor.accept(tcp_stream).await else {
        return ConnectionOutcome::Rejected;
    };

    // 1. Read HTTP/1.1 request headers up to \r\n\r\n
    let mut buf = Vec::with_capacity(4096);
    let mut chunk = [0u8; 2048];
    let header_end = loop {
        if let Some(pos) = find_header_end(&buf) {
            break pos;
        }
        if buf.len() >= MAX_HTTP_HEADER_BYTES {
            let _ = write_http_response(
                &mut stream,
                "431 Request Header Fields Too Large",
                b"{\"error\":\"headers too large\"}",
            )
            .await;
            return ConnectionOutcome::Rejected;
        }
        let Ok(n) = stream.read(&mut chunk).await else {
            return ConnectionOutcome::Rejected;
        };
        if n == 0 {
            return ConnectionOutcome::Rejected;
        }
        buf.extend_from_slice(&chunk[..n]);
    };

    let Ok(header_text) = std::str::from_utf8(&buf[..header_end]) else {
        let _ = write_http_response(
            &mut stream,
            "400 Bad Request",
            b"{\"error\":\"invalid headers\"}",
        )
        .await;
        return ConnectionOutcome::Rejected;
    };

    let mut lines = header_text.split("\r\n");
    let request_line = lines.next().unwrap_or_default();
    let mut req_parts = request_line.split_whitespace();
    let method = req_parts.next().unwrap_or_default();
    let path = req_parts.next().unwrap_or_default();
    if method != "POST" || path != "/pair" {
        let _ =
            write_http_response(&mut stream, "404 Not Found", b"{\"error\":\"not found\"}").await;
        return ConnectionOutcome::Rejected;
    }

    let mut auth_header: Option<&str> = None;
    let mut content_length: Option<usize> = None;
    for line in lines {
        if let Some((name, value)) = line.split_once(':') {
            let name_lower = name.trim().to_ascii_lowercase();
            let val = value.trim();
            if name_lower == "authorization" {
                auth_header = Some(val);
            } else if name_lower == "content-length" {
                content_length = val.parse::<usize>().ok();
            }
        }
    }

    // 2. Verify single-use bearer token OR 6-digit PIN in constant time
    let presented = auth_header
        .and_then(|h| h.strip_prefix("Bearer "))
        .unwrap_or_default();
    let (auth_ok, is_pin_attempt) = if let Some(presented_pin) = presented.strip_prefix("pin:") {
        (
            constant_time_eq(presented_pin.as_bytes(), expected_pin.as_bytes()),
            true,
        )
    } else {
        (
            constant_time_eq(presented.as_bytes(), expected_token.as_bytes()),
            false,
        )
    };
    if !auth_ok {
        let _ = write_http_response(
            &mut stream,
            "401 Unauthorized",
            b"{\"error\":\"unauthorized\"}",
        )
        .await;
        return if is_pin_attempt {
            ConnectionOutcome::PinRejected
        } else {
            ConnectionOutcome::Rejected
        };
    }

    let Some(body_len) = content_length else {
        let _ = write_http_response(
            &mut stream,
            "411 Length Required",
            b"{\"error\":\"missing Content-Length\"}",
        )
        .await;
        return ConnectionOutcome::Rejected;
    };
    if body_len > REFUSE_TRUNCATE_BYTES {
        let _ = write_http_response(
            &mut stream,
            "413 Payload Too Large",
            b"{\"error\":\"payload exceeds 32 MB limit\"}",
        )
        .await;
        return ConnectionOutcome::Rejected;
    }

    // 3. Read remaining body bytes
    let body_start = header_end + 4;
    let mut body = Vec::with_capacity(body_len);
    if buf.len() > body_start {
        let already = (buf.len() - body_start).min(body_len);
        body.extend_from_slice(&buf[body_start..body_start + already]);
    }
    while body.len() < body_len {
        let remaining = body_len - body.len();
        let to_read = remaining.min(chunk.len());
        let Ok(n) = stream.read(&mut chunk[..to_read]).await else {
            return ConnectionOutcome::Rejected;
        };
        if n == 0 {
            let _ = write_http_response(
                &mut stream,
                "400 Bad Request",
                b"{\"error\":\"truncated body\"}",
            )
            .await;
            return ConnectionOutcome::Rejected;
        }
        body.extend_from_slice(&chunk[..n]);
    }

    // 4. Parse & merge peer BackupPayload, then return host's newly merged BackupPayload
    let incoming: BackupPayload = match serde_json::from_slice(&body) {
        Ok(p) => p,
        Err(_) => {
            let _ = write_http_response(
                &mut stream,
                "400 Bad Request",
                b"{\"error\":\"invalid BackupPayload JSON\"}",
            )
            .await;
            return ConnectionOutcome::Rejected;
        }
    };

    let now_iso = Utc::now().to_rfc3339();
    let today = Local::now().date_naive();
    let merge_report = match store.merge_backup(incoming, now_iso.clone(), today).await {
        Ok(r) => r,
        Err(e) => {
            let err_body = serde_json::json!({ "error": format!("merge failed: {e}") }).to_string();
            let _ = write_http_response(&mut stream, "400 Bad Request", err_body.as_bytes()).await;
            return ConnectionOutcome::Rejected;
        }
    };

    let host_payload = match store
        .build_backup_payload(source_device.to_string(), now_iso)
        .await
    {
        Ok(p) => p,
        Err(e) => {
            let err_body =
                serde_json::json!({ "error": format!("export failed: {e}") }).to_string();
            let _ = write_http_response(
                &mut stream,
                "500 Internal Server Error",
                err_body.as_bytes(),
            )
            .await;
            return ConnectionOutcome::Rejected;
        }
    };

    let response = LanPairExchangeResponse {
        payload: host_payload,
        merge_report,
    };
    let response_bytes = match serde_json::to_vec(&response) {
        Ok(b) => b,
        Err(_) => return ConnectionOutcome::Rejected,
    };

    if write_http_response(&mut stream, "200 OK", &response_bytes)
        .await
        .is_err()
    {
        return ConnectionOutcome::Rejected;
    }

    ConnectionOutcome::Synced(merge_report)
}

fn find_header_end(buf: &[u8]) -> Option<usize> {
    buf.windows(4).position(|w| w == b"\r\n\r\n")
}

async fn write_http_response<W: AsyncWriteExt + Unpin>(
    writer: &mut W,
    status: &str,
    body: &[u8],
) -> std::io::Result<()> {
    let header = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    writer.write_all(header.as_bytes()).await?;
    writer.write_all(body).await?;
    writer.flush().await?;
    let _ = writer.shutdown().await;
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use crate::types::{Assessment, AssessmentSource, AssessmentType, Course, ScheduleData};
    use std::sync::Mutex as StdMutex;

    async fn seed_two_stores() -> (Store, Store) {
        let host_store = Store::open_in_memory().await.unwrap();
        let peer_store = Store::open_in_memory().await.unwrap();
        let ref_date = chrono::NaiveDate::from_ymd_opt(2026, 11, 20).unwrap();

        host_store
            .save_schedule(
                ScheduleData {
                    semester: Some("Fall 2026".to_string()),
                    academic_week_start: None,
                    courses: vec![Course {
                        id: "CSE241".to_string(),
                        name: "Data Structures".to_string(),
                        color: "#1a73e8".to_string(),
                        bg: None,
                        border: None,
                        credits: None,
                        max_absences: None,
                        aliases: vec![],
                    }],
                    slots: vec![],
                },
                "2026-11-20T10:00:00Z".to_string(),
                ref_date,
            )
            .await
            .unwrap();

        peer_store
            .upsert_assessment(
                Assessment {
                    id: "manual-peer-1".to_string(),
                    course_id: Some("CSE241".to_string()),
                    course_name: Some("Data Structures".to_string()),
                    title: "Phone Quiz 1".to_string(),
                    assessment_type: AssessmentType::ClassQuiz,
                    date: chrono::NaiveDate::from_ymd_opt(2026, 12, 1),
                    day_name: None,
                    start_time: None,
                    end_time: None,
                    display_time: None,
                    room: None,
                    group: None,
                    instructor: None,
                    is_upcoming: true,
                    days_until: None,
                    urgency_level: crate::types::UrgencyLevel::Upcoming,
                    priority_score: 50,
                    topics: vec!["Trees".to_string()],
                    warnings: vec![],
                    ai_inference_note: None,
                    ai_study_plan: None,
                    estimated_study_hours: None,
                    elearning_url: None,
                    google_cal_url: None,
                    gcal_synced: false,
                    gcal_event_id: None,
                    color: None,
                    bg: None,
                    border: None,
                    semester: None,
                    email_subject: None,
                    email_sent_date: None,
                    source: AssessmentSource::Custom,
                    source_icon: None,
                    weightage_percent: None,
                    achieved_score: None,
                    max_score: None,
                    conflict_warning: None,
                    last_seen_source_run: None,
                    retired_source_run: None,
                },
                "2026-11-20T11:00:00Z".to_string(),
                ref_date,
            )
            .await
            .unwrap();

        (host_store, peer_store)
    }

    #[tokio::test]
    async fn bidirectional_lan_https_sync_rejects_wrong_token_then_merges_and_closes() {
        let (host_store, peer_store) = seed_two_stores().await;
        let events: Arc<StdMutex<Vec<LanPairEvent>>> = Arc::new(StdMutex::new(Vec::new()));
        let events_clone = Arc::clone(&events);
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host_with_device(
                host_store.clone(),
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                "quizradar-android".to_string(),
                move |ev| {
                    events_clone.lock().unwrap().push(ev);
                },
            )
            .await
            .unwrap();

        assert_eq!(info.pin.len(), 6);
        assert!(info.pin.bytes().all(|b| b.is_ascii_digit()));

        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-desktop".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();

        // 1. Wrong token -> rejected, session stays alive
        let err = exchange_with_lan_peer(
            "127.0.0.1",
            info.port,
            "wrong-token",
            &info.fingerprint_b64url,
            &peer_payload,
        )
        .await
        .unwrap_err();
        assert!(err.contains("rejected"), "unexpected error: {err}");

        // 2. Valid QR URI -> bidirectional merge succeeds & returns host payload
        let resp = exchange_with_lan_uri(&info.uri, &peer_payload)
            .await
            .unwrap();
        assert_eq!(resp.merge_report.assessments_replaced, 1);
        assert_eq!(resp.payload.client_device_id, "quizradar-android");
        assert_eq!(resp.payload.schedule.courses.len(), 1);
        assert_eq!(resp.payload.assessments.len(), 1);
        assert_eq!(resp.payload.assessments[0].title, "Phone Quiz 1");

        // 3. Listener auto-closed after 1 sync
        tokio::time::sleep(Duration::from_millis(50)).await;
        assert!(
            tokio::net::TcpStream::connect(("127.0.0.1", info.port))
                .await
                .is_err(),
            "ephemeral LAN pairing socket must close after 1 completed sync"
        );
        let recorded = events.lock().unwrap();
        assert!(matches!(
            recorded.first(),
            Some(LanPairEvent::Completed { .. })
        ));
    }

    #[tokio::test]
    async fn bidirectional_lan_sync_accepts_6digit_pin_and_pins_tls_fingerprint() {
        let (host_store, peer_store) = seed_two_stores().await;
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();

        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();

        // Wrong fingerprint is rejected during TLS handshake
        let bad_fp = URL_SAFE_NO_PAD.encode([0x42u8; 32]);
        let fp_err = exchange_with_lan_peer(
            "127.0.0.1",
            info.port,
            &format!("pin:{}", info.pin),
            &bad_fp,
            &peer_payload,
        )
        .await
        .unwrap_err();
        assert!(fp_err.contains("TLS certificate"), "got: {fp_err}");

        // Correct 6-digit PIN + matching fingerprint succeeds
        let resp = exchange_with_lan_peer(
            "127.0.0.1",
            info.port,
            &format!("pin:{}", info.pin),
            &info.fingerprint_b64url,
            &peer_payload,
        )
        .await
        .unwrap();
        assert_eq!(resp.merge_report.assessments_replaced, 1);
    }

    #[tokio::test]
    async fn five_wrong_pin_attempts_lock_out_and_close_session() {
        let (host_store, peer_store) = seed_two_stores().await;
        let events: Arc<StdMutex<Vec<LanPairEvent>>> = Arc::new(StdMutex::new(Vec::new()));
        let events_clone = Arc::clone(&events);
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                move |ev| {
                    events_clone.lock().unwrap().push(ev);
                },
            )
            .await
            .unwrap();

        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let wrong_pin = if info.pin == "000000" {
            "pin:111111"
        } else {
            "pin:000000"
        };

        for _ in 0..5 {
            let err = exchange_with_lan_peer(
                "127.0.0.1",
                info.port,
                wrong_pin,
                &info.fingerprint_b64url,
                &peer_payload,
            )
            .await
            .unwrap_err();
            assert!(err.contains("rejected"), "expected rejection, got {err}");
        }

        tokio::time::sleep(Duration::from_millis(50)).await;
        assert!(
            tokio::net::TcpStream::connect(("127.0.0.1", info.port))
                .await
                .is_err(),
            "listener must close immediately after 5 failed PIN attempts"
        );
        let recorded = events.lock().unwrap();
        assert!(matches!(
            recorded.first(),
            Some(LanPairEvent::Expired { reason }) if reason.contains("5 invalid PIN")
        ));
    }

    #[tokio::test]
    async fn client_rejects_public_ipv4_for_ssrf_protection() {
        let (_, peer_store) = seed_two_stores().await;
        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let fp = URL_SAFE_NO_PAD.encode([0x11u8; 32]);
        let err = exchange_with_lan_peer("8.8.8.8", 51823, "pin:123456", &fp, &peer_payload)
            .await
            .unwrap_err();
        assert!(err.contains("non-local address"), "got: {err}");
    }

    async fn send_raw_tls_request(
        port: u16,
        fp_b64url: &str,
        chunks: &[&[u8]],
    ) -> Result<String, String> {
        let fp_bytes = URL_SAFE_NO_PAD.decode(fp_b64url.as_bytes()).unwrap();
        let mut expected_fp = [0u8; 32];
        expected_fp.copy_from_slice(&fp_bytes);
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let cfg = ClientConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(PinnedSha256Verifier { expected_fp }))
            .with_no_client_auth();
        let connector = TlsConnector::from(Arc::new(cfg));
        let tcp = tokio::net::TcpStream::connect(("127.0.0.1", port))
            .await
            .map_err(|e| e.to_string())?;
        let server_name = ServerName::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST).into());
        let mut tls = connector
            .connect(server_name, tcp)
            .await
            .map_err(|e| e.to_string())?;
        for chunk in chunks {
            tls.write_all(chunk).await.map_err(|e| e.to_string())?;
            tls.flush().await.map_err(|e| e.to_string())?;
            if chunks.len() > 1 {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        }
        let _ = tls.shutdown().await;
        let mut resp = Vec::new();
        let _ = tls.read_to_end(&mut resp).await;
        Ok(String::from_utf8_lossy(&resp).into_owned())
    }

    #[tokio::test]
    async fn host_manager_rejects_public_ip_replaces_session_and_handles_ttl_expiry() {
        let (host_store, _) = seed_two_stores().await;
        let manager = LanPairManager::new();

        // Non-private host must be refused.
        let err = manager
            .start_for_host(
                host_store.clone(),
                Ipv4Addr::new(8, 8, 8, 8),
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap_err();
        assert!(err.contains("non-private address"), "got: {err}");

        // Starting a second session stops and replaces the first cleanly.
        let first = manager
            .start_for_host(
                host_store.clone(),
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();
        let second = manager
            .start_for_host(
                host_store.clone(),
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();
        assert_ne!(first.port, second.port);
        manager.stop().await;

        // Short TTL triggers Expired event and closes the listener.
        let events: Arc<std::sync::Mutex<Vec<LanPairEvent>>> =
            Arc::new(std::sync::Mutex::new(Vec::new()));
        let events_cb = Arc::clone(&events);
        let expiring = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_millis(50),
                move |ev| {
                    events_cb.lock().unwrap().push(ev);
                },
            )
            .await
            .unwrap();
        tokio::time::sleep(Duration::from_millis(140)).await;
        assert!(
            tokio::net::TcpStream::connect(("127.0.0.1", expiring.port))
                .await
                .is_err(),
            "expired listener must close"
        );
        let recorded = events.lock().unwrap();
        assert!(matches!(
            recorded.first(),
            Some(LanPairEvent::Expired { reason }) if reason.contains("timed out")
        ));
    }

    #[tokio::test]
    async fn detect_lan_ipv4_and_manager_start_auto_host() {
        let detected = detect_lan_ipv4();
        if let Some(ip) = detected {
            assert!(
                ip.is_private() || ip.is_link_local(),
                "detected IP must be private/link-local: {ip}"
            );
        }
        let (host_store, _) = seed_two_stores().await;
        let manager = LanPairManager::new();
        let res = manager.start(host_store, |_| {}).await;
        if let Some(ip) = detected {
            let info = res.unwrap();
            assert_eq!(info.host, ip.to_string());
            assert_eq!(info.pin.len(), 6);
            manager.stop().await;
        } else {
            let msg = res.unwrap_err();
            assert!(msg.contains("private Wi-Fi/LAN"), "got: {msg}");
        }
    }

    #[tokio::test]
    async fn client_validation_and_tls_fingerprint_mismatch_errors() {
        let (host_store, peer_store) = seed_two_stores().await;
        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let valid_fp = URL_SAFE_NO_PAD.encode([0x22u8; 32]);

        assert!(exchange_with_lan_uri("https://example.com", &peer_payload)
            .await
            .is_err());
        assert!(
            exchange_with_lan_peer("not-an-ip", 51823, "pin:123456", &valid_fp, &peer_payload)
                .await
                .unwrap_err()
                .contains("valid IPv4")
        );
        assert!(
            exchange_with_lan_peer("127.0.0.1", 443, "pin:123456", &valid_fp, &peer_payload)
                .await
                .unwrap_err()
                .contains("Invalid ephemeral pairing port")
        );
        assert!(
            exchange_with_lan_peer("127.0.0.1", 51823, "   ", &valid_fp, &peer_payload)
                .await
                .unwrap_err()
                .contains("Missing pairing token")
        );
        assert!(
            exchange_with_lan_peer("127.0.0.1", 51823, "pin:123456", "!!!", &peer_payload)
                .await
                .unwrap_err()
                .contains("fingerprint encoding")
        );
        let short_fp = URL_SAFE_NO_PAD.encode([0x22u8; 16]);
        assert!(
            exchange_with_lan_peer("127.0.0.1", 51823, "pin:123456", &short_fp, &peer_payload)
                .await
                .unwrap_err()
                .contains("32 bytes")
        );

        // Wrong 32-byte fingerprint must fail TLS pinning against a live server.
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();
        let wrong_fp = URL_SAFE_NO_PAD.encode([0xFFu8; 32]);
        let tls_err = exchange_with_lan_peer(
            "127.0.0.1",
            info.port,
            &format!("pin:{}", info.pin),
            &wrong_fp,
            &peer_payload,
        )
        .await
        .unwrap_err();
        assert!(
            tls_err.contains("TLS certificate verification failed"),
            "got: {tls_err}"
        );

        // Stopping the server and reconnecting hits the TCP connect-refused branch.
        manager.stop().await;
        tokio::time::sleep(Duration::from_millis(40)).await;
        let conn_err = exchange_with_lan_peer(
            "127.0.0.1",
            info.port,
            &format!("pin:{}", info.pin),
            &info.fingerprint_b64url,
            &peer_payload,
        )
        .await
        .unwrap_err();
        assert!(conn_err.contains("Could not connect"), "got: {conn_err}");
    }

    #[tokio::test]
    async fn server_handles_http_errors_chunked_body_and_rejection_lockout() {
        let (host_store, peer_store) = seed_two_stores().await;
        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(
                host_store.clone(),
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();
        let parsed = parse_lan_pair_uri(&info.uri).unwrap();
        let auth = format!("Bearer {}", parsed.token);

        // 1. Plain non-TLS TCP connection closed immediately (TLS accept error).
        {
            let mut plain = tokio::net::TcpStream::connect(("127.0.0.1", info.port))
                .await
                .unwrap();
            let _ = plain.write_all(b"NOT_TLS").await;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;

        // 2. Wrong method/path -> 404 Not Found.
        let r_404 = send_raw_tls_request(
            info.port,
            &info.fingerprint_b64url,
            &[b"GET /pair HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"],
        )
        .await
        .unwrap();
        assert!(r_404.starts_with("HTTP/1.1 404"), "got: {r_404}");

        // 3. Invalid UTF-8 headers -> 400 Bad Request.
        let r_utf8 = send_raw_tls_request(
            info.port,
            &info.fingerprint_b64url,
            &[b"\xff\xfe /pair HTTP/1.1\r\n\r\n"],
        )
        .await
        .unwrap();
        assert!(r_utf8.starts_with("HTTP/1.1 400"), "got: {r_utf8}");

        // 4. Oversized headers (>16 KiB) -> 431 Request Header Fields Too Large.
        let huge_hdr = vec![b'X'; MAX_HTTP_HEADER_BYTES + 64];
        let r_431 = send_raw_tls_request(info.port, &info.fingerprint_b64url, &[&huge_hdr])
            .await
            .unwrap();
        assert!(r_431.starts_with("HTTP/1.1 431"), "got: {r_431}");

        // 5. Missing Content-Length -> 411 Length Required.
        let req_411 = format!("POST /pair HTTP/1.1\r\nAuthorization: {auth}\r\n\r\n");
        let r_411 =
            send_raw_tls_request(info.port, &info.fingerprint_b64url, &[req_411.as_bytes()])
                .await
                .unwrap();
        assert!(r_411.starts_with("HTTP/1.1 411"), "got: {r_411}");

        // 6. Oversized Content-Length -> 413 Payload Too Large.
        let req_413 = format!(
            "POST /pair HTTP/1.1\r\nAuthorization: {auth}\r\nContent-Length: {}\r\n\r\n",
            REFUSE_TRUNCATE_BYTES + 1
        );
        let r_413 =
            send_raw_tls_request(info.port, &info.fingerprint_b64url, &[req_413.as_bytes()])
                .await
                .unwrap();
        assert!(r_413.starts_with("HTTP/1.1 413"), "got: {r_413}");

        // 7. Truncated body EOF -> 400 Bad Request.
        let req_trunc =
            format!("POST /pair HTTP/1.1\r\nAuthorization: {auth}\r\nContent-Length: 50\r\n\r\n{{");
        let r_trunc =
            send_raw_tls_request(info.port, &info.fingerprint_b64url, &[req_trunc.as_bytes()])
                .await
                .unwrap();
        assert!(r_trunc.starts_with("HTTP/1.1 400"), "got: {r_trunc}");

        // 8. Malformed JSON body -> 400 Bad Request.
        let req_bad_json = format!(
            "POST /pair HTTP/1.1\r\nAuthorization: {auth}\r\nContent-Length: 10\r\n\r\n{{not-json}}"
        );
        let r_bad_json = send_raw_tls_request(
            info.port,
            &info.fingerprint_b64url,
            &[req_bad_json.as_bytes()],
        )
        .await
        .unwrap();
        assert!(r_bad_json.starts_with("HTTP/1.1 400"), "got: {r_bad_json}");

        // 9. Multi-chunk valid body succeeds with 200 OK and closes session.
        let body_bytes = serde_json::to_vec(&peer_payload).unwrap();
        let mid = body_bytes.len() / 2;
        let hdr = format!(
            "POST /pair HTTP/1.1\r\nAuthorization: {auth}\r\nContent-Length: {}\r\n\r\n",
            body_bytes.len()
        );
        let r_ok = send_raw_tls_request(
            info.port,
            &info.fingerprint_b64url,
            &[hdr.as_bytes(), &body_bytes[..mid], &body_bytes[mid..]],
        )
        .await
        .unwrap();
        assert!(r_ok.starts_with("HTTP/1.1 200 OK"), "got: {r_ok}");

        // 10. Separate session locks out after MAX_REJECTED_ATTEMPTS (16) bad requests.
        let events: Arc<std::sync::Mutex<Vec<LanPairEvent>>> =
            Arc::new(std::sync::Mutex::new(Vec::new()));
        let events_cb = Arc::clone(&events);
        let lockout_info = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                move |ev| {
                    events_cb.lock().unwrap().push(ev);
                },
            )
            .await
            .unwrap();
        for _ in 0..MAX_REJECTED_ATTEMPTS {
            let r = send_raw_tls_request(
                lockout_info.port,
                &lockout_info.fingerprint_b64url,
                &[b"GET /nope HTTP/1.1\r\n\r\n"],
            )
            .await
            .unwrap();
            assert!(r.starts_with("HTTP/1.1 404"));
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
        let recorded = events.lock().unwrap();
        assert!(matches!(
            recorded.first(),
            Some(LanPairEvent::Expired { reason }) if reason.contains("too many invalid attempts")
        ));
    }

    #[test]
    fn lan_server_helpers_cover_constant_time_fallback_rt_and_tls12_verifier() {
        assert!(constant_time_eq(b"secret", b"secret"));
        assert!(!constant_time_eq(b"secret", b"secrex"));
        assert!(!constant_time_eq(b"short", b"longer"));

        assert_eq!(find_header_end(b"no-crlf-here"), None);
        assert_eq!(find_header_end(b"GET / HTTP/1.1\r\n\r\nbody"), Some(14));

        // Call resolve_lan_tokio_handle outside a tokio runtime on a dedicated OS thread.
        let handle = std::thread::spawn(resolve_lan_tokio_handle)
            .join()
            .unwrap()
            .unwrap();
        let val = handle.block_on(async { 42u32 });
        assert_eq!(val, 42);

        // Direct check of PinnedSha256Verifier::verify_tls12_signature & verify_server_cert.
        let (cert, _key, fp) = generate_ephemeral_cert(Ipv4Addr::LOCALHOST).unwrap();
        let verifier = PinnedSha256Verifier { expected_fp: fp };
        assert!(verifier
            .verify_server_cert(
                &cert,
                &[],
                &ServerName::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST).into()),
                &[],
                UnixTime::now(),
            )
            .is_ok());
        let bad_verifier = PinnedSha256Verifier {
            expected_fp: [0x00u8; 32],
        };
        assert!(bad_verifier
            .verify_server_cert(
                &cert,
                &[],
                &ServerName::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST).into()),
                &[],
                UnixTime::now(),
            )
            .is_err());
        assert!(!verifier.supported_verify_schemes().is_empty());
    }

    #[tokio::test]
    async fn tls12_client_exercises_verify_tls12_signature_against_live_host() {
        let (host_store, peer_store) = seed_two_stores().await;
        let peer_payload = peer_store
            .build_backup_payload(
                "quizradar-android".to_string(),
                "2026-11-20T11:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let manager = LanPairManager::new();
        let info = manager
            .start_for_host(
                host_store,
                Ipv4Addr::LOCALHOST,
                Duration::from_secs(30),
                |_| {},
            )
            .await
            .unwrap();
        let parsed = parse_lan_pair_uri(&info.uri).unwrap();
        let fp_bytes = URL_SAFE_NO_PAD
            .decode(info.fingerprint_b64url.as_bytes())
            .unwrap();
        let mut expected_fp = [0u8; 32];
        expected_fp.copy_from_slice(&fp_bytes);

        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let cfg = ClientConfig::builder_with_provider(provider)
            .with_protocol_versions(&[&rustls::version::TLS12])
            .unwrap()
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(PinnedSha256Verifier { expected_fp }))
            .with_no_client_auth();
        let connector = TlsConnector::from(Arc::new(cfg));
        let tcp = tokio::net::TcpStream::connect(("127.0.0.1", info.port))
            .await
            .unwrap();
        let server_name = ServerName::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST).into());
        let mut tls = connector.connect(server_name, tcp).await.unwrap();
        let body = serde_json::to_vec(&peer_payload).unwrap();
        let req = format!(
            "POST /pair HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nAuthorization: Bearer {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            info.port,
            parsed.token,
            body.len()
        );
        tls.write_all(req.as_bytes()).await.unwrap();
        tls.write_all(&body).await.unwrap();
        tls.flush().await.unwrap();
        let mut resp = Vec::new();
        let _ = tls.read_to_end(&mut resp).await;
        let resp_str = String::from_utf8_lossy(&resp);
        assert!(resp_str.starts_with("HTTP/1.1 200 OK"), "got: {resp_str}");
    }
}
