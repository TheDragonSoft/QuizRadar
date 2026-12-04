//! UniFFI binding module for Android and Kotlin integration.

use crate::auth::pkce::{random_state, PkceChallenge};
use crate::auth::providers::{
    google_authorize_url, google_token_exchange_params, google_union_scopes,
    microsoft_authorize_url, microsoft_token_exchange_params, microsoft_union_scopes,
    AuthorizeRequest, GoogleCapability, MicrosoftCapability, ProviderCapability,
    TokenExchangeRequest, GOOGLE_TOKEN_URL, MICROSOFT_TOKEN_URL,
};
use crate::cal::gcal::{push_assessments_to_google_calendar, GCAL_API_BASE};
use crate::cal::ics::{export_ics_all, export_ics_single};
use crate::parse::email::parse_email_announcement;
use crate::parse::ics::{parse_ics_assessments, IcsOrigin};
use crate::plan::conflicts::detect_conflicts;
use crate::plan::dashboard::{build_dashboard_summary, radar_order};
use crate::plan::study_blocks::{block_date_for, block_id_for, study_block_candidates};
use crate::plan::tasks::build_study_tasks;
use crate::sources::merge_preserving_user_fields;
use crate::sources::sync::{run_sync_with_ai as core_run_sync_with_ai, SyncConfig, SyncInput};
use crate::sources::{SourceProgress, SourceStatus, TokenProvider};
use crate::store::backup::{DriveBackupClient, PushOutcome};
use crate::store::Store;
use crate::types::{
    AcademicTrack, Assessment, CachedEmail, CompletedTopics, Course, CustomCalendarEvent,
    FeedConfig, ScheduleData, ScheduleSlot,
};
use crate::CORE_VERSION;
use chrono::{FixedOffset, NaiveDate};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum QuizRadarFfiError {
    #[error("Store error: {msg}")]
    Store { msg: String },
    #[error("Parse error: {msg}")]
    Parse { msg: String },
    #[error("Validation error: {msg}")]
    Validation { msg: String },
    #[error("Serialization error: {msg}")]
    Serialization { msg: String },
}

impl From<crate::store::db::StoreError> for QuizRadarFfiError {
    fn from(err: crate::store::db::StoreError) -> Self {
        QuizRadarFfiError::Store {
            msg: err.to_string(),
        }
    }
}

impl From<serde_json::Error> for QuizRadarFfiError {
    fn from(err: serde_json::Error) -> Self {
        QuizRadarFfiError::Serialization {
            msg: err.to_string(),
        }
    }
}

fn parse_ref_date(ref_date_iso: &str) -> Result<NaiveDate, QuizRadarFfiError> {
    NaiveDate::parse_from_str(ref_date_iso, "%Y-%m-%d").map_err(|e| QuizRadarFfiError::Validation {
        msg: format!("Invalid date '{ref_date_iso}': {e}"),
    })
}

#[uniffi::export]
pub fn core_version() -> String {
    CORE_VERSION.to_string()
}

#[uniffi::export]
pub fn parse_email(
    email_json: String,
    schedule_json: String,
    ref_date_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let email: CachedEmail = serde_json::from_str(&email_json)?;
    let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let parsed = parse_email_announcement(&email, &schedule, ref_date);
    Ok(serde_json::to_string(&parsed)?)
}

#[uniffi::export]
pub fn parse_ics(
    content: String,
    schedule_json: String,
    ref_date_iso: String,
    offset_seconds: i32,
) -> Result<String, QuizRadarFfiError> {
    let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let origin = IcsOrigin::Moodle { portal_url: None };
    let offset = parse_local_offset(offset_seconds)?;
    let (assessments, _stats) =
        parse_ics_assessments(&content, &schedule, &origin, ref_date, offset);
    Ok(serde_json::to_string(&assessments)?)
}

#[uniffi::export]
pub fn radar_order_list(
    assessments_json: String,
    ref_date_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let ordered = radar_order(&assessments, ref_date);
    Ok(serde_json::to_string(&ordered)?)
}

#[uniffi::export]
pub fn derive_dashboard_summary(
    assessments_json: String,
    topics_json: String,
    events_json: String,
    ref_date_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let topics: CompletedTopics = serde_json::from_str(&topics_json)?;
    let events: Vec<CustomCalendarEvent> = serde_json::from_str(&events_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let summary = build_dashboard_summary(&assessments, &topics, &events, ref_date);
    Ok(serde_json::to_string(&summary)?)
}

#[uniffi::export]
pub fn derive_study_tasks(
    assessments_json: String,
    topics_json: String,
    ref_date_iso: String,
    // The declared academic rhythm (`01` §4.1 track chips): tunes the
    // prep-day spread. Unknown/empty strings behave like the default.
    academic_track: String,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let topics: CompletedTopics = serde_json::from_str(&topics_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let track = AcademicTrack::from_config(Some(&academic_track));
    let tasks = build_study_tasks(&assessments, &topics, ref_date, track);
    Ok(serde_json::to_string(&tasks)?)
}

#[uniffi::export]
pub fn get_week_parity(date_iso: String) -> Result<String, QuizRadarFfiError> {
    let date = parse_ref_date(&date_iso)?;
    Ok(crate::plan::parity::date_week_parity(date).to_string())
}

#[uniffi::export]
pub fn calculate_gpa(
    courses_json: String,
    assessments_json: String,
    grades_json: String,
    scale: String,
) -> Result<String, QuizRadarFfiError> {
    let courses: Vec<crate::types::Course> = serde_json::from_str(&courses_json)?;
    let assessments: Vec<crate::types::Assessment> = serde_json::from_str(&assessments_json)?;
    let grades: std::collections::HashMap<String, crate::types::GradeRecord> =
        serde_json::from_str(&grades_json)?;
    let summary = crate::plan::gpa::calculate_gpa(&courses, &assessments, &grades, &scale);
    Ok(serde_json::to_string(&summary)?)
}

/// Thin UI-facing weighted grade-target calculator (`01` §4.2): given one
/// course's assessments, the recorded grades, the grading scale and the
/// requested target letter, returns the weighted percentage earned so far
/// and the average still needed on the remaining weight. Unknown weights are
/// handled as an honestly-labeled equal-weight assumption (`equal_weight_assumed`
/// plus `note`) — never silently treated as known. The full result schema
/// lives in [`crate::plan::grade_target::GradeTargetResult`].
#[uniffi::export]
pub fn calculate_grade_target(
    course_id: String,
    assessments_json: String,
    grades_json: String,
    scale: String,
    target_letter: String,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<crate::types::Assessment> = serde_json::from_str(&assessments_json)?;
    let grades: std::collections::HashMap<String, crate::types::GradeRecord> =
        serde_json::from_str(&grades_json)?;
    let result = crate::plan::grade_target::calculate_grade_target(
        &course_id,
        &assessments,
        &grades,
        &scale,
        &target_letter,
    );
    Ok(serde_json::to_string(&result)?)
}

#[uniffi::export]
pub fn calculate_study_cushion(
    schedule_json: String,
    events_json: String,
    assessments_json: String,
    tasks_json: String,
    ref_date_iso: String,
    waking_hours: Option<f32>,
) -> Result<String, QuizRadarFfiError> {
    let schedule: crate::types::ScheduleData = serde_json::from_str(&schedule_json)?;
    let events: Vec<crate::types::CustomCalendarEvent> = serde_json::from_str(&events_json)?;
    let assessments: Vec<crate::types::Assessment> = serde_json::from_str(&assessments_json)?;
    let tasks: Vec<crate::plan::tasks::DailyStudyTask> = serde_json::from_str(&tasks_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let cushion = crate::plan::cushion::calculate_daily_cushion(
        ref_date,
        &schedule.slots,
        &events,
        &assessments,
        &tasks,
        waking_hours,
    );
    Ok(serde_json::to_string(&cushion)?)
}

/// The content-addressed topic-completion key for one topic
/// (`plan::dashboard::topic_key_for_text`). Shells toggle by this key; the
/// FORMAT lives here so no shell re-implements the hash.
#[uniffi::export]
pub fn topic_key(assessment_id: String, topic_text: String) -> String {
    crate::plan::dashboard::topic_key_for_text(&assessment_id, &topic_text)
}

#[uniffi::export]
pub fn detect_schedule_conflicts(
    assessments_json: String,
    events_json: String,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let events: Vec<CustomCalendarEvent> = serde_json::from_str(&events_json)?;
    // A retired item (its source stopped announcing it) raises no conflict:
    // it is not on the radar any more.
    let live: Vec<Assessment> = assessments
        .into_iter()
        .filter(|assessment| assessment.retired_source_run.is_none())
        .collect();
    let conflicts = detect_conflicts(&live, &events);
    Ok(serde_json::to_string(&conflicts)?)
}

#[uniffi::export]
pub fn generate_study_blocks_for_exam(
    assessment_json: String,
    schedule_json: String,
    events_json: String,
    today_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let assessment: Assessment = serde_json::from_str(&assessment_json)?;
    let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
    let events: Vec<CustomCalendarEvent> = serde_json::from_str(&events_json)?;
    // Still parsed so a malformed reference date fails loudly; study blocks
    // are anchored on the assessment's own date, so today is otherwise unused.
    let _today = parse_ref_date(&today_iso)?;

    let block_id = block_id_for(&assessment.id);
    if events.iter().any(|e| e.id == block_id) {
        return Ok("[]".to_string());
    }

    // Undated assessments are unschedulable (`types.rs`): inventing "tomorrow"
    // fabricated an exam eve the radar explicitly says needs confirmation.
    let Some(exam_date) = assessment.date else {
        return Ok("[]".to_string());
    };
    let block_date = block_date_for(exam_date);
    let candidates = study_block_candidates(&schedule, &events, block_date);

    let mut generated = Vec::new();
    if let Some(candidate) = candidates.first() {
        let event = CustomCalendarEvent {
            id: block_id,
            title: format!("Study: {}", assessment.title),
            course_id: assessment.course_id.clone(),
            event_type: Some("Study Session".to_string()),
            date: Some(candidate.date),
            start_time: Some(candidate.start),
            end_time: Some(candidate.end),
            room: None,
            notes: Some(format!("Smart study block for {}", assessment.title)),
            color: Some("#10b981".to_string()),
        };
        generated.push(event);
    }

    Ok(serde_json::to_string(&generated)?)
}

#[uniffi::export]
pub fn export_ics_calendar(
    assessments_json: String,
    assessment_id: Option<String>,
) -> Result<String, QuizRadarFfiError> {
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let ics = match assessment_id {
        Some(id) => {
            let target = assessments.iter().find(|a| a.id == id).ok_or_else(|| {
                QuizRadarFfiError::Validation {
                    msg: format!("Assessment {id} not found"),
                }
            })?;
            export_ics_single(target)
                .map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?
        }
        None => export_ics_all(&assessments),
    };
    Ok(ics)
}

#[uniffi::export]
pub fn generate_practice_mcq(assessment_json: String) -> Result<String, QuizRadarFfiError> {
    let assessment: Assessment = serde_json::from_str(&assessment_json)?;
    let quiz = crate::ai::practice_fallback::generate_practice_locally(&assessment);
    Ok(serde_json::to_string(&quiz)?)
}

#[uniffi::export]
pub fn merge_sync_assessments(
    existing_json: String,
    incoming_json: String,
) -> Result<String, QuizRadarFfiError> {
    let existing: Vec<Assessment> = serde_json::from_str(&existing_json)?;
    let incoming: Vec<Assessment> = serde_json::from_str(&incoming_json)?;
    let (merged, counts) = merge_preserving_user_fields(&existing, incoming);
    let payload = serde_json::json!({
        "merged": merged,
        "counts": {
            "added": counts.added,
            "updated": counts.updated,
            "unchanged": counts.unchanged,
        }
    });
    Ok(serde_json::to_string(&payload)?)
}

/// Deduplicates and merges an array of `ExtractedSyllabus` JSON objects.
#[uniffi::export]
pub fn merge_extracted_syllabi_json(syllabi_json: String) -> Result<String, QuizRadarFfiError> {
    let items: Vec<crate::ai::tasks::ExtractedSyllabus> = serde_json::from_str(&syllabi_json)?;
    let merged = crate::ai::tasks::merge_extracted_syllabi(items);
    Ok(serde_json::to_string(&merged)?)
}

/// Converts an `ExtractedSyllabus` JSON object into domain `Assessment[]` JSON anchored at `ref_date_iso`.
#[uniffi::export]
pub fn syllabus_to_domain_assessments(
    extracted_json: String,
    ref_date_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let extracted: crate::ai::tasks::ExtractedSyllabus = serde_json::from_str(&extracted_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let assessments = crate::ai::tasks::syllabus_assessments_to_domain(&extracted, ref_date);
    Ok(serde_json::to_string(&assessments)?)
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
pub struct OAuthUrlPayload {
    pub url: String,
    pub verifier: String,
    pub state: String,
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
pub struct OAuthTokensPayload {
    pub access_token: String,
    pub refresh_token: Option<String>,
    pub expires_in: Option<u64>,
}

#[uniffi::export]
pub fn build_google_auth_url(
    client_id: String,
    redirect_uri: String,
) -> Result<String, QuizRadarFfiError> {
    let pkce = PkceChallenge::generate()
        .map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let verifier = pkce.verifier().to_string();
    let state = random_state().map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let scopes = google_union_scopes(&[
        GoogleCapability::GmailRead,
        GoogleCapability::UserProfile,
        GoogleCapability::CalendarEvents,
        GoogleCapability::DriveAppdata,
        GoogleCapability::ClassroomRead,
    ]);
    let req = AuthorizeRequest {
        client_id: &client_id,
        redirect_uri: &redirect_uri,
        scopes: &scopes,
        state: &state,
        code_challenge: pkce.challenge(),
    };
    let url = google_authorize_url(&req)
        .map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let payload = OAuthUrlPayload {
        url,
        verifier,
        state,
    };
    Ok(serde_json::to_string(&payload)?)
}

#[uniffi::export]
pub fn build_microsoft_auth_url(
    client_id: String,
    redirect_uri: String,
) -> Result<String, QuizRadarFfiError> {
    let pkce = PkceChallenge::generate()
        .map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let verifier = pkce.verifier().to_string();
    let state = random_state().map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let scopes = microsoft_union_scopes(&[
        MicrosoftCapability::OfflineAccess,
        MicrosoftCapability::UserProfile,
        MicrosoftCapability::MailRead,
        MicrosoftCapability::CalendarsRead,
    ]);
    let req = AuthorizeRequest {
        client_id: &client_id,
        redirect_uri: &redirect_uri,
        scopes: &scopes,
        state: &state,
        code_challenge: pkce.challenge(),
    };
    let url = microsoft_authorize_url(&req)
        .map_err(|e| QuizRadarFfiError::Validation { msg: e.to_string() })?;
    let payload = OAuthUrlPayload {
        url,
        verifier,
        state,
    };
    Ok(serde_json::to_string(&payload)?)
}

#[uniffi::export]
pub fn exchange_oauth_code(
    provider: String,
    client_id: String,
    code: String,
    redirect_uri: String,
    code_verifier: String,
    token_endpoint_override: Option<String>,
) -> Result<String, QuizRadarFfiError> {
    let exchange_req = TokenExchangeRequest {
        client_id: &client_id,
        code: &code,
        redirect_uri: &redirect_uri,
        code_verifier: &code_verifier,
        // The UniFFI tier exchanges public-client codes only; a confidential
        // client's secret never enters the core crate (and therefore never
        // reaches the WASM bundle). The desktop shell runs its own exchange
        // when a confidential Google client is in use.
        client_secret: None,
    };

    let (default_endpoint, form_params) = match provider.to_lowercase().as_str() {
        "google" => (
            GOOGLE_TOKEN_URL,
            google_token_exchange_params(&exchange_req),
        ),
        "microsoft" => (
            MICROSOFT_TOKEN_URL,
            microsoft_token_exchange_params(&exchange_req),
        ),
        other => {
            return Err(QuizRadarFfiError::Validation {
                msg: format!("Unsupported OAuth provider: {other}"),
            })
        }
    };

    let endpoint = if let Some(ref override_url) = token_endpoint_override {
        let trimmed = override_url.trim();
        if !trimmed.is_empty() {
            let parsed =
                reqwest::Url::parse(trimmed).map_err(|e| QuizRadarFfiError::Validation {
                    msg: format!("Invalid token_endpoint_override '{trimmed}': {e}"),
                })?;
            let host = parsed.host_str().unwrap_or("");
            let is_allowed = host == "oauth2.googleapis.com"
                || host == "login.microsoftonline.com"
                || host == "localhost"
                || host == "127.0.0.1"
                || host == "::1";
            if !is_allowed {
                return Err(QuizRadarFfiError::Validation {
                    msg: format!(
                        "Refusing untrusted token_endpoint_override host '{host}': must be Google, Microsoft, or loopback"
                    ),
                });
            }
            trimmed
        } else {
            default_endpoint
        }
    } else {
        default_endpoint
    };

    let rt = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| QuizRadarFfiError::Store {
            msg: format!("Failed to create tokio runtime: {e}"),
        })?;

    rt.block_on(async {
        let client = reqwest::Client::builder()
            .connect_timeout(std::time::Duration::from_secs(10))
            .timeout(std::time::Duration::from_secs(15))
            .build()
            .map_err(|e| QuizRadarFfiError::Store {
                msg: format!("Failed to build OAuth HTTP client: {e}"),
            })?;
        let resp = client
            .post(endpoint)
            .form(&form_params)
            .send()
            .await
            .map_err(|e| QuizRadarFfiError::Store {
                msg: format!("OAuth token request failed: {e}"),
            })?;

        if !resp.status().is_success() {
            let status = resp.status();
            let err_text = resp.text().await.unwrap_or_default();
            let oauth_provider = if provider.eq_ignore_ascii_case("google") {
                crate::auth::providers::OAuthProvider::Google
            } else {
                crate::auth::providers::OAuthProvider::Microsoft
            };
            let explained = crate::auth::providers::explain_oauth_error(oauth_provider, &err_text);
            return Err(QuizRadarFfiError::Validation {
                msg: if explained.trim().is_empty() {
                    format!("OAuth token exchange returned HTTP {status}")
                } else {
                    format!("OAuth token exchange returned HTTP {status}: {explained}")
                },
            });
        }

        let token_json: serde_json::Value =
            resp.json()
                .await
                .map_err(|e| QuizRadarFfiError::Serialization {
                    msg: format!("Failed to parse token response: {e}"),
                })?;

        let access_token = token_json["access_token"]
            .as_str()
            .ok_or_else(|| QuizRadarFfiError::Validation {
                msg: "Missing access_token in token response".to_string(),
            })?
            .to_string();

        let refresh_token = token_json["refresh_token"].as_str().map(|s| s.to_string());
        let expires_in = token_json["expires_in"].as_u64();

        let payload = OAuthTokensPayload {
            access_token,
            refresh_token,
            expires_in,
        };
        Ok(serde_json::to_string(&payload)?)
    })
}

#[uniffi::export]
pub fn notification_id_for(assessment_id: String, kind: String) -> i32 {
    let mut hash: u32 = 0x811c9dc5;
    for byte in format!("{kind}::{assessment_id}").bytes() {
        hash ^= byte as u32;
        hash = hash.wrapping_mul(0x01000193);
    }
    (hash & 0x7fffffff) as i32
}

/// Encodes a data-only `BackupPayload` JSON into a compressed `quizradar://pair?d=...` link.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn encode_pair_sync_link(payload_json: String) -> String {
    crate::sync::pair::encode_pair_sync_link(&payload_json)
}

/// Decodes and validates a `quizradar://pair?d=...` link into `BackupPayload` JSON.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn decode_pair_sync_link(raw_input: String) -> Result<String, QuizRadarFfiError> {
    crate::sync::pair::decode_pair_sync_link(&raw_input)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })
}

/// Conditionally applies two-stage compaction to `payload_json` when its compressed
/// link exceeds `max_link_bytes`. Returns JSON `{ "json": ..., "compacted": bool }`.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn compact_pair_sync_payload(
    payload_json: String,
    max_link_bytes: u32,
) -> Result<String, QuizRadarFfiError> {
    let res = crate::sync::pair::compact_payload_if_needed(&payload_json, max_link_bytes as usize)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    Ok(serde_json::to_string(&res)?)
}

/// Encodes `payload_json` for QR pairing using two-stage compaction only when needed.
/// Returns JSON `{ "link": ..., "compacted": bool, "fits_qr": bool, "byte_len": number }`.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn encode_pair_sync_qr(
    payload_json: String,
    max_link_bytes: u32,
) -> Result<String, QuizRadarFfiError> {
    let res = crate::sync::pair::encode_pair_sync_qr(&payload_json, max_link_bytes as usize)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    Ok(serde_json::to_string(&res)?)
}

/// Encodes arbitrary UTF-8 text into a Byte-mode ECC Level-L ISO/IEC 18004 QR matrix.
/// Returns JSON `{ "version": u8, "size": u32, "modules": "0101..." }`.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn encode_qr_matrix(text: String) -> Result<String, QuizRadarFfiError> {
    let matrix = crate::sync::qr::encode_qr_matrix(&text)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    Ok(serde_json::to_string(&matrix)?)
}

/// Parses and SSRF-validates an ephemeral Desktop LAN HTTPS pairing URI (`quizradar://lan?...`).
/// Rejects non-LAN/public IPv4 addresses, privileged ports, and malformed tokens/fingerprints.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn parse_lan_pair_uri(raw_input: String) -> Result<String, QuizRadarFfiError> {
    let parsed = crate::sync::pair::parse_lan_pair_uri(&raw_input)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    Ok(serde_json::to_string(&parsed)?)
}

/// Validates and compresses `BackupPayload` JSON using raw DEFLATE for local transports (e.g. NFC).
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn compress_sync_payload(payload_json: String) -> Result<Vec<u8>, QuizRadarFfiError> {
    crate::sync::pair::compress_sync_payload_bytes(&payload_json)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })
}

/// Decompresses and structurally validates raw DEFLATE sync bytes back into `BackupPayload` JSON.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn decompress_sync_payload(compressed: Vec<u8>) -> Result<String, QuizRadarFfiError> {
    crate::sync::pair::decompress_sync_payload_bytes(&compressed)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })
}

/// Encodes one course's schedule slots and public assessments into a privacy-scrubbed
/// 1-Tap Shareable Course Pack (`{ pack, links, qr }`).
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn encode_course_pack(
    course_id: String,
    schedule_json: String,
    assessments_json: String,
    web_base_url: Option<String>,
) -> Result<String, QuizRadarFfiError> {
    let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
    let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
    let pack = crate::sync::course_pack::build_course_pack(&course_id, &schedule, &assessments)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    let links = crate::sync::course_pack::encode_course_pack_links(&pack, web_base_url.as_deref())
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    let qr = if links.fits_qr {
        crate::sync::qr::encode_qr_matrix(&links.web_url).ok()
    } else {
        None
    };
    let out = serde_json::json!({
        "pack": pack,
        "links": links,
        "qr": qr,
    });
    Ok(serde_json::to_string(&out)?)
}

/// Decodes and validates a shared Course Pack link (`https://.../#course=...`,
/// `quizradar://course?d=...`, or raw token) into `CoursePackPayload` JSON.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn decode_course_pack_link(raw_input: String) -> Result<String, QuizRadarFfiError> {
    let pack = crate::sync::course_pack::decode_course_pack(&raw_input)
        .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
    Ok(serde_json::to_string(&pack)?)
}

/// Converts a decoded `CoursePackPayload` JSON into `{ schedule, assessments }`
/// anchored at `ref_date_iso`.
#[cfg(feature = "sync")]
#[uniffi::export]
pub fn course_pack_to_domain_json(
    pack_json: String,
    ref_date_iso: String,
) -> Result<String, QuizRadarFfiError> {
    let pack: crate::sync::course_pack::CoursePackPayload = serde_json::from_str(&pack_json)?;
    let ref_date = parse_ref_date(&ref_date_iso)?;
    let (schedule, assessments) = crate::sync::course_pack::course_pack_to_domain(&pack, ref_date);
    let out = serde_json::json!({
        "schedule": schedule,
        "assessments": assessments,
    });
    Ok(serde_json::to_string(&out)?)
}

/// Thread-safe NativeStore handle wrapping core `Store`.
#[derive(uniffi::Object)]
pub struct NativeStore {
    inner: Store,
    /// Single-flight gate for scan/push runs (desktop `AppState.sync_in_flight`
    /// parity): two overlapping runs would both load the same gcal map and
    /// both POST the same assessments as new events.
    sync_in_flight: AtomicBool,
    /// Scan-cancellation flag for the CURRENT run. Only the single-flight
    /// owner resets it (at run start), so a stale flag can never leak into a
    /// later run; `cancel_native_sync` sets it and wakes the notifier.
    scan_cancelled: AtomicBool,
    /// Wakes the awaiting scan so a cancel aborts the fetch phase instead of
    /// waiting out the source timeouts.
    scan_cancel_notify: tokio::sync::Notify,
    #[cfg(feature = "lan-server")]
    lan_pair: Arc<crate::sync::lan_server::LanPairManager>,
    #[cfg(feature = "lan-server")]
    lan_last_event: Arc<std::sync::Mutex<Option<String>>>,
}

/// Releases the single-flight gate even when the run errors or the future is
/// dropped mid-await.
struct SyncFlightGuard<'a>(&'a AtomicBool);

impl Drop for SyncFlightGuard<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Release);
    }
}

impl NativeStore {
    /// Claims the single-flight slot, mirroring the desktop command layer's
    /// compare-exchange guard.
    fn claim_sync_slot(&self) -> Result<SyncFlightGuard<'_>, QuizRadarFfiError> {
        if self
            .sync_in_flight
            .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
            .is_err()
        {
            return Err(QuizRadarFfiError::Validation {
                msg: "A sync operation is already in progress.".to_string(),
            });
        }
        Ok(SyncFlightGuard(&self.sync_in_flight))
    }

    /// Marks the current scan as cancelled and wakes the awaiting run so the
    /// fetch phase aborts promptly. Safe to call when nothing is running:
    /// the flag is only read by the single-flight owner and reset by it at
    /// run start.
    fn request_scan_cancel(&self) {
        self.scan_cancelled.store(true, Ordering::Release);
        self.scan_cancel_notify.notify_waiters();
    }

    async fn get_or_create_trial_install_id(&self) -> String {
        if let Ok(Some(existing)) = self
            .inner
            .get_config_string("ai_trial_install_id".to_string())
            .await
        {
            let trimmed = existing.trim().to_string();
            if trimmed.len() >= 16 {
                return trimmed;
            }
        }
        let generated = crate::ai::gemini::generate_trial_install_id();
        let _ = self
            .inner
            .set_config_string("ai_trial_install_id".to_string(), Some(generated.clone()))
            .await;
        generated
    }

    async fn effective_trial_relay_url(&self) -> Option<String> {
        self.inner
            .get_config_string("ai_trial_relay_url".to_string())
            .await
            .ok()
            .flatten()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
    }

    async fn persist_trial_quota_if_any(&self, provider: &crate::ai::gemini::GeminiProvider) {
        if let Some(quota) = provider.last_trial_quota() {
            if let Ok(serialized) = serde_json::to_string(&quota) {
                let _ = self
                    .inner
                    .set_config_string("ai_trial_quota_json".to_string(), Some(serialized))
                    .await;
            }
        }
    }

    /// Builds the consent-gated Gemini provider (BYOK first, then opt-in
    /// Zero-Key Trial AI Relay when `ai_trial_enabled` is true), or `None` with
    /// an honest reason (audit A07: the consent toggle is enforced HERE, at the
    /// core boundary — a shell that keeps a saved key or trial opt-in must not
    /// be able to send a request while AI is disabled).
    ///
    /// Keys travel into provider memory only; they never reach the store, a log
    /// line, or an error string, and BYOK keys ride `x-goog-api-key` exclusively.
    async fn consented_gemini_provider(
        &self,
        api_key: Option<String>,
    ) -> (Option<crate::ai::gemini::GeminiProvider>, Option<String>) {
        let consent = self
            .inner
            .get_config_bool("gemini_enabled".to_string(), false)
            .await
            .unwrap_or(false);
        if !consent {
            // Zero AI requests: no provider is even constructed, so a
            // retained key or trial toggle cannot send anything (A07).
            return (None, None);
        }

        let kv: std::sync::Arc<dyn crate::ai::provider::QuotaKv> =
            std::sync::Arc::new(self.inner.quota_kv());
        let ledger = std::sync::Arc::new(crate::ai::provider::QuotaLedger::new(kv, None));

        if let Some(key) = api_key
            .map(|k| k.trim().to_string())
            .filter(|k| !k.is_empty())
        {
            return match crate::ai::gemini::GeminiProvider::production(
                Some(key.clone()),
                std::sync::Arc::new(chrono::Utc::now),
                Some(ledger),
            ) {
                Ok(provider) => (Some(provider), None),
                Err(e) => (
                    None,
                    Some(format!(
                        "Gemini could not be initialized ({}) — the local heuristic was used instead.",
                        crate::ai::gemini::redact_key(&e, &key)
                    )),
                ),
            };
        }

        let trial_enabled = self
            .inner
            .get_config_bool("ai_trial_enabled".to_string(), false)
            .await
            .unwrap_or(false);
        if trial_enabled {
            let install_id = self.get_or_create_trial_install_id().await;
            let relay_url = self.effective_trial_relay_url().await;
            return match crate::ai::gemini::GeminiProvider::production_trial_relay(
                relay_url.as_deref(),
                install_id,
                "android",
                std::sync::Arc::new(chrono::Utc::now),
                Some(ledger),
            ) {
                Ok(provider) => (Some(provider), None),
                Err(e) => (
                    None,
                    Some(format!(
                        "Free Starter AI could not be initialized ({e}) — the local heuristic was used instead."
                    )),
                ),
            };
        }

        (
            None,
            Some(
                "AI is enabled but no Gemini key is saved — add a free Gemini key or enable Free Starter AI in Settings."
                    .to_string(),
            ),
        )
    }

    async fn require_consented_vision_provider(
        &self,
        api_key: String,
        consent_off_msg: &str,
    ) -> Result<crate::ai::gemini::GeminiProvider, QuizRadarFfiError> {
        let consent = self
            .inner
            .get_config_bool("gemini_enabled".to_string(), false)
            .await
            .unwrap_or(false);
        if !consent {
            return Err(QuizRadarFfiError::Validation {
                msg: consent_off_msg.to_string(),
            });
        }
        let kv: std::sync::Arc<dyn crate::ai::provider::QuotaKv> =
            std::sync::Arc::new(self.inner.quota_kv());
        let ledger = std::sync::Arc::new(crate::ai::provider::QuotaLedger::new(kv, None));
        let trimmed = api_key.trim().to_string();
        if !trimmed.is_empty() {
            return crate::ai::gemini::GeminiProvider::production(
                Some(trimmed),
                std::sync::Arc::new(chrono::Utc::now),
                Some(ledger),
            )
            .map_err(|e| QuizRadarFfiError::Validation { msg: e });
        }
        let trial_enabled = self
            .inner
            .get_config_bool("ai_trial_enabled".to_string(), false)
            .await
            .unwrap_or(false);
        if trial_enabled {
            let install_id = self.get_or_create_trial_install_id().await;
            let relay_url = self.effective_trial_relay_url().await;
            return crate::ai::gemini::GeminiProvider::production_trial_relay(
                relay_url.as_deref(),
                install_id,
                "android",
                std::sync::Arc::new(chrono::Utc::now),
                Some(ledger),
            )
            .map_err(|e| QuizRadarFfiError::Validation { msg: e });
        }
        Err(QuizRadarFfiError::Validation {
            msg: crate::ai::provider::AiError::NoKey.to_string(),
        })
    }
}

#[uniffi::export]
pub fn open_native_store(db_path: String) -> Result<Arc<NativeStore>, QuizRadarFfiError> {
    let db = crate::store::db::Db::open(std::path::Path::new(&db_path))?;
    let store = Store::wrap(db);
    Ok(Arc::new(NativeStore {
        inner: store,
        sync_in_flight: AtomicBool::new(false),
        scan_cancelled: AtomicBool::new(false),
        scan_cancel_notify: tokio::sync::Notify::new(),
        #[cfg(feature = "lan-server")]
        lan_pair: Arc::new(crate::sync::lan_server::LanPairManager::new()),
        #[cfg(feature = "lan-server")]
        lan_last_event: Arc::new(std::sync::Mutex::new(None)),
    }))
}

#[uniffi::export]
pub fn open_in_memory_native_store() -> Result<Arc<NativeStore>, QuizRadarFfiError> {
    let db = crate::store::db::Db::open_in_memory()?;
    let store = Store::wrap(db);
    Ok(Arc::new(NativeStore {
        inner: store,
        sync_in_flight: AtomicBool::new(false),
        scan_cancelled: AtomicBool::new(false),
        scan_cancel_notify: tokio::sync::Notify::new(),
        #[cfg(feature = "lan-server")]
        lan_pair: Arc::new(crate::sync::lan_server::LanPairManager::new()),
        #[cfg(feature = "lan-server")]
        lan_last_event: Arc::new(std::sync::Mutex::new(None)),
    }))
}

#[uniffi::export]
impl NativeStore {
    pub async fn get_state(&self, ref_date_iso: String) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.load_state(ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn save_schedule(
        &self,
        schedule_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .save_schedule(schedule, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn upsert_course(
        &self,
        course_json: String,
        slots_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let course: Course = serde_json::from_str(&course_json)?;
        let slots: Vec<ScheduleSlot> = serde_json::from_str(&slots_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .upsert_course(course, slots, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn delete_course(
        &self,
        code: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.delete_course(code, updated_at, ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Replaces the radar with `assessments_json`.
    ///
    /// This is an EXPLICIT, caller-driven write (the Android shell sets the
    /// radar and resets it), NOT the scan path: an empty list really does
    /// mean "the radar is empty now", so it is allowed to clear it. The scan
    /// path goes through the store's `replace_assessments`, which refuses an
    /// empty replace — a scan that found nothing must never wipe the radar.
    pub async fn replace_assessments(
        &self,
        assessments_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .replace_assessments_allowing_empty(assessments, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn toggle_topic(
        &self,
        topic_key: String,
        done: bool,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .set_topic_done(topic_key, done, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn update_grade(
        &self,
        assessment_id: String,
        achieved: Option<f64>,
        max: Option<f64>,
        weightage: Option<f64>,
        clear_achieved: bool,
        clear_max: bool,
        clear_weightage: bool,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let change = crate::store::repo::GradeChange {
            achieved_score: if clear_achieved {
                crate::store::repo::FieldUpdate::Clear
            } else if let Some(val) = achieved {
                crate::store::repo::FieldUpdate::Set(val)
            } else {
                crate::store::repo::FieldUpdate::Keep
            },
            max_score: if clear_max {
                crate::store::repo::FieldUpdate::Clear
            } else if let Some(val) = max {
                crate::store::repo::FieldUpdate::Set(val)
            } else {
                crate::store::repo::FieldUpdate::Keep
            },
            weightage_percent: if clear_weightage {
                crate::store::repo::FieldUpdate::Clear
            } else if let Some(val) = weightage {
                crate::store::repo::FieldUpdate::Set(val)
            } else {
                crate::store::repo::FieldUpdate::Keep
            },
        };
        let snapshot = self
            .inner
            .update_grade(assessment_id, change, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn upsert_custom_event(
        &self,
        event_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let event: CustomCalendarEvent = serde_json::from_str(&event_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .upsert_custom_event(event, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn delete_custom_event(
        &self,
        id: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .delete_custom_event(id, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Feed upsert (https-only URL enforced by the store).
    pub async fn save_feed(
        &self,
        feed_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let feed: FeedConfig = serde_json::from_str(&feed_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.save_feed(feed, updated_at, ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Feed delete. A deleted feed stays deleted and touches nothing else —
    /// the snapshot returned is the whole app state, so the caller can see
    /// its unrelated config survived (audit "deleted feed stays deleted
    /// without changing preferences").
    pub async fn delete_feed(
        &self,
        id: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.delete_feed(id, updated_at, ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn set_config_string(
        &self,
        key: String,
        value: Option<String>,
    ) -> Result<(), QuizRadarFfiError> {
        self.inner.set_config_string(key, value).await?;
        Ok(())
    }

    pub async fn get_config_string(
        &self,
        key: String,
    ) -> Result<Option<String>, QuizRadarFfiError> {
        let val = self.inner.get_config_string(key).await?;
        Ok(val)
    }

    pub async fn set_config_bool(&self, key: String, value: bool) -> Result<(), QuizRadarFfiError> {
        self.inner.set_config_bool(key, value).await?;
        Ok(())
    }

    pub async fn get_config_bool(
        &self,
        key: String,
        default: bool,
    ) -> Result<bool, QuizRadarFfiError> {
        let val = self.inner.get_config_bool(key, default).await?;
        Ok(val)
    }

    pub async fn export_backup(
        &self,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let json = self
            .inner
            .export_v4_backup_json(updated_at, ref_date)
            .await?;
        Ok(json)
    }

    pub async fn import_backup(
        &self,
        backup_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let report = self
            .inner
            .import_v4_backup(backup_json, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&report)?)
    }

    /// Exports a data-only `BackupPayload` JSON (structurally token-free)
    /// for serverless peer-to-peer sync (`quizradar://pair`).
    pub async fn export_sync_payload(
        &self,
        device_id: String,
        updated_at: String,
    ) -> Result<String, QuizRadarFfiError> {
        let payload = self
            .inner
            .build_backup_payload(device_id, updated_at)
            .await?;
        Ok(serde_json::to_string(&payload)?)
    }

    /// Additively merges a data-only `BackupPayload` JSON from a peer device
    /// (never overwrites newer local assessments/grades/topics). Returns
    /// serialized `MergeReport`.
    pub async fn merge_sync_payload(
        &self,
        payload_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let payload: crate::store::backup::BackupPayload = serde_json::from_str(&payload_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let report = self
            .inner
            .merge_backup(payload, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&report)?)
    }

    /// Additively imports courses, weekly slots, and assessments (used by
    /// Multi-Syllabus Import and 1-Tap Course Pack Import). Returns JSON
    /// `{ "state": AppSnapshot, "report": CourseImportReport }`.
    pub async fn apply_course_bundle(
        &self,
        schedule_json: String,
        assessments_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let schedule: ScheduleData = serde_json::from_str(&schedule_json)?;
        let assessments: Vec<Assessment> = serde_json::from_str(&assessments_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let (state, report) = self
            .inner
            .apply_course_bundle(schedule, assessments, updated_at, ref_date)
            .await?;
        let out = serde_json::json!({
            "state": state,
            "report": report,
        });
        Ok(serde_json::to_string(&out)?)
    }

    /// The transactional whole-store reset (`store::Store::reset_all`): one
    /// SQLite transaction wipes every owned table — feeds, config, tokens
    /// metadata, attendance, flashcards, quiz attempts, mistake bank, study
    /// sessions, email caches included. The shell must NOT hand-roll a
    /// partial wipe around this (audit A05).
    pub async fn reset_all(&self) -> Result<(), QuizRadarFfiError> {
        self.inner.reset_all().await?;
        Ok(())
    }

    pub async fn upsert_assessment(
        &self,
        assessment_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let assessment: Assessment = serde_json::from_str(&assessment_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .upsert_assessment(assessment, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Reassigns an assessment to `new_course_id` and optionally records its
    /// previous unrecognized code as an alias on the target course.
    pub async fn reassign_assessment_course(
        &self,
        assessment_id: String,
        new_course_id: String,
        add_alias: bool,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .reassign_assessment_course(
                assessment_id,
                new_course_id,
                add_alias,
                updated_at,
                ref_date,
            )
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Returns a JSON array of sorted course codes seen in assessments or cached
    /// announcement emails that do not match any enrolled course or alias.
    pub async fn list_unlinked_course_codes(&self) -> Result<String, QuizRadarFfiError> {
        let codes = self.inner.list_unlinked_course_codes().await?;
        Ok(serde_json::to_string(&codes)?)
    }

    pub async fn delete_assessment(
        &self,
        id: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .delete_assessment(id, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn record_attendance(
        &self,
        slot_id: String,
        course_id: String,
        date_iso: String,
        status: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let date = parse_ref_date(&date_iso)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let att_status = match status.trim().to_ascii_lowercase().as_str() {
            "absent" => crate::types::AttendanceStatus::Absent,
            "excused" => crate::types::AttendanceStatus::Excused,
            "attended" => crate::types::AttendanceStatus::Attended,
            other => {
                return Err(QuizRadarFfiError::Validation {
                    msg: format!(
                        "unknown attendance status: '{other}' (expected attended, absent, excused)"
                    ),
                });
            }
        };
        let entry = crate::types::AttendanceEntry {
            id: format!("att-{slot_id}-{date_iso}"),
            slot_id,
            course_id,
            date_iso: date,
            status: att_status,
            updated_at,
        };
        let snapshot = self.inner.record_attendance(entry, ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    /// Deletes the persisted attendance mark for one slot occurrence - the
    /// write half of the toggle cycle's excused -> clear step. The deleted id
    /// is the same deterministic `att-{slot_id}-{date_iso}` that
    /// [`Self::record_attendance`] mints. Returns the post-delete snapshot.
    pub async fn delete_attendance(
        &self,
        slot_id: String,
        date_iso: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .delete_attendance(slot_id, date_iso, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn list_attendance(
        &self,
        course_id: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let entries = self.inner.list_attendance(course_id).await?;
        Ok(serde_json::to_string(&entries)?)
    }

    /// Per-course attendance summaries derived from the persisted records.
    pub async fn attendance_summaries(&self) -> Result<String, QuizRadarFfiError> {
        let summaries = self.inner.attendance_summaries().await?;
        Ok(serde_json::to_string(&summaries)?)
    }

    pub async fn set_course_absence_limit(
        &self,
        course_id: String,
        max_absences: Option<u32>,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self
            .inner
            .set_course_absence_limit(course_id, max_absences, updated_at, ref_date)
            .await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn log_study_session(
        &self,
        session_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let mut session: crate::types::StudySessionRecord = serde_json::from_str(&session_json)?;
        if !updated_at.trim().is_empty() {
            session.timestamp = updated_at;
        }
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.log_study_session(session, ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn get_study_analytics(
        &self,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let analytics = self.inner.get_study_analytics(ref_date).await?;
        Ok(serde_json::to_string(&analytics)?)
    }

    /// The persisted study-session history (optionally per course) — the
    /// read twin of [`Self::log_study_session`].
    pub async fn list_study_sessions(
        &self,
        course_id: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let sessions = self.inner.list_study_sessions(course_id).await?;
        Ok(serde_json::to_string(&sessions)?)
    }

    pub async fn save_quiz_attempt(
        &self,
        attempt_json: String,
        mistakes_json: String,
        updated_at: String,
        ref_date_iso: String,
    ) -> Result<String, QuizRadarFfiError> {
        let attempt: crate::types::QuizAttempt = serde_json::from_str(&attempt_json)?;
        let mistakes: Vec<crate::types::MistakeRecord> = serde_json::from_str(&mistakes_json)?;
        let ref_date = parse_ref_date(&ref_date_iso)?;
        self.inner
            .save_quiz_attempt(attempt, mistakes, updated_at)
            .await?;
        let snapshot = self.inner.load_state(ref_date).await?;
        Ok(serde_json::to_string(&snapshot)?)
    }

    pub async fn list_mistakes(
        &self,
        assessment_id: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let mistakes = self.inner.list_mistakes(assessment_id).await?;
        Ok(serde_json::to_string(&mistakes)?)
    }

    /// The persisted quiz-attempt history (optionally per assessment).
    pub async fn list_quiz_attempts(
        &self,
        assessment_id: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let attempts = self.inner.list_quiz_attempts(assessment_id).await?;
        Ok(serde_json::to_string(&attempts)?)
    }

    pub async fn resolve_mistake(
        &self,
        mistake_id: String,
        updated_at: String,
    ) -> Result<String, QuizRadarFfiError> {
        let resolved = self.inner.resolve_mistake(mistake_id, updated_at).await?;
        Ok(serde_json::to_string(
            &serde_json::json!({ "resolved": resolved }),
        )?)
    }

    pub async fn upsert_flashcard(
        &self,
        card_json: String,
        updated_at: String,
    ) -> Result<String, QuizRadarFfiError> {
        let card: crate::types::Flashcard = serde_json::from_str(&card_json)?;
        let updated = self.inner.upsert_flashcard(card, updated_at).await?;
        Ok(serde_json::to_string(&updated)?)
    }

    pub async fn list_flashcards(
        &self,
        course_id: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let cards = self.inner.list_flashcards(course_id).await?;
        Ok(serde_json::to_string(&cards)?)
    }

    pub async fn delete_flashcard(&self, card_id: String) -> Result<String, QuizRadarFfiError> {
        let deleted = self.inner.delete_flashcard(card_id).await?;
        Ok(serde_json::to_string(
            &serde_json::json!({ "deleted": deleted }),
        )?)
    }

    pub async fn review_flashcard(
        &self,
        card_id: String,
        correct: bool,
        ref_date_iso: String,
        updated_at: String,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let card = self
            .inner
            .review_flashcard(card_id, correct, ref_date, updated_at)
            .await?;
        Ok(serde_json::to_string(&card)?)
    }

    /// The timetable vision import (`01` §4.1, `05` §4 task b).
    ///
    /// The shell owns the picker and the key; the core owns the prompt, the
    /// validation and the drop rules — so the desktop shell, the browser tier
    /// and Android all run the SAME extraction instead of three copies of it.
    ///
    /// The key is the user's own BYOK key: it travels in the `x-goog-api-key`
    /// header only, is never written to the store and never reaches an error
    /// string (the provider redacts it). The usage counter is the
    /// store-backed Pacific-day ledger, so an Android import is counted
    /// exactly like a desktop one.
    ///
    /// The response is JSON: `{"schedule": …, "dropped_courses": n,
    /// "dropped_slots": n}`. The dropped counts are honest — rows the model
    /// got wrong are counted, never repaired into existence.
    ///
    /// The `async_runtime = "tokio"` attribute is load-bearing: UniFFI 0.28
    /// polls exported async methods on the foreign thread, where no tokio
    /// reactor exists — the Gemini HTTP request would panic there. The
    /// attribute runs the future on the bundled async-compat global runtime
    /// instead. Same reason every async method that touches the network
    /// carries it.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn extract_timetable_from_image(
        &self,
        image_b64: String,
        mime: String,
        api_key: String,
    ) -> Result<String, QuizRadarFfiError> {
        let provider = self
            .require_consented_vision_provider(
                api_key,
                "AI features are turned off in Settings, so this request cannot leave \
                 the device. Turn Gemini back on to import a timetable image.",
            )
            .await?;

        let extracted_res = crate::ai::tasks::extract_timetable(&provider, &image_b64, &mime).await;
        self.persist_trial_quota_if_any(&provider).await;
        let extracted =
            extracted_res.map_err(|e| QuizRadarFfiError::Validation { msg: e.reason() })?;

        let payload = serde_json::json!({
            "schedule": extracted.schedule,
            "dropped_courses": extracted.dropped_courses,
            "dropped_slots": extracted.dropped_slots,
        });
        Ok(serde_json::to_string(&payload)?)
    }

    /// Extracts courses, weekly slots, and syllabus assessments/weights from
    /// one syllabus PDF or image (`01` §4.1, consent-gated at the core boundary).
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn extract_syllabus_from_document(
        &self,
        document_b64: String,
        mime: String,
        api_key: String,
    ) -> Result<String, QuizRadarFfiError> {
        let provider = self
            .require_consented_vision_provider(
                api_key,
                "AI features are turned off in Settings, so this request cannot leave \
                 the device. Turn Gemini back on to import a syllabus.",
            )
            .await?;

        let extracted_res =
            crate::ai::tasks::extract_syllabus(&provider, &document_b64, &mime).await;
        self.persist_trial_quota_if_any(&provider).await;
        let extracted =
            extracted_res.map_err(|e| QuizRadarFfiError::Validation { msg: e.reason() })?;
        Ok(serde_json::to_string(&extracted)?)
    }

    /// Deterministically parses a shared or pasted announcement message
    /// (WhatsApp, Telegram, Discord, SMS, or copied portal notice) against the
    /// student's saved weekly timetable without requiring AI or network access.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn parse_shared_announcement_json(
        &self,
        subject: String,
        text: String,
    ) -> Result<String, QuizRadarFfiError> {
        let today = chrono::Utc::now().date_naive();
        let schedule = self.inner.load_state(today).await?.schedule;
        let subject_opt = (!subject.trim().is_empty()).then_some(subject.as_str());
        let assessment =
            crate::parse::email::parse_shared_announcement(subject_opt, &text, &schedule, today)
                .map_err(|msg| QuizRadarFfiError::Validation { msg })?;
        Ok(serde_json::to_string(&assessment)?)
    }

    /// Consent-gated extraction of a single academic announcement from a shared
    /// screenshot (PNG, JPEG, or WebP) or PDF notice (`application/pdf`), anchored
    /// against the student's saved timetable.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn extract_announcement_from_document_json(
        &self,
        document_b64: String,
        mime: String,
        api_key: String,
    ) -> Result<String, QuizRadarFfiError> {
        let provider = self
            .require_consented_vision_provider(
                api_key,
                "AI features are turned off in Settings, so this screenshot cannot leave \
                 the device. Turn Gemini back on (or paste the text) to capture it.",
            )
            .await?;

        let today = chrono::Utc::now().date_naive();
        let schedule = self.inner.load_state(today).await?.schedule;
        let extracted_res = crate::ai::tasks::extract_announcement_from_document(
            &provider,
            &document_b64,
            &mime,
            &schedule,
            today,
        )
        .await;
        self.persist_trial_quota_if_any(&provider).await;
        let assessment =
            extracted_res.map_err(|e| QuizRadarFfiError::Validation { msg: e.reason() })?;
        Ok(serde_json::to_string(&assessment)?)
    }

    /// Returns the most recently observed Trial AI Relay quota snapshot as
    /// JSON (`{limit, remaining, resetIso}` or `{}`).
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn get_trial_ai_quota_json(&self) -> Result<String, QuizRadarFfiError> {
        Ok(self
            .inner
            .get_config_string("ai_trial_quota_json".to_string())
            .await?
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "{}".to_string()))
    }

    /// Requests cancellation of the in-flight native scan. The abort is
    /// honoured during the fetch phase and re-checked before every persist,
    /// so a cancelled scan leaves the radar, the email cache and the
    /// 'Last synced' stamp exactly as they were. The report of the cancelled
    /// run carries `"cancelled": true` — the shell may show that honestly
    /// instead of a fake success.
    #[uniffi::method]
    pub fn cancel_native_sync(&self) {
        self.request_scan_cancel();
    }

    /// Starts an ephemeral pinned-TLS LAN HTTPS host session on Android, returning
    /// `LanPairSessionInfo` JSON (`uri`, `host`, `port`, `fingerprintB64url`, `pin`, `qr`, ...).
    pub async fn start_lan_pair_session(
        &self,
        host_override: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        #[cfg(feature = "lan-server")]
        {
            if let Ok(mut guard) = self.lan_last_event.lock() {
                *guard = None;
            }
            let event_slot = Arc::clone(&self.lan_last_event);
            let on_event = move |ev: crate::sync::lan_server::LanPairEvent| {
                if let Ok(json) = serde_json::to_string(&ev) {
                    if let Ok(mut guard) = event_slot.lock() {
                        *guard = Some(json);
                    }
                }
            };
            let trimmed_override = host_override
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            let info = if let Some(host_str) = trimmed_override {
                let ip: std::net::Ipv4Addr =
                    host_str
                        .parse()
                        .map_err(|_| QuizRadarFfiError::Validation {
                            msg: format!("Invalid private IPv4 address '{host_str}'."),
                        })?;
                self.lan_pair
                    .start_for_host_with_device(
                        self.inner.clone(),
                        ip,
                        crate::sync::lan_server::LAN_PAIR_SESSION_TTL,
                        "quizradar-android".to_string(),
                        on_event,
                    )
                    .await
                    .map_err(|msg| QuizRadarFfiError::Validation { msg })?
            } else {
                self.lan_pair
                    .start_with_device(
                        self.inner.clone(),
                        "quizradar-android".to_string(),
                        on_event,
                    )
                    .await
                    .map_err(|msg| QuizRadarFfiError::Validation { msg })?
            };
            Ok(serde_json::to_string(&info)?)
        }
        #[cfg(not(feature = "lan-server"))]
        {
            let _ = host_override;
            Err(QuizRadarFfiError::Validation {
                msg: "LAN pairing server feature is not enabled in this core build.".to_string(),
            })
        }
    }

    /// Stops any active ephemeral LAN HTTPS host session immediately.
    pub async fn stop_lan_pair_session(&self) -> Result<(), QuizRadarFfiError> {
        #[cfg(feature = "lan-server")]
        {
            self.lan_pair.stop().await;
            if let Ok(mut guard) = self.lan_last_event.lock() {
                *guard = None;
            }
        }
        Ok(())
    }

    /// Pops and returns the latest completed or expired `LanPairEvent` JSON, if any.
    #[uniffi::method]
    pub fn poll_lan_pair_event(&self) -> Option<String> {
        #[cfg(feature = "lan-server")]
        {
            self.lan_last_event
                .lock()
                .ok()
                .and_then(|mut guard| guard.take())
        }
        #[cfg(not(feature = "lan-server"))]
        {
            None
        }
    }

    /// Consent-gated practice-quiz generation (audit A07): with the store's
    /// `gemini_enabled` consent flag on AND a BYOK key (or opt-in starter trial),
    /// the quiz is authored by Gemini Flash-Lite through the real provider +
    /// quota ledger; anything else falls back to deterministic on-device authoring.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn generate_practice_quiz(
        &self,
        assessment_json: String,
        gemini_api_key: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let assessment: Assessment = serde_json::from_str(&assessment_json)?;
        let consent = self
            .inner
            .get_config_bool("gemini_enabled".to_string(), false)
            .await
            .unwrap_or(false);
        let (provider_opt, provider_note) = self.consented_gemini_provider(gemini_api_key).await;
        let mut fallback_reason = if !consent {
            Some(
                "AI features are turned off in Settings - the quiz was generated on-device."
                    .to_string(),
            )
        } else {
            provider_note
        };

        let quiz = if let Some(provider) = provider_opt.as_ref() {
            let gen_res = crate::ai::tasks::generate_practice(provider, &assessment).await;
            self.persist_trial_quota_if_any(provider).await;
            match gen_res {
                Ok(quiz) => quiz,
                Err(e) => {
                    fallback_reason = Some(format!(
                        "Gemini was unavailable ({}) - the quiz was generated on-device.",
                        e.reason()
                    ));
                    crate::ai::practice_fallback::generate_practice_locally(&assessment)
                }
            }
        } else {
            if consent && fallback_reason.is_none() {
                fallback_reason =
                    Some("No Gemini key is saved - the quiz was generated on-device.".to_string());
            }
            crate::ai::practice_fallback::generate_practice_locally(&assessment)
        };

        let mut value = serde_json::to_value(&quiz)?;
        if let Some(reason) = fallback_reason {
            value["fallback_reason"] = serde_json::Value::String(reason);
        }
        Ok(serde_json::to_string(&value)?)
    }

    /// Consent-gated "Optimize with AI" study plan (audit A07). With consent
    /// on AND a BYOK key (or opt-in starter trial), [`crate::ai::tasks::optimize_plan`]
    /// proposes the roadmap and every readiness/urgency number is re-validated
    /// against the real store state; consent off, a missing key or any provider
    /// error returns the deterministic planner's payload with `source:
    /// "deterministic"` and a note that names what happened.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn optimize_study_plan(
        &self,
        ref_date_iso: String,
        gemini_api_key: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let ref_date = parse_ref_date(&ref_date_iso)?;
        let snapshot = self.inner.load_state(ref_date).await?;
        let (email_ai, mut ai_note) = self.consented_gemini_provider(gemini_api_key).await;

        if let Some(provider) = email_ai.as_ref() {
            let opt_res = crate::ai::tasks::optimize_plan(
                provider,
                &snapshot.assessments,
                &snapshot.schedule,
                &snapshot.completed_topics,
                ref_date,
            )
            .await;
            self.persist_trial_quota_if_any(provider).await;
            match opt_res {
                Ok(payload) => {
                    let note = serde_json::json!({
                        "source": "ai",
                        "note": format!(
                            "Roadmap optimized by Gemini ({}) and re-validated against your real progress.",
                            crate::ai::provider::AiModel::Flash.model_id()
                        ),
                        "tasks": payload,
                    });
                    return Ok(serde_json::to_string(&note)?);
                }
                Err(e) => {
                    ai_note = Some(format!(
                        "Gemini was unavailable ({}) - showing the deterministic study plan.",
                        e.reason()
                    ));
                }
            }
        }

        let track = AcademicTrack::from_config(
            self.inner
                .get_config_string("academic_track".to_string())
                .await
                .unwrap_or(None)
                .as_deref(),
        );
        let tasks = build_study_tasks(
            &snapshot.assessments,
            &snapshot.completed_topics,
            ref_date,
            track,
        );
        let payload = serde_json::json!({
            "source": "deterministic",
            "note": ai_note.unwrap_or_else(|| {
                "AI features are turned off in Settings - the study plan is the deterministic planner.".to_string()
            }),
            "tasks": tasks,
        });
        Ok(serde_json::to_string(&payload)?)
    }
}

// ---------------------------------------------------------------------------
// Sync / calendar / backup engine (phase 08 Android parity with the desktop
// `commands/sync.rs` orchestration)
// ---------------------------------------------------------------------------

/// FFI mirror of [`ProviderCapability`] (`auth::providers`): tells the shell
/// WHICH capability a token is needed for, so it can serve/refresh the right
/// grant. One variant per capability — no stringly-typed plumbing.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiProviderCapability {
    GoogleGmailRead,
    GoogleUserProfile,
    GoogleCalendarEvents,
    GoogleDriveAppdata,
    GoogleClassroomRead,
    MicrosoftOfflineAccess,
    MicrosoftUserProfile,
    MicrosoftMailRead,
    MicrosoftCalendarsRead,
    MicrosoftSignIn,
    MicrosoftGroupRead,
    MicrosoftFilesRead,
}

impl From<FfiProviderCapability> for ProviderCapability {
    fn from(capability: FfiProviderCapability) -> Self {
        match capability {
            FfiProviderCapability::GoogleGmailRead => GoogleCapability::GmailRead.into(),
            FfiProviderCapability::GoogleUserProfile => GoogleCapability::UserProfile.into(),
            FfiProviderCapability::GoogleCalendarEvents => GoogleCapability::CalendarEvents.into(),
            FfiProviderCapability::GoogleDriveAppdata => GoogleCapability::DriveAppdata.into(),
            FfiProviderCapability::GoogleClassroomRead => GoogleCapability::ClassroomRead.into(),
            FfiProviderCapability::MicrosoftOfflineAccess => {
                MicrosoftCapability::OfflineAccess.into()
            }
            FfiProviderCapability::MicrosoftUserProfile => MicrosoftCapability::UserProfile.into(),
            FfiProviderCapability::MicrosoftMailRead => MicrosoftCapability::MailRead.into(),
            FfiProviderCapability::MicrosoftCalendarsRead => {
                MicrosoftCapability::CalendarsRead.into()
            }
            FfiProviderCapability::MicrosoftSignIn => MicrosoftCapability::SignIn.into(),
            FfiProviderCapability::MicrosoftGroupRead => MicrosoftCapability::GroupRead.into(),
            FfiProviderCapability::MicrosoftFilesRead => MicrosoftCapability::FilesRead.into(),
        }
    }
}

impl From<ProviderCapability> for FfiProviderCapability {
    fn from(capability: ProviderCapability) -> Self {
        match capability {
            ProviderCapability::Google(GoogleCapability::GmailRead) => Self::GoogleGmailRead,
            ProviderCapability::Google(GoogleCapability::UserProfile) => Self::GoogleUserProfile,
            ProviderCapability::Google(GoogleCapability::CalendarEvents) => {
                Self::GoogleCalendarEvents
            }
            ProviderCapability::Google(GoogleCapability::DriveAppdata) => Self::GoogleDriveAppdata,
            ProviderCapability::Google(GoogleCapability::ClassroomRead) => {
                Self::GoogleClassroomRead
            }
            ProviderCapability::Microsoft(MicrosoftCapability::OfflineAccess) => {
                Self::MicrosoftOfflineAccess
            }
            ProviderCapability::Microsoft(MicrosoftCapability::UserProfile) => {
                Self::MicrosoftUserProfile
            }
            ProviderCapability::Microsoft(MicrosoftCapability::MailRead) => Self::MicrosoftMailRead,
            ProviderCapability::Microsoft(MicrosoftCapability::CalendarsRead) => {
                Self::MicrosoftCalendarsRead
            }
            ProviderCapability::Microsoft(MicrosoftCapability::SignIn) => Self::MicrosoftSignIn,
            ProviderCapability::Microsoft(MicrosoftCapability::GroupRead) => {
                Self::MicrosoftGroupRead
            }
            ProviderCapability::Microsoft(MicrosoftCapability::FilesRead) => {
                Self::MicrosoftFilesRead
            }
        }
    }
}

/// The shell's bearer supply (the platform half of the auth story, `04` §4.3).
///
/// Implement this over EncryptedSharedPreferences (refresh tokens) + in-memory
/// access tokens. Called synchronously from the Rust scan/push engine — the
/// implementation MAY block briefly (e.g. a silent refresh round-trip) but
/// must not call back into the core. Called again after a 401: return a
/// freshly refreshed token if possible, or the same one (the 401 then
/// surfaces honestly as a per-source failure).
///
/// Secrecy: the token travels ONLY in this return value, is never persisted
/// by the core, and never appears in a core error string. Return `None` when
/// no usable token exists for the capability — sources report that honestly
/// instead of pretending.
#[uniffi::export(callback_interface)]
pub trait FfiTokenProvider: Send + Sync {
    /// Current access token for `capability`, or `None` when unavailable.
    fn bearer_token(
        &self,
        capability: FfiProviderCapability,
    ) -> Result<Option<String>, QuizRadarFfiError>;
}

/// Real per-source progress pulses for the scan overlay (`03` §B3: no staged
/// fiction). `stage` is one of the machine-checkable labels the core emits:
/// `"connecting"`, `"searching"`, `"fetching"`, `"parsing"`, `"done"`,
/// `"skipped"`, `"failed"`. `found` counts items discovered so far, `done`
/// counts units of work completed. A source that was never enabled emits NO
/// pulses — never render a stage the core did not report.
#[uniffi::export(callback_interface)]
pub trait FfiSyncProgressListener: Send + Sync {
    fn on_progress(&self, source: String, stage: String, found: u32, done: u32);
}

/// Per-run scan toggles (the caller's controls, `01` §4.1). Feeds are NOT
/// here: they live in the store and are loaded per run.
///
/// Desktop derivation the Android shell should mirror (see
/// `run_native_sync` KDoc): `gmail_enabled` = signed in to Google;
/// `teams_enabled` = signed in to Microsoft AND the Teams toggle;
/// `classroom_enabled` = signed in to Google AND the Classroom toggle
/// (default: follow the Google account); `moodle_enabled` = the Moodle
/// toggle (default off).
#[derive(Debug, Clone, Default, uniffi::Record)]
pub struct FfiSyncConfig {
    pub gmail_enabled: bool,
    pub teams_enabled: bool,
    pub moodle_enabled: bool,
    pub classroom_enabled: bool,
    /// Moodle iCal channel URL. Empty/None = channel off.
    pub moodle_ical_url: Option<String>,
    /// Moodle REST base URL — only used together with `moodle_rest_token`
    /// (a half-configured pair is reported, not half-run).
    pub moodle_rest_url: Option<String>,
    /// Per-call Moodle web-service token. Runtime plumbing only: the core
    /// never stores it, logs it, or puts it in an error string.
    pub moodle_rest_token: Option<String>,
}

/// Bridges an [`FfiTokenProvider`] to the core's async [`TokenProvider`].
/// The callback is synchronous (a memory read or a short blocking refresh);
/// the async wrapper is what the sources await.
struct FfiTokenBridge {
    inner: Box<dyn FfiTokenProvider>,
}

impl FfiTokenBridge {
    fn capability_result(
        inner: &dyn FfiTokenProvider,
        capability: ProviderCapability,
    ) -> Result<String, String> {
        match inner.bearer_token(FfiProviderCapability::from(capability)) {
            Ok(Some(token)) if !token.trim().is_empty() => Ok(token),
            Ok(_) => Err(format!(
                "the device returned no token for {capability:?} — sign in to enable this source"
            )),
            Err(error) => Err(error.to_string()),
        }
    }
}

impl TokenProvider for FfiTokenBridge {
    fn bearer<'a>(
        &'a self,
        capability: ProviderCapability,
    ) -> Pin<Box<dyn std::future::Future<Output = Result<String, String>> + Send + 'a>> {
        // The callback is synchronous by contract; there is nothing to await.
        Box::pin(std::future::ready(Self::capability_result(
            self.inner.as_ref(),
            capability,
        )))
    }
}

/// The caller's local-offset and stamps, one per method. The core owns no
/// clock: every timestamp in a persisted row comes from the caller.
fn parse_local_offset(offset_seconds: i32) -> Result<FixedOffset, QuizRadarFfiError> {
    FixedOffset::east_opt(offset_seconds).ok_or_else(|| QuizRadarFfiError::Validation {
        msg: format!("Invalid local UTC offset {offset_seconds}s (must be within ±24h)"),
    })
}

#[uniffi::export]
impl NativeStore {
    /// Runs the full source scan (Gmail/Teams/Moodle/Classroom/.ics feeds)
    /// and persists the merged radar — the Android twin of the desktop
    /// `run_sync` command.
    ///
    /// What it does, in order (identical to the desktop orchestration):
    /// 1. loads schedule + existing radar + feeds from this store,
    /// 2. runs every source enabled in `sync_config` concurrently — tokens
    ///    arrive only through the callback interfaces, only for sources that
    ///    are enabled AND signed in,
    /// 3. merges with user-field preservation (grades, gcal flags survive),
    ///    applies retire-unseen semantics for authoritative sources,
    /// 4. persists the merged radar through the store (an empty scan NEVER
    ///    wipes the radar), and stamps "Last synced" ONLY when at least one
    ///    source actually ran,
    /// 5. returns the honest report as JSON:
    ///    `{"success": true, "totalNew": n, "totalUpdated": n,
    ///      "notes": [...], "discoveredTeams": [Course...],
    ///      "perSource": [{"name", "status": "ran"|"skipped"|"failed",
    ///                     "detail": skip-reason-or-error|null, "found": n,
    ///                     "runId": id|null}, ...]}`.
    ///
    /// `discoveredTeams` are COURSE DISCOVERIES ONLY — adopting them into the
    /// schedule is always the user's explicit decision (use `upsertCourse`).
    ///
    /// Clock injection (core owns no wall clock): `todayIso` is the device's
    /// local date `YYYY-MM-DD`, `offsetSeconds` its UTC offset, `nowIso` the
    /// UTC RFC3339 stamp for row mutations, `localStamp` the human-readable
    /// "Last synced" stamp (desktop uses `yyyy-MM-dd HH:mm`).
    ///
    /// Single-flight: a second overlapping scan/push returns an error.
    ///
    /// Cancellation (audit A07 follow-up to the desktop parity): the shell
    /// can abort the fetch phase via [`Self::cancel_native_sync`]. A
    /// cancelled scan persists NOTHING — no email cache, no radar replace,
    /// no extraction cache, no 'Last synced' stamp — and reports
    /// `{"success": false, "cancelled": true, ...}` instead of pretending a
    /// half-run succeeded.
    ///
    /// AI enhancement (audit A07): when the store's `gemini_enabled` consent
    /// flag is on AND the shell passes the user's own BYOK key, Gmail
    /// announcements are re-read by Gemini Flash-Lite through the same
    /// extraction pipeline the desktop uses, with the store-backed quota
    /// ledger and the persisted per-email extraction cache. With consent off
    /// NO provider is constructed and NO request leaves the device, even
    /// with a key still saved.
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn run_native_sync(
        &self,
        sync_config: FfiSyncConfig,
        today_iso: String,
        offset_seconds: i32,
        now_iso: String,
        local_stamp: String,
        progress: Box<dyn FfiSyncProgressListener>,
        google_tokens: Option<Box<dyn FfiTokenProvider>>,
        microsoft_tokens: Option<Box<dyn FfiTokenProvider>>,
        gemini_api_key: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let _guard = self.claim_sync_slot()?;
        // Only the single-flight owner resets the flag, so a cancel requested
        // while nothing ran cannot leak into this run.
        self.scan_cancelled.store(false, Ordering::Release);
        let today = parse_ref_date(&today_iso)?;
        let local = parse_local_offset(offset_seconds)?;

        let snapshot = self.inner.load_state(today).await?;
        let google: Option<Arc<dyn TokenProvider>> = google_tokens
            .map(|tokens| Arc::new(FfiTokenBridge { inner: tokens }) as Arc<dyn TokenProvider>);
        let microsoft: Option<Arc<dyn TokenProvider>> = microsoft_tokens
            .map(|tokens| Arc::new(FfiTokenBridge { inner: tokens }) as Arc<dyn TokenProvider>);

        let config = SyncConfig {
            gmail_enabled: sync_config.gmail_enabled,
            teams_enabled: sync_config.teams_enabled,
            moodle_enabled: sync_config.moodle_enabled,
            classroom_enabled: sync_config.classroom_enabled,
            feeds: snapshot.feeds.clone(),
            google,
            microsoft,
            moodle_ical_url: sync_config.moodle_ical_url,
            moodle_rest_url: sync_config.moodle_rest_url,
            moodle_rest_token: sync_config.moodle_rest_token,
        };
        let cached_emails = self.inner.load_cached_emails().await?;
        // Prior AI extractions keyed by context-sensitive extraction key
        // (desktop parity: email hash + model ladder + task identity +
        // schedule snapshot). An unchanged email against an unchanged schedule
        // is re-merged without a second provider call.
        let mut cached_extractions = std::collections::HashMap::new();
        for email in &cached_emails {
            let hash =
                crate::sources::sync::compute_extraction_cache_key(email, &snapshot.schedule);
            if let Ok(Some(extraction)) = self.inner.get_email_ai_extraction(&hash).await {
                cached_extractions.insert(hash, extraction);
            }
        }
        let (email_ai, mut ai_note) = self.consented_gemini_provider(gemini_api_key).await;
        let input = SyncInput {
            schedule: snapshot.schedule,
            emails_cache: cached_emails,
            existing_assessments: snapshot.assessments,
            reference_date: today,
            local,
            cached_extractions,
        };

        let progress_cb = move |pulse: SourceProgress| {
            progress.on_progress(
                pulse.name,
                pulse.stage.to_string(),
                u32::try_from(pulse.found).unwrap_or(u32::MAX),
                u32::try_from(pulse.done).unwrap_or(u32::MAX),
            );
        };

        // The cancel flag is checked again after the fetch completes and
        // before every persist below, so a cancel that lands in the gap
        // between fetch and write still persists nothing.
        let cancelled = || self.scan_cancelled.load(Ordering::Acquire);

        // `biased` + pre-registered interest: a cancel that fires while the
        // fetch is still pending aborts the fetch future (dropping it) —
        // the same semantics as the desktop's watch-channel abort.
        let mut cancel_wait = std::pin::pin!(self.scan_cancel_notify.notified());
        cancel_wait.as_mut().enable();
        let fetch = core_run_sync_with_ai(
            &config,
            &input,
            None,
            email_ai
                .as_ref()
                .map(|p| p as &dyn crate::ai::provider::AiProvider),
            &progress_cb,
        );
        let report = tokio::select! {
            biased;
            _ = &mut cancel_wait => {
                return Ok(serde_json::json!({
                    "success": false,
                    "cancelled": true,
                    "message": "Scan cancelled - nothing was saved.",
                    "totalNew": 0,
                    "totalUpdated": 0,
                    "notes": [],
                    "perSource": [],
                })
                .to_string());
            }
            result = fetch => result.map_err(|e| QuizRadarFfiError::Store { msg: e })?,
        };
        if let Some(provider) = email_ai.as_ref() {
            self.persist_trial_quota_if_any(provider).await;
        }

        if cancelled() {
            return Ok(serde_json::json!({
                "success": false,
                "cancelled": true,
                "message": "Scan cancelled just before saving - nothing was written.",
                "totalNew": 0,
                "totalUpdated": 0,
                "notes": [],
                "perSource": [],
            })
            .to_string());
        }

        if !report.emails_cache.is_empty() {
            self.inner
                .save_cached_emails(report.emails_cache, now_iso.clone())
                .await?;
        }

        // "Last synced" reflects real fetches only: a scan in which every
        // source was skipped or failed fetched nothing, so no stamp is
        // written (desktop parity).
        let fetched_anything = report
            .per_source
            .iter()
            .any(|run| matches!(run.status, SourceStatus::Ran));

        if !report.assessments.is_empty() {
            self.inner
                .replace_assessments(report.assessments, now_iso.clone(), today)
                .await?;
        } else if fetched_anything {
            self.inner
                .replace_assessments_allowing_empty(report.assessments, now_iso.clone(), today)
                .await?;
        }

        let mut notes = report.notes;
        if let Some(note) = ai_note.take() {
            notes.push(note);
        }
        // New AI extractions land in the persisted cache, exactly like the
        // desktop shell does — the NEXT rescan reuses them without spending
        // quota again.
        for (cache_key, email_id, extraction) in &report.new_extractions {
            let _ = self
                .inner
                .save_email_ai_extraction(
                    cache_key,
                    email_id,
                    extraction,
                    crate::ai::provider::AiModel::FlashLite.model_id(),
                    now_iso.clone(),
                )
                .await;
        }
        if fetched_anything {
            if let Err(e) = self.inner.set_last_gmail_sync(local_stamp).await {
                // The scan itself succeeded; say so in the report instead of
                // pretending the whole scan failed (desktop parity).
                notes.push(format!(
                    "The scan finished, but the 'Last synced' stamp could not be saved: {e}"
                ));
            }
        }

        let discovered_teams = report
            .discovered_teams
            .map(|d| d.courses)
            .unwrap_or_default();
        let per_source: Vec<serde_json::Value> = report
            .per_source
            .iter()
            .map(|run| {
                let (status, detail) = match &run.status {
                    SourceStatus::Ran => ("ran", serde_json::Value::Null),
                    SourceStatus::Skipped { reason } => ("skipped", serde_json::json!(reason)),
                    SourceStatus::Failed { error } => ("failed", serde_json::json!(error)),
                };
                serde_json::json!({
                    "name": run.name,
                    "status": status,
                    "detail": detail,
                    "found": run.found,
                    "runId": run.run_id,
                })
            })
            .collect();

        let payload = serde_json::json!({
            "success": true,
            "totalNew": report.total_new,
            "totalUpdated": report.total_updated,
            "notes": notes,
            "discoveredTeams": discovered_teams,
            "perSource": per_source,
        });
        Ok(serde_json::to_string(&payload)?)
    }

    /// Pushes every dated upcoming assessment to the user's primary Google
    /// Calendar — the Android twin of the desktop `run_gcal_sync` command.
    ///
    /// Idempotency: the persisted `synced_gcal_map` is loaded, used (mapped
    /// id = PUT, unmapped = POST, 404 on PUT = re-create) and re-persisted
    /// with this run's pairs; the "Last synced" stamp is written only after a
    /// push that really reached Google Calendar. Scope refusals (401/403)
    /// surface as `needsScope` and mark NOTHING as synced. Returns JSON:
    /// `{"success", "created", "updated", "totalPushable", "failedIds": [...],
    /// "skippedUndated", "needsScope", "message", "syncedMap": {...}}`.
    ///
    /// `gcalBaseUrl`: override of the API root for recorded-fixture tests
    /// only — production passes `None` (the real Google Calendar endpoint).
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn push_native_gcal(
        &self,
        today_iso: String,
        offset_seconds: i32,
        local_stamp: String,
        tokens: Box<dyn FfiTokenProvider>,
        gcal_base_url: Option<String>,
    ) -> Result<String, QuizRadarFfiError> {
        let _guard = self.claim_sync_slot()?;
        let today = parse_ref_date(&today_iso)?;
        let offset = parse_local_offset(offset_seconds)?;

        let snapshot = self.inner.load_state(today).await?;
        let provider = FfiTokenBridge { inner: tokens };
        let synced_map = self.inner.synced_gcal_map().await?;
        let offset_fn = move || offset;
        let client =
            crate::sources::http_client().map_err(|e| QuizRadarFfiError::Store { msg: e })?;
        let base_url = if let Some(ref override_url) = gcal_base_url {
            let trimmed = override_url.trim();
            if !trimmed.is_empty() {
                let parsed =
                    reqwest::Url::parse(trimmed).map_err(|e| QuizRadarFfiError::Validation {
                        msg: format!("invalid gcal_base_url '{trimmed}': {e}"),
                    })?;
                let host = parsed.host_str().unwrap_or("");
                let is_allowed = host == "www.googleapis.com"
                    || host == "localhost"
                    || host == "127.0.0.1"
                    || host == "::1";
                if !is_allowed {
                    return Err(QuizRadarFfiError::Validation {
                        msg: format!(
                            "refusing untrusted gcal_base_url host '{host}': must be www.googleapis.com or loopback"
                        ),
                    });
                }
                trimmed.to_string()
            } else {
                GCAL_API_BASE.to_string()
            }
        } else {
            GCAL_API_BASE.to_string()
        };

        let report = push_assessments_to_google_calendar(
            &client,
            &base_url,
            &provider,
            &snapshot.assessments,
            &synced_map,
            &offset_fn,
        )
        .await;

        // The map MERGES with what was persisted (desktop parity): the report
        // holds only this run's pairs, and replacing wholesale would erase
        // assessments that were excluded from this run.
        if report.success && (!report.synced.is_empty() || !report.failed_ids.is_empty()) {
            let mut merged = synced_map;
            for (assessment_id, event_id) in report.synced.iter() {
                merged.insert(assessment_id.clone(), event_id.clone());
            }
            self.inner
                .set_synced_gcal_map(merged)
                .await
                .map_err(|e| QuizRadarFfiError::Store {
                    msg: format!(
                        "The calendar push finished, but the Calendar event map could not be saved: {e}"
                    ),
                })?;
            self.inner
                .set_last_gcal_sync(local_stamp)
                .await
                .map_err(|e| QuizRadarFfiError::Store {
                    msg: format!(
                        "The calendar push finished, but the 'Last synced' stamp could not be saved: {e}"
                    ),
                })?;
        }

        let synced_map_out = report.synced_map();
        let payload = serde_json::json!({
            "success": report.success,
            "created": report.created,
            "updated": report.updated,
            "totalPushable": report.total_pushable,
            "failedIds": report.failed_ids,
            "skippedUndated": report.skipped_undated,
            "needsScope": report.needs_scope,
            "message": report.message,
            "syncedMap": synced_map_out,
        });
        Ok(serde_json::to_string(&payload)?)
    }

    /// Pushes the data-only Drive-appDataFolder backup (`04` §4.6). The
    /// payload is built from THIS store and is token-free by construction
    /// (the payload type structurally cannot carry credentials); the access
    /// token arrives only through `tokens` and lives only in request headers.
    /// Returns JSON: `{"created": bool, "fileId": string|null}`.
    /// `deviceId` identifies the pushing device in the payload (e.g.
    /// `"quizradar-android"`).
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn push_native_drive_backup(
        &self,
        device_id: String,
        now_iso: String,
        local_stamp: String,
        tokens: Box<dyn FfiTokenProvider>,
    ) -> Result<String, QuizRadarFfiError> {
        let device_id = device_id.trim();
        if device_id.is_empty() {
            return Err(QuizRadarFfiError::Validation {
                msg: "Backup needs a device id.".to_string(),
            });
        }
        let access_token = drive_access_token(tokens.as_ref())?;
        let client = DriveBackupClient::new(access_token)?;
        let payload = self
            .inner
            .build_backup_payload(device_id.to_string(), now_iso)
            .await?;
        let outcome = client.push(&payload).await?;
        self.inner.set_last_backup_push(local_stamp).await?;
        let body = match outcome {
            PushOutcome::Created => serde_json::json!({
                "created": true,
                "fileId": serde_json::Value::Null,
            }),
            PushOutcome::Updated { file_id } => serde_json::json!({
                "created": false,
                "fileId": file_id,
            }),
        };
        Ok(serde_json::to_string(&body)?)
    }

    /// Pulls the Drive-appDataFolder backup and merges it additively
    /// (topics true-only, grades upsert-fill, remote wins only when strictly
    /// newer, schedule replace-if-newer). Returns JSON:
    /// `{"found": bool, "mergeReport": {...}|null}` — `found: false` is the
    /// honest "no backup exists yet" state, never a fabricated success.
    #[uniffi::method(async_runtime = "tokio")]
    pub async fn pull_native_drive_backup(
        &self,
        today_iso: String,
        now_iso: String,
        tokens: Box<dyn FfiTokenProvider>,
    ) -> Result<String, QuizRadarFfiError> {
        let today = parse_ref_date(&today_iso)?;
        let access_token = drive_access_token(tokens.as_ref())?;
        let client = DriveBackupClient::new(access_token)?;
        let maybe_payload = client.pull().await?;
        let body = match maybe_payload {
            Some(payload) => {
                let merge_report = self.inner.merge_backup(payload, now_iso, today).await?;
                serde_json::json!({
                    "found": true,
                    "mergeReport": merge_report,
                })
            }
            None => serde_json::json!({
                "found": false,
                "mergeReport": serde_json::Value::Null,
            }),
        };
        Ok(serde_json::to_string(&body)?)
    }
}

/// Resolves the Drive token through the shell callback, honestly.
fn drive_access_token(tokens: &dyn FfiTokenProvider) -> Result<String, QuizRadarFfiError> {
    match tokens.bearer_token(FfiProviderCapability::GoogleDriveAppdata) {
        Ok(Some(token)) if !token.trim().is_empty() => Ok(token),
        Ok(_) => Err(QuizRadarFfiError::Validation {
            msg: "Not signed in to Google (no Drive backup token available) — sign in to enable cloud backup.".to_string(),
        }),
        Err(error) => Err(error),
    }
}

#[cfg(test)]
mod ffi_sync_tests {
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

    use super::*;
    use crate::plan::fixtures::assessment_on;
    use std::sync::Mutex;
    use wiremock::matchers::{method, path};
    use wiremock::{Mock, MockServer, ResponseTemplate};

    const TODAY_ISO: &str = "2026-10-23";
    const OFFSET_SECS: i32 = 0;
    const NOW_ISO: &str = "2026-10-23T09:00:00Z";
    const LOCAL_STAMP: &str = "2026-10-23 09:00";
    const FEED_FIXTURE: &str = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:CSE241 Quiz 3\nDTSTART:20261103T100000Z\nUID:q3@registrar\nEND:VEVENT\nEND:VCALENDAR\n";
    const EMPTY_CALENDAR: &str = "BEGIN:VCALENDAR\nEND:VCALENDAR\n";

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 10, 23).unwrap()
    }

    /// Records the real progress pulses the engine emits.
    #[derive(Clone, Default)]
    #[allow(clippy::type_complexity)]
    struct PulseListener(Arc<Mutex<Vec<(String, String, u32, u32)>>>);

    impl FfiSyncProgressListener for PulseListener {
        fn on_progress(&self, source: String, stage: String, found: u32, done: u32) {
            self.0.lock().unwrap().push((source, stage, found, done));
        }
    }

    /// Shell-side token stand-in: a fixed token, none, or an error.
    struct FixedFfiTokens {
        token: Option<String>,
        error: Option<String>,
    }

    impl FixedFfiTokens {
        fn with_token(token: &str) -> Box<Self> {
            Box::new(Self {
                token: Some(token.to_string()),
                error: None,
            })
        }
        fn without_token() -> Box<Self> {
            Box::new(Self {
                token: None,
                error: None,
            })
        }
        fn with_error(error: &str) -> Box<Self> {
            Box::new(Self {
                token: None,
                error: Some(error.to_string()),
            })
        }
    }

    impl FfiTokenProvider for FixedFfiTokens {
        fn bearer_token(
            &self,
            _capability: FfiProviderCapability,
        ) -> Result<Option<String>, QuizRadarFfiError> {
            if let Some(error) = &self.error {
                return Err(QuizRadarFfiError::Validation { msg: error.clone() });
            }
            Ok(self.token.clone())
        }
    }

    fn fresh_store() -> NativeStore {
        let db = crate::store::db::Db::open_in_memory().unwrap();
        NativeStore {
            inner: Store::wrap(db),
            sync_in_flight: AtomicBool::new(false),
            scan_cancelled: AtomicBool::new(false),
            scan_cancel_notify: tokio::sync::Notify::new(),
            #[cfg(feature = "lan-server")]
            lan_pair: Arc::new(crate::sync::lan_server::LanPairManager::new()),
            #[cfg(feature = "lan-server")]
            lan_last_event: Arc::new(std::sync::Mutex::new(None)),
        }
    }

    /// The store's persistence gate is https-only by policy; wiremock serves
    /// loopback http, which the FETCH layer accepts for recorded tests (the
    /// loopback exception in `sources::enforce_https`). The fixture feed
    /// therefore rides in through raw SQL, bypassing only the store gate —
    /// the fetch path itself still enforces its own scheme rules.
    fn store_with_loopback_feed(url: &str) -> NativeStore {
        let db = crate::store::db::Db::open_in_memory().unwrap();
        {
            let tx = db.transaction().unwrap();
            tx.execute(
                "INSERT INTO feeds (id, name, url, enabled, updated_at) VALUES ('feed-1', 'Registrar', ?1, 1, ?2)",
                rusqlite::params![url, NOW_ISO],
            )
            .unwrap();
            tx.commit().unwrap();
        }
        NativeStore {
            inner: Store::wrap(db),
            sync_in_flight: AtomicBool::new(false),
            scan_cancelled: AtomicBool::new(false),
            scan_cancel_notify: tokio::sync::Notify::new(),
            #[cfg(feature = "lan-server")]
            lan_pair: Arc::new(crate::sync::lan_server::LanPairManager::new()),
            #[cfg(feature = "lan-server")]
            lan_last_event: Arc::new(std::sync::Mutex::new(None)),
        }
    }

    async fn save_assessment(store: &NativeStore, item: Assessment) {
        store
            .inner
            .replace_assessments(vec![item], NOW_ISO.to_string(), today())
            .await
            .unwrap();
    }

    async fn run_default_sync(store: &NativeStore, listener: PulseListener) -> serde_json::Value {
        let report = store
            .run_native_sync(
                FfiSyncConfig::default(),
                TODAY_ISO.to_string(),
                OFFSET_SECS,
                NOW_ISO.to_string(),
                LOCAL_STAMP.to_string(),
                Box::new(listener),
                None,
                None,
                None,
            )
            .await
            .unwrap();
        serde_json::from_str(&report).unwrap()
    }

    fn dated_upcoming(id: &str) -> Assessment {
        let mut item = assessment_on(
            id,
            Some("CSE241"),
            "Quiz 1",
            NaiveDate::from_ymd_opt(2026, 11, 3),
            vec!["Loops"],
        );
        item.start_time = chrono::NaiveTime::from_hms_opt(10, 0, 0);
        item.end_time = chrono::NaiveTime::from_hms_opt(11, 30, 0);
        item
    }

    // --- run_native_sync ----------------------------------------------------

    #[tokio::test]
    async fn zero_enabled_sources_is_truthful_and_persists_nothing() {
        let store = fresh_store();
        let value = run_default_sync(&store, PulseListener::default()).await;

        assert_eq!(value["success"], true, "{value}");
        assert_eq!(value["totalNew"].as_u64(), Some(0));
        assert_eq!(value["totalUpdated"].as_u64(), Some(0));
        let per_source = value["perSource"].as_array().unwrap();
        assert_eq!(per_source.len(), 5, "{value}");
        assert!(
            per_source
                .iter()
                .all(|run| run["status"] == "skipped" && run["runId"].is_null()),
            "{per_source:?}"
        );
        assert!(value["notes"].as_array().unwrap().iter().any(|note| note
            .as_str()
            .unwrap()
            .contains("No sources are configured")
            && note.as_str().unwrap().contains("0 found")));

        // Nothing was persisted: the radar stays empty and NO stamp is
        // written (a scan in which every source was skipped fetched nothing).
        let snapshot = store.inner.load_state(today()).await.unwrap();
        assert!(snapshot.assessments.is_empty());
        assert_eq!(store.inner.get_last_gmail_sync().await.unwrap(), None);
    }

    #[tokio::test]
    async fn feeds_only_run_merges_persists_and_stamps() {
        let server = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(ResponseTemplate::new(200).set_body_string(FEED_FIXTURE))
            .mount(&server)
            .await;
        let store = store_with_loopback_feed(&format!("{}/feed.ics", server.uri()));

        let value = run_default_sync(&store, PulseListener::default()).await;

        assert_eq!(value["totalNew"].as_u64(), Some(1), "{value}");
        let feeds_run = value["perSource"]
            .as_array()
            .unwrap()
            .iter()
            .find(|run| run["name"] == "Calendar feeds")
            .unwrap_or_else(|| panic!("feeds run missing from {value}"));
        assert_eq!(feeds_run["status"], "ran");
        assert!(
            feeds_run["runId"].is_string(),
            "a ran source carries its run id"
        );

        // The merged radar is persisted through the store.
        let snapshot = store.inner.load_state(today()).await.unwrap();
        assert_eq!(snapshot.assessments.len(), 1);
        assert_eq!(snapshot.assessments[0].id, "feed-q3_registrar");
        // A real fetch happened → the stamp was written.
        assert_eq!(
            store.inner.get_last_gmail_sync().await.unwrap().as_deref(),
            Some(LOCAL_STAMP)
        );
    }

    #[tokio::test]
    async fn progress_pulses_reach_the_ffi_listener() {
        let server = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(ResponseTemplate::new(200).set_body_string(FEED_FIXTURE))
            .mount(&server)
            .await;
        let store = store_with_loopback_feed(&format!("{}/feed.ics", server.uri()));

        let listener = PulseListener::default();
        let _value = run_default_sync(&store, listener.clone()).await;

        let pulses = listener.0.lock().unwrap();
        assert!(pulses
            .iter()
            .any(|(name, stage, _, _)| name == "Calendar feeds" && stage == "fetching"));
        assert!(pulses
            .iter()
            .any(|(name, stage, found, _)| name == "Calendar feeds"
                && stage == "done"
                && *found == 1));
        // A source that was not enabled emits no pulses at all — the overlay
        // must never be told a stage the core did not really run.
        assert!(pulses
            .iter()
            .all(|(name, _, _, _)| name == "Calendar feeds"));
    }

    #[tokio::test]
    async fn a_dropped_feed_item_is_retired_and_persisted_with_the_reason() {
        let server = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(ResponseTemplate::new(200).set_body_string(FEED_FIXTURE))
            .mount(&server)
            .await;
        let store = store_with_loopback_feed(&format!("{}/feed.ics", server.uri()));

        let first = run_default_sync(&store, PulseListener::default()).await;
        assert_eq!(first["totalNew"].as_u64(), Some(1), "{first}");

        // The feed stops carrying the announcement entirely.
        server.reset().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(ResponseTemplate::new(200).set_body_string(EMPTY_CALENDAR))
            .mount(&server)
            .await;

        let second = run_default_sync(&store, PulseListener::default()).await;
        assert_eq!(second["totalNew"].as_u64(), Some(0), "{second}");
        assert!(second["notes"]
            .as_array()
            .unwrap()
            .iter()
            .any(|note| note.as_str().unwrap().contains("retired")));

        // The retirement is PERSISTED, not just reported.
        let snapshot = store.inner.load_state(today()).await.unwrap();
        assert_eq!(snapshot.assessments.len(), 1, "retired, not deleted");
        assert!(snapshot.assessments[0].retired_source_run.is_some());
        assert!(!snapshot.assessments[0].is_upcoming);
        assert!(snapshot.assessments[0]
            .warnings
            .iter()
            .any(|warning| warning.contains("did not report this announcement again")));
    }

    // --- push_native_gcal ---------------------------------------------------

    #[tokio::test]
    async fn push_native_gcal_creates_persists_the_map_and_stamps() {
        let server = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/calendars/primary/events"))
            .respond_with(
                ResponseTemplate::new(200).set_body_json(serde_json::json!({ "id": "evt-1" })),
            )
            .expect(1)
            .mount(&server)
            .await;
        Mock::given(method("PUT"))
            .and(path("/calendars/primary/events/evt-1"))
            .respond_with(
                ResponseTemplate::new(200).set_body_json(serde_json::json!({ "id": "evt-1" })),
            )
            .mount(&server)
            .await;
        let store = fresh_store();
        save_assessment(&store, dated_upcoming("gmail-1")).await;

        let first = store
            .push_native_gcal(
                TODAY_ISO.to_string(),
                OFFSET_SECS,
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::with_token("tok"),
                Some(server.uri()),
            )
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&first).unwrap();
        assert_eq!(value["success"], true, "{value}");
        assert_eq!(value["created"].as_u64(), Some(1));
        assert_eq!(value["syncedMap"]["gmail-1"], "evt-1");
        assert_eq!(
            store
                .inner
                .synced_gcal_map()
                .await
                .unwrap()
                .get("gmail-1")
                .map(String::as_str),
            Some("evt-1"),
            "the idempotency map is persisted"
        );
        assert_eq!(
            store.inner.get_last_gcal_sync().await.unwrap().as_deref(),
            Some(LOCAL_STAMP)
        );

        // The second run must UPDATE via the persisted map, never re-create —
        // the v4 duplicate-events bug.
        let second = store
            .push_native_gcal(
                TODAY_ISO.to_string(),
                OFFSET_SECS,
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::with_token("tok"),
                Some(server.uri()),
            )
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&second).unwrap();
        assert_eq!(value["created"].as_u64(), Some(0), "{value}");
        assert_eq!(value["updated"].as_u64(), Some(1));
        server.verify().await;
    }

    #[tokio::test]
    async fn push_native_gcal_scope_refusal_marks_nothing() {
        let server = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/calendars/primary/events"))
            .respond_with(ResponseTemplate::new(403))
            .mount(&server)
            .await;
        let store = fresh_store();
        save_assessment(&store, dated_upcoming("gmail-1")).await;

        let report = store
            .push_native_gcal(
                TODAY_ISO.to_string(),
                OFFSET_SECS,
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::with_token("tok"),
                Some(server.uri()),
            )
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&report).unwrap();
        assert_eq!(value["success"], false, "{value}");
        assert_eq!(value["needsScope"], true);
        assert_eq!(value["failedIds"], serde_json::json!(["gmail-1"]));
        assert!(value["message"]
            .as_str()
            .unwrap()
            .contains("reconnect your Google account"));

        // A refused push persists nothing: no map, no stamp.
        assert!(store.inner.synced_gcal_map().await.unwrap().is_empty());
        assert_eq!(store.inner.get_last_gcal_sync().await.unwrap(), None);
    }

    #[tokio::test]
    async fn push_native_gcal_undated_only_is_an_honest_zero() {
        let store = fresh_store();
        save_assessment(
            &store,
            assessment_on("gmail-2", None, "Draft", None, vec![]),
        )
        .await;

        let report = store
            .push_native_gcal(
                TODAY_ISO.to_string(),
                OFFSET_SECS,
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::with_token("tok"),
                None,
            )
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&report).unwrap();
        assert_eq!(value["success"], true, "{value}");
        assert_eq!(value["totalPushable"].as_u64(), Some(0));
        assert_eq!(value["skippedUndated"].as_u64(), Some(1));
        assert!(value["message"]
            .as_str()
            .unwrap()
            .contains("no confirmed date"));
        assert!(store.inner.synced_gcal_map().await.unwrap().is_empty());
        assert_eq!(store.inner.get_last_gcal_sync().await.unwrap(), None);
    }

    // --- drive backup -------------------------------------------------------

    #[tokio::test]
    async fn drive_push_without_a_token_fails_loudly_and_stamps_nothing() {
        let store = fresh_store();
        let error = store
            .push_native_drive_backup(
                "quizradar-android".to_string(),
                NOW_ISO.to_string(),
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::without_token(),
            )
            .await
            .unwrap_err();
        assert!(error.to_string().contains("sign in"), "{error}");
        assert_eq!(store.inner.get_last_backup_push().await.unwrap(), None);
    }

    #[tokio::test]
    async fn drive_token_errors_surface_honestly() {
        let store = fresh_store();
        let error = store
            .push_native_drive_backup(
                "quizradar-android".to_string(),
                NOW_ISO.to_string(),
                LOCAL_STAMP.to_string(),
                FixedFfiTokens::with_error("refresh rejected"),
            )
            .await
            .unwrap_err();
        assert!(error.to_string().contains("refresh rejected"), "{error}");
        assert_eq!(store.inner.get_last_backup_push().await.unwrap(), None);
    }

    #[tokio::test]
    async fn drive_pull_without_a_token_fails_loudly() {
        let store = fresh_store();
        let error = store
            .pull_native_drive_backup(
                TODAY_ISO.to_string(),
                NOW_ISO.to_string(),
                FixedFfiTokens::without_token(),
            )
            .await
            .unwrap_err();
        assert!(error.to_string().contains("sign in"), "{error}");
        // The radar was not touched.
        let snapshot = store.inner.load_state(today()).await.unwrap();
        assert!(snapshot.assessments.is_empty());
    }

    // --- A07: consent-gated AI paths ---------------------------------------

    /// A minimal assessment JSON that exercises the practice-quiz payload.
    fn practice_assessment_json() -> String {
        serde_json::json!({
            "id": "gmail-1",
            "title": "Quiz 1",
            "source": "Gmail",
            "assessment_type": "Class Quiz",
            "date_iso": "2026-11-03",
            "topics": ["Loops", "Arrays"],
        })
        .to_string()
    }

    #[tokio::test]
    async fn practice_quiz_with_consent_off_makes_no_ai_request_and_labels_the_fallback() {
        let store = fresh_store();
        // Consent OFF, but the shell still holds a saved key. Zero provider
        // construction means zero requests — the key cannot send anything.
        let quiz = store
            .generate_practice_quiz(practice_assessment_json(), Some("k-test".to_string()))
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&quiz).unwrap();
        assert_eq!(value["generated_by_ai"], false, "{value}");
        assert_eq!(value["authored_locally"], true);
        assert!(
            value["fallback_reason"]
                .as_str()
                .unwrap_or_default()
                .contains("turned off"),
            "{value}"
        );
        // The quiz is real: the on-device authoring produced questions.
        assert!(
            !value["questions"].as_array().unwrap().is_empty(),
            "{value}"
        );
    }

    #[tokio::test]
    async fn practice_quiz_with_consent_on_but_no_key_labels_the_missing_key() {
        let store = fresh_store();
        store
            .inner
            .set_config_bool("gemini_enabled".to_string(), true)
            .await
            .unwrap();
        let quiz = store
            .generate_practice_quiz(practice_assessment_json(), None)
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&quiz).unwrap();
        assert_eq!(value["authored_locally"], true, "{value}");
        assert!(
            value["fallback_reason"]
                .as_str()
                .unwrap_or_default()
                .contains("key"),
            "{value}"
        );
    }

    #[tokio::test]
    async fn optimize_study_plan_with_consent_off_is_deterministic_and_labeled() {
        let store = fresh_store();
        save_assessment(&store, dated_upcoming("gmail-1")).await;
        let plan = store
            .optimize_study_plan(TODAY_ISO.to_string(), Some("k-test".to_string()))
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&plan).unwrap();
        assert_eq!(value["source"], "deterministic", "{value}");
        assert!(
            value["note"]
                .as_str()
                .unwrap_or_default()
                .contains("turned off"),
            "{value}"
        );
        // Real planner output against the real radar — never fabricated.
        assert!(value["tasks"].is_object());
    }

    #[tokio::test]
    async fn optimize_study_plan_with_consent_on_but_no_key_names_the_gap() {
        let store = fresh_store();
        store
            .inner
            .set_config_bool("gemini_enabled".to_string(), true)
            .await
            .unwrap();
        let plan = store
            .optimize_study_plan(TODAY_ISO.to_string(), None)
            .await
            .unwrap();
        let value: serde_json::Value = serde_json::from_str(&plan).unwrap();
        assert_eq!(value["source"], "deterministic", "{value}");
        assert!(
            value["note"].as_str().unwrap_or_default().contains("key"),
            "{value}"
        );
    }

    #[tokio::test]
    async fn cancelled_scan_persists_nothing_and_reports_cancelled() {
        let server = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(
                ResponseTemplate::new(200)
                    .set_body_string(FEED_FIXTURE)
                    .set_delay(std::time::Duration::from_secs(30)),
            )
            .mount(&server)
            .await;
        let store = Arc::new(store_with_loopback_feed(&format!(
            "{}/feed.ics",
            server.uri()
        )));

        let runner = Arc::clone(&store);
        let listener = PulseListener::default();
        let scan = tokio::spawn(async move {
            runner
                .run_native_sync(
                    FfiSyncConfig::default(),
                    TODAY_ISO.to_string(),
                    OFFSET_SECS,
                    NOW_ISO.to_string(),
                    LOCAL_STAMP.to_string(),
                    Box::new(listener),
                    None,
                    None,
                    None,
                )
                .await
                .unwrap()
        });
        tokio::time::sleep(std::time::Duration::from_millis(200)).await;
        store.cancel_native_sync();

        let report: serde_json::Value = serde_json::from_str(&scan.await.unwrap()).unwrap();
        assert_eq!(report["cancelled"], true, "{report}");
        assert_eq!(report["success"], false);

        // Nothing was persisted: the radar is empty, the email cache is
        // empty and the 'Last synced' stamp was never written.
        let snapshot = store.inner.load_state(today()).await.unwrap();
        assert!(snapshot.assessments.is_empty(), "{report}");
        assert!(store.inner.load_cached_emails().await.unwrap().is_empty());
        assert_eq!(store.inner.get_last_gmail_sync().await.unwrap(), None);
        // A cancel that lands before any persist leaves the single-flight
        // gate free (the guard drops with the aborted future).
        assert!(!store
            .sync_in_flight
            .load(std::sync::atomic::Ordering::Acquire));
    }

    #[tokio::test]
    async fn cancel_requested_before_a_run_does_not_cancel_that_run() {
        // The flag is only read by the single-flight owner: a cancel pressed
        // while nothing ran must not poison the NEXT scan.
        let server = MockServer::start().await;
        Mock::given(method("GET"))
            .and(path("/feed.ics"))
            .respond_with(ResponseTemplate::new(200).set_body_string(FEED_FIXTURE))
            .mount(&server)
            .await;
        let store = store_with_loopback_feed(&format!("{}/feed.ics", server.uri()));
        store.cancel_native_sync();

        let value = run_default_sync(&store, PulseListener::default()).await;
        assert_ne!(value["cancelled"], true, "{value}");
        assert_eq!(value["success"], true, "{value}");
        assert_eq!(value["totalNew"].as_u64(), Some(1), "{value}");
    }

    #[tokio::test]
    async fn exchange_oauth_code_explains_google_http_error_body() {
        let server = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/token"))
            .respond_with(
                ResponseTemplate::new(400)
                    .set_body_json(serde_json::json!({ "error": "redirect_uri_mismatch" })),
            )
            .mount(&server)
            .await;

        let endpoint = format!("{}/token", server.uri());
        let err = tokio::task::spawn_blocking(move || {
            exchange_oauth_code(
                "google".to_string(),
                "client-id-1".to_string(),
                "auth-code-1".to_string(),
                "com.quizradar.app:/oauth/google".to_string(),
                "verifier-1234567890123456789012345678901234567890".to_string(),
                Some(endpoint),
            )
        })
        .await
        .unwrap()
        .unwrap_err();

        let msg = err.to_string();
        assert!(msg.contains("HTTP 400"), "{msg}");
        assert!(
            msg.to_lowercase().contains("redirect"),
            "explained provider body must surface instead of bare status code: {msg}"
        );
    }

    #[tokio::test]
    async fn exchange_oauth_code_handles_google_success_microsoft_errors_and_guards() {
        let server = MockServer::start().await;
        Mock::given(method("POST"))
            .and(path("/token"))
            .respond_with(ResponseTemplate::new(200).set_body_json(serde_json::json!({
                "access_token": "tok-live-1",
                "refresh_token": "ref-live-1",
                "expires_in": 3600
            })))
            .mount(&server)
            .await;

        let ok_endpoint = format!("{}/token", server.uri());
        let ok_json = tokio::task::spawn_blocking(move || {
            exchange_oauth_code(
                "google".to_string(),
                "client-id-1".to_string(),
                "auth-code-ok".to_string(),
                "com.quizradar.app:/oauth/google".to_string(),
                "verifier-1234567890123456789012345678901234567890".to_string(),
                Some(ok_endpoint),
            )
        })
        .await
        .unwrap()
        .unwrap();
        let parsed: OAuthTokensPayload = serde_json::from_str(&ok_json).unwrap();
        assert_eq!(parsed.access_token, "tok-live-1");
        assert_eq!(parsed.refresh_token.as_deref(), Some("ref-live-1"));
        assert_eq!(parsed.expires_in, Some(3600));

        // Unsupported provider and untrusted endpoint override fail before network.
        assert!(exchange_oauth_code(
            "github".to_string(),
            "cid".to_string(),
            "code".to_string(),
            "com.quizradar.app:/oauth/github".to_string(),
            "verifier".to_string(),
            None,
        )
        .is_err());
        assert!(exchange_oauth_code(
            "google".to_string(),
            "cid".to_string(),
            "code".to_string(),
            "com.quizradar.app:/oauth/google".to_string(),
            "verifier".to_string(),
            Some("https://evil.example.com/token".to_string()),
        )
        .is_err());

        // Microsoft error response surfaces provider explanation.
        server.reset().await;
        Mock::given(method("POST"))
            .and(path("/ms-token"))
            .respond_with(
                ResponseTemplate::new(400)
                    .set_body_json(serde_json::json!({ "error": "invalid_grant" })),
            )
            .mount(&server)
            .await;
        let ms_endpoint = format!("{}/ms-token", server.uri());
        let ms_err = tokio::task::spawn_blocking(move || {
            exchange_oauth_code(
                "microsoft".to_string(),
                "ms-cid".to_string(),
                "bad-code".to_string(),
                "com.quizradar.app://oauth/microsoft".to_string(),
                "verifier-1234567890123456789012345678901234567890".to_string(),
                Some(ms_endpoint),
            )
        })
        .await
        .unwrap()
        .unwrap_err()
        .to_string();
        assert!(ms_err.contains("HTTP 400"), "{ms_err}");

        // 200 payload missing access_token fails loudly.
        server.reset().await;
        Mock::given(method("POST"))
            .and(path("/empty-token"))
            .respond_with(ResponseTemplate::new(200).set_body_json(serde_json::json!({})))
            .mount(&server)
            .await;
        let empty_endpoint = format!("{}/empty-token", server.uri());
        let missing_err = tokio::task::spawn_blocking(move || {
            exchange_oauth_code(
                "google".to_string(),
                "cid".to_string(),
                "code".to_string(),
                "com.quizradar.app:/oauth/google".to_string(),
                "verifier-1234567890123456789012345678901234567890".to_string(),
                Some(empty_endpoint),
            )
        })
        .await
        .unwrap()
        .unwrap_err()
        .to_string();
        assert!(missing_err.contains("access_token"), "{missing_err}");
    }

    #[test]
    fn oauth_url_builders_return_pkce_state_and_scopes() {
        let g_raw = build_google_auth_url(
            "cid-google".to_string(),
            "com.quizradar.app:/oauth/google".to_string(),
        )
        .unwrap();
        let g: OAuthUrlPayload = serde_json::from_str(&g_raw).unwrap();
        assert!(g.url.contains("cid-google"), "{}", g.url);
        assert!(!g.verifier.is_empty());
        assert!(!g.state.is_empty());

        let m_raw = build_microsoft_auth_url(
            "cid-ms".to_string(),
            "com.quizradar.app://oauth/microsoft".to_string(),
        )
        .unwrap();
        let m: OAuthUrlPayload = serde_json::from_str(&m_raw).unwrap();
        assert!(m.url.contains("cid-ms"), "{}", m.url);
        assert!(!m.verifier.is_empty());
        assert!(!m.state.is_empty());
    }

    #[test]
    fn top_level_pure_ffi_helpers_round_trip() {
        assert_eq!(core_version(), CORE_VERSION);
        assert_eq!(
            notification_id_for("gmail-1".to_string(), "1d".to_string()),
            notification_id_for("gmail-1".to_string(), "1d".to_string())
        );
        let tkey = topic_key("gmail-1".to_string(), "Loops".to_string());
        assert!(tkey.starts_with("gmail-1::"), "{tkey}");
        assert!(!get_week_parity(TODAY_ISO.to_string()).unwrap().is_empty());

        let course = Course {
            id: "CSE241".to_string(),
            name: "Data Structures".to_string(),
            color: "#1a73e8".to_string(),
            bg: None,
            border: None,
            credits: Some(3.0),
            max_absences: Some(4),
            aliases: Vec::new(),
        };
        let schedule = ScheduleData {
            semester: Some("Fall 2026".to_string()),
            academic_week_start: Some("Sunday".to_string()),
            courses: vec![course],
            slots: vec![ScheduleSlot {
                id: "slot-1".to_string(),
                day: "Mon".to_string(),
                day_index: 1,
                course_id: "CSE241".to_string(),
                course_name: "Data Structures".to_string(),
                slot_type: "Lecture".to_string(),
                group: None,
                room: None,
                start_time: chrono::NaiveTime::from_hms_opt(10, 0, 0).unwrap(),
                end_time: chrono::NaiveTime::from_hms_opt(11, 30, 0).unwrap(),
                display_time: "10:00–11:30".to_string(),
                has_quiz: false,
                quiz_title: None,
                week_parity: None,
            }],
        };
        let schedule_json = serde_json::to_string(&schedule).unwrap();
        let courses_json = serde_json::to_string(&schedule.courses).unwrap();

        let email = CachedEmail {
            id: "msg-1".to_string(),
            subject: "CSE241 Quiz 1 tomorrow".to_string(),
            from: "prof@uni.edu".to_string(),
            date: "Thu, 22 Oct 2026 09:00:00 +0000".to_string(),
            snippet: None,
            body: "Class Quiz 1 on Loops tomorrow.".to_string(),
            body_truncated: false,
            internal_date_ms: None,
            history_id: None,
        };
        let parsed_email = parse_email(
            serde_json::to_string(&email).unwrap(),
            schedule_json.clone(),
            TODAY_ISO.to_string(),
        )
        .unwrap();
        assert!(!parsed_email.is_empty());

        let parsed_ics = parse_ics(
            FEED_FIXTURE.to_string(),
            schedule_json.clone(),
            TODAY_ISO.to_string(),
            OFFSET_SECS,
        )
        .unwrap();
        assert!(parsed_ics.contains("Quiz 3"), "{parsed_ics}");

        let item = dated_upcoming("gmail-1");
        let undated = assessment_on("gmail-2", Some("CSE241"), "TBD Quiz", None, vec![]);
        let assessments_json = serde_json::to_string(&vec![item.clone()]).unwrap();
        let topics_json = "{}";
        let events_json = "[]";
        let grades_json = serde_json::to_string(&serde_json::json!({
            "gmail-1": { "achieved_score": 18.0, "max_score": 20.0, "weightage_percent": 15.0 }
        }))
        .unwrap();

        assert!(
            !radar_order_list(assessments_json.clone(), TODAY_ISO.to_string())
                .unwrap()
                .is_empty()
        );
        assert!(!derive_dashboard_summary(
            assessments_json.clone(),
            topics_json.to_string(),
            events_json.to_string(),
            TODAY_ISO.to_string(),
        )
        .unwrap()
        .is_empty());
        let tasks_json = derive_study_tasks(
            assessments_json.clone(),
            topics_json.to_string(),
            TODAY_ISO.to_string(),
            "eng".to_string(),
        )
        .unwrap();
        assert!(!tasks_json.is_empty());
        assert!(!calculate_gpa(
            courses_json,
            assessments_json.clone(),
            grades_json.clone(),
            "4.0".to_string(),
        )
        .unwrap()
        .is_empty());
        assert!(!calculate_grade_target(
            "CSE241".to_string(),
            assessments_json.clone(),
            grades_json,
            "4.0".to_string(),
            "A".to_string(),
        )
        .unwrap()
        .is_empty());
        let tasks_payload: crate::plan::tasks::StudyTasksPayload =
            serde_json::from_str(&tasks_json).unwrap();
        let flat_tasks: Vec<crate::plan::tasks::DailyStudyTask> = tasks_payload
            .days
            .into_iter()
            .flat_map(|day| day.tasks)
            .collect();
        let flat_tasks_json = serde_json::to_string(&flat_tasks).unwrap();
        assert!(!calculate_study_cushion(
            schedule_json.clone(),
            events_json.to_string(),
            assessments_json.clone(),
            flat_tasks_json,
            TODAY_ISO.to_string(),
            Some(15.0),
        )
        .unwrap()
        .is_empty());
        assert!(
            !detect_schedule_conflicts(assessments_json.clone(), events_json.to_string())
                .unwrap()
                .is_empty()
        );

        let blocks = generate_study_blocks_for_exam(
            serde_json::to_string(&item).unwrap(),
            schedule_json.clone(),
            events_json.to_string(),
            TODAY_ISO.to_string(),
        )
        .unwrap();
        assert!(blocks.contains("Study: Quiz 1"), "{blocks}");
        assert_eq!(
            generate_study_blocks_for_exam(
                serde_json::to_string(&undated).unwrap(),
                schedule_json,
                events_json.to_string(),
                TODAY_ISO.to_string(),
            )
            .unwrap(),
            "[]"
        );

        let ics_single =
            export_ics_calendar(assessments_json.clone(), Some("gmail-1".to_string())).unwrap();
        assert!(ics_single.contains("BEGIN:VCALENDAR"), "{ics_single}");
        assert!(export_ics_calendar(assessments_json.clone(), None)
            .unwrap()
            .contains("BEGIN:VCALENDAR"));
        assert!(
            export_ics_calendar(assessments_json.clone(), Some("missing".to_string())).is_err()
        );

        let mcq = generate_practice_mcq(serde_json::to_string(&item).unwrap()).unwrap();
        assert!(mcq.contains("questions"), "{mcq}");
        let merged = merge_sync_assessments("[]".to_string(), assessments_json).unwrap();
        assert!(merged.contains("\"added\":1"), "{merged}");
    }

    #[tokio::test]
    async fn native_store_crud_and_config_round_trip() {
        let store = fresh_store();
        assert!(!store
            .get_state(TODAY_ISO.to_string())
            .await
            .unwrap()
            .is_empty());

        store
            .set_config_string("user_email".to_string(), Some("ada@uni.edu".to_string()))
            .await
            .unwrap();
        assert_eq!(
            store
                .get_config_string("user_email".to_string())
                .await
                .unwrap()
                .as_deref(),
            Some("ada@uni.edu")
        );
        store
            .set_config_bool("gemini_enabled".to_string(), true)
            .await
            .unwrap();
        assert!(store
            .get_config_bool("gemini_enabled".to_string(), false)
            .await
            .unwrap());

        let course_json = serde_json::json!({
            "id": "CSE241",
            "name": "Data Structures",
            "color": "#1a73e8"
        })
        .to_string();
        let after_course = store
            .upsert_course(
                course_json,
                "[]".to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();
        assert!(after_course.contains("CSE241"), "{after_course}");

        let item = dated_upcoming("manual-1");
        let after_add = store
            .upsert_assessment(
                serde_json::to_string(&item).unwrap(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();
        assert!(after_add.contains("manual-1"), "{after_add}");

        let tkey = topic_key("manual-1".to_string(), "Loops".to_string());
        let _ = store
            .toggle_topic(tkey, true, NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        let _ = store
            .update_grade(
                "manual-1".to_string(),
                Some(19.0),
                Some(20.0),
                Some(10.0),
                false,
                false,
                false,
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();

        let event_json = serde_json::json!({
            "id": "evt-1",
            "title": "Lab Review",
            "date": "2026-11-02",
            "start_time": "12:00",
            "end_time": "13:00"
        })
        .to_string();
        let _ = store
            .upsert_custom_event(event_json, NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        let _ = store
            .delete_custom_event(
                "evt-1".to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();

        let feed_json = serde_json::json!({
            "id": "feed-1",
            "name": "Registrar",
            "url": "https://registrar.example.edu/cal.ics",
            "enabled": true
        })
        .to_string();
        let _ = store
            .save_feed(feed_json, NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        let _ = store
            .delete_feed(
                "feed-1".to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();

        let backup = store
            .export_backup(NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        let import_report = store
            .import_backup(backup, NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        assert!(!import_report.is_empty());

        let _ = store
            .delete_assessment(
                "manual-1".to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();
        let _ = store
            .delete_course(
                "CSE241".to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();
        let _ = store
            .replace_assessments("[]".to_string(), NOW_ISO.to_string(), TODAY_ISO.to_string())
            .await
            .unwrap();
        store.reset_all().await.unwrap();
    }

    #[tokio::test]
    async fn extraction_cache_persistence_reuses_unchanged_schedule_and_invalidates_on_edit() {
        let store = fresh_store();
        let email = crate::types::CachedEmail {
            id: "gmail-cache-1".to_string(),
            subject: "CSE241 Quiz 2".to_string(),
            from: "Dr. Ada <ada@univ.edu>".to_string(),
            date: "Sat, 17 Oct 2026 09:00:00 +0000".to_string(),
            snippet: None,
            body: "Quiz 2 next week during lecture.".to_string(),
            body_truncated: false,
            internal_date_ms: None,
            history_id: None,
        };
        let base_schedule = crate::types::ScheduleData {
            semester: Some("Fall 2026".to_string()),
            academic_week_start: None,
            courses: vec![crate::types::Course {
                id: "CSE241".to_string(),
                name: "OOP".to_string(),
                color: "#4285f4".to_string(),
                bg: None,
                border: None,
                credits: None,
                max_absences: None,
                aliases: Vec::new(),
            }],
            slots: vec![crate::types::ScheduleSlot {
                id: "s1".to_string(),
                day: "Sun".to_string(),
                day_index: 0,
                course_id: "CSE241".to_string(),
                course_name: String::new(),
                slot_type: "Lecture".to_string(),
                group: Some("Sec 1".to_string()),
                room: Some("Lab A".to_string()),
                start_time: chrono::NaiveTime::from_hms_opt(9, 0, 0).unwrap(),
                end_time: chrono::NaiveTime::from_hms_opt(10, 0, 0).unwrap(),
                display_time: String::new(),
                has_quiz: false,
                quiz_title: None,
                week_parity: None,
            }],
        };

        let key_before = crate::sources::sync::compute_extraction_cache_key(&email, &base_schedule);
        let extraction = crate::ai::tasks::ExtractedAssessment {
            is_assessment: true,
            course_id: Some("CSE241".to_string()),
            course_name: Some("OOP".to_string()),
            title: Some("Quiz 2: CSE241".to_string()),
            assessment_type: Some(crate::types::AssessmentType::ClassQuiz),
            date: chrono::NaiveDate::from_ymd_opt(2026, 10, 25),
            start_time: Some(chrono::NaiveTime::from_hms_opt(9, 0, 0).unwrap()),
            end_time: Some(chrono::NaiveTime::from_hms_opt(10, 0, 0).unwrap()),
            room: Some("Lab A".to_string()),
            group: Some("Sec 1".to_string()),
            instructor: Some("Dr. Ada".to_string()),
            topics: vec!["Polymorphism".to_string()],
            warnings: vec![],
            ai_inference_note: Some("Estimated: next week snapped to Lecture".to_string()),
            ai_study_plan: Some("Review polymorphism.".to_string()),
            estimated_study_hours: Some(2.5),
        };
        store
            .inner
            .save_email_ai_extraction(
                &key_before,
                &email.id,
                &extraction,
                crate::ai::provider::AiModel::FlashLite.model_id(),
                NOW_ISO.to_string(),
            )
            .await
            .unwrap();

        let hit = store
            .inner
            .get_email_ai_extraction(&key_before)
            .await
            .unwrap();
        assert_eq!(
            hit.as_ref().and_then(|e| e.title.as_deref()),
            Some("Quiz 2: CSE241")
        );

        let mut edited_schedule = base_schedule.clone();
        edited_schedule.slots[0].room = Some("Hall 9".to_string());
        let key_after =
            crate::sources::sync::compute_extraction_cache_key(&email, &edited_schedule);
        assert_ne!(key_before, key_after);
        let miss = store
            .inner
            .get_email_ai_extraction(&key_after)
            .await
            .unwrap();
        assert_eq!(miss, None);
    }

    #[cfg(feature = "sync")]
    #[tokio::test]
    async fn ffi_course_pack_round_trip_and_syllabus_consent_gate() {
        let store = fresh_store();
        // Consent gate refuses syllabus extraction when gemini_enabled is false
        let err = store
            .extract_syllabus_from_document(
                "JVBERi0xLjQ=".to_string(),
                "application/pdf".to_string(),
                "fake-key".to_string(),
            )
            .await
            .unwrap_err();
        assert!(err.to_string().contains("turned off in Settings"));

        let schedule_json = serde_json::json!({
            "semester": "Fall 2026",
            "courses": [{
                "id": "ECE210",
                "name": "Digital Systems",
                "color": "#1a73e8",
                "credits": 3.0,
                "aliases": ["ECE 210"]
            }],
            "slots": [{
                "id": "slot-1",
                "day": "Mon",
                "day_index": 1,
                "course_id": "ECE210",
                "course_name": "Digital Systems",
                "type": "Lecture",
                "start_time": "10:00",
                "end_time": "11:30",
                "display_time": "10:00–11:30"
            }]
        })
        .to_string();

        let assessments_json = serde_json::json!([
            {
                "id": "syllabus-1",
                "course_id": "ECE210",
                "title": "Midterm Exam",
                "assessment_type": "Midterm Exam",
                "date_iso": "2026-11-05",
                "weightage_percent": 30.0,
                "achieved_score": 95.0,
                "max_score": 100.0,
                "topics": ["Boolean Algebra"],
                "warnings": [],
                "source": "Syllabus"
            }
        ])
        .to_string();

        let exported_json =
            encode_course_pack("ECE210".to_string(), schedule_json, assessments_json, None)
                .unwrap();
        let exported: serde_json::Value = serde_json::from_str(&exported_json).unwrap();
        let web_url = exported["links"]["web_url"].as_str().unwrap().to_string();
        assert!(web_url.contains("#course="));
        assert!(!exported_json.contains("95.0"));

        let decoded_json = decode_course_pack_link(web_url).unwrap();
        let domain_json = course_pack_to_domain_json(decoded_json, TODAY_ISO.to_string()).unwrap();
        let domain: serde_json::Value = serde_json::from_str(&domain_json).unwrap();

        let applied_json = store
            .apply_course_bundle(
                domain["schedule"].to_string(),
                domain["assessments"].to_string(),
                NOW_ISO.to_string(),
                TODAY_ISO.to_string(),
            )
            .await
            .unwrap();
        let applied: serde_json::Value = serde_json::from_str(&applied_json).unwrap();
        assert_eq!(applied["report"]["coursesAdded"], 1);
        assert_eq!(applied["report"]["slotsAdded"], 1);
        assert_eq!(applied["report"]["assessmentsAdded"], 1);
    }

    #[tokio::test]
    async fn ffi_trial_ai_relay_opt_in_and_consent_gate() {
        use wiremock::matchers::{header, header_exists, method, path};
        use wiremock::{Mock, MockServer, ResponseTemplate};

        let store = fresh_store();
        let server = MockServer::start().await;

        let extracted_json = serde_json::json!({
            "semester": "Fall 2026",
            "courses": [{ "id": "PHY101", "name": "Mechanics", "credits": 4.0, "aliases": [], "color": "#1a73e8" }],
            "slots": [],
            "assessments": [{
                "course_id": "PHY101",
                "title": "Midterm 1",
                "assessment_type": "Midterm Exam",
                "date_iso": "2026-11-12",
                "start_time": null,
                "end_time": null,
                "room": null,
                "instructor": null,
                "weightage_percent": 25.0,
                "topics": ["Kinematics"],
                "warnings": [],
                "ai_inference_note": "Syllabus"
            }]
        })
        .to_string();

        Mock::given(method("POST"))
            .and(path("/v1beta/models/gemini-3.8-flash:generateContent"))
            .and(header_exists("x-quizradar-install-id"))
            .and(header("x-quizradar-client", "android"))
            .respond_with(
                ResponseTemplate::new(200)
                    .insert_header("X-QuizRadar-Trial-Limit", "10")
                    .insert_header("X-QuizRadar-Trial-Remaining", "9")
                    .insert_header("X-QuizRadar-Trial-Reset", "2026-11-22T00:00:00.000Z")
                    .set_body_json(serde_json::json!({
                        "candidates": [{
                            "content": { "parts": [{ "text": extracted_json }] },
                            "finishReason": "STOP"
                        }]
                    })),
            )
            .expect(1)
            .mount(&server)
            .await;

        store
            .set_config_string("ai_trial_relay_url".to_string(), Some(server.uri()))
            .await
            .unwrap();

        // 1. Consent OFF refuses even if ai_trial_enabled is true (0 HTTP hits).
        store
            .set_config_bool("ai_trial_enabled".to_string(), true)
            .await
            .unwrap();
        let blocked = store
            .extract_syllabus_from_document(
                "JVBERi0xLjQ=".to_string(),
                "application/pdf".to_string(),
                "".to_string(),
            )
            .await
            .unwrap_err();
        assert!(blocked.to_string().contains("turned off in Settings"));

        // 2. Consent ON + ai_trial_enabled false keeps missing-key refusal.
        store
            .set_config_bool("gemini_enabled".to_string(), true)
            .await
            .unwrap();
        store
            .set_config_bool("ai_trial_enabled".to_string(), false)
            .await
            .unwrap();
        let no_key = store
            .extract_syllabus_from_document(
                "JVBERi0xLjQ=".to_string(),
                "application/pdf".to_string(),
                "".to_string(),
            )
            .await
            .unwrap_err();
        assert!(no_key.to_string().to_lowercase().contains("key"));

        // 3. Opt-in ON routes through Trial Relay with zero key and persists quota.
        store
            .set_config_bool("ai_trial_enabled".to_string(), true)
            .await
            .unwrap();
        let ok_raw = store
            .extract_syllabus_from_document(
                "JVBERi0xLjQ=".to_string(),
                "application/pdf".to_string(),
                "".to_string(),
            )
            .await
            .unwrap();
        let ok: serde_json::Value = serde_json::from_str(&ok_raw).unwrap();
        assert_eq!(ok["schedule"]["courses"][0]["id"], "PHY101");

        let quota_raw = store.get_trial_ai_quota_json().await.unwrap();
        let quota: serde_json::Value = serde_json::from_str(&quota_raw).unwrap();
        assert_eq!(quota["limit"], 10);
        assert_eq!(quota["remaining"], 9);
        server.verify().await;
    }

    #[tokio::test]
    async fn list_unlinked_course_codes_ffi_returns_json_array() {
        let store = fresh_store();
        let ref_iso = "2026-11-20";
        store
            .upsert_course(
                r##"{"id":"CSE241","name":"Data Structures","color":"#1a73e8"}"##.to_string(),
                "[]".to_string(),
                "2026-11-20T00:00:00Z".to_string(),
                ref_iso.to_string(),
            )
            .await
            .unwrap();
        store
            .upsert_assessment(
                r#"{"id":"a-1","title":"Quiz 1","course_id":"CSE354","assessment_type":"Class Quiz","source":"Gmail"}"#.to_string(),
                "2026-11-20T01:00:00Z".to_string(),
                ref_iso.to_string(),
            )
            .await
            .unwrap();

        let raw = store.list_unlinked_course_codes().await.unwrap();
        let parsed: Vec<String> = serde_json::from_str(&raw).unwrap();
        assert_eq!(parsed, vec!["CSE354".to_string()]);
    }

    #[test]
    fn compress_and_decompress_sync_payload_round_trip() {
        let valid_json = r#"{"schema_version":1,"client_device_id":"test","updated_at":"2026-12-03T10:00:00Z","schedule":{"semester":null,"courses":[],"slots":[]},"assessments":[],"completed_topics":{},"grades":{},"custom_events":[],"feeds":[]}"#;
        let compressed = compress_sync_payload(valid_json.to_string()).unwrap();
        let restored = decompress_sync_payload(compressed).unwrap();
        let parsed: serde_json::Value = serde_json::from_str(&restored).unwrap();
        assert_eq!(parsed["client_device_id"], "test");

        assert!(compress_sync_payload("{not-a-backup}".to_string()).is_err());
        assert!(decompress_sync_payload(vec![1, 2, 3, 4]).is_err());
    }

    #[tokio::test]
    async fn native_store_lan_pair_session_hosts_merges_and_emits_event() {
        let host = fresh_store();
        let raw_info = host
            .start_lan_pair_session(Some("127.0.0.1".to_string()))
            .await
            .unwrap();
        let info: crate::sync::lan_server::LanPairSessionInfo =
            serde_json::from_str(&raw_info).unwrap();
        assert_eq!(info.pin.len(), 6);
        assert!(host.poll_lan_pair_event().is_none());

        let peer = Store::open_in_memory().await.unwrap();
        let peer_payload = peer
            .build_backup_payload(
                "quizradar-desktop".to_string(),
                "2026-12-03T10:05:00Z".to_string(),
            )
            .await
            .unwrap();
        let resp = crate::sync::lan_server::exchange_with_lan_uri(&info.uri, &peer_payload)
            .await
            .unwrap();
        assert_eq!(resp.payload.client_device_id, "quizradar-android");

        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        let ev_raw = host.poll_lan_pair_event().expect("completed event");
        assert!(ev_raw.contains("completed"));
        assert!(ev_raw.contains("mergeReport"));
        host.stop_lan_pair_session().await.unwrap();

        // Invalid host override and auto-detect (None) branches
        assert!(host
            .start_lan_pair_session(Some("not-an-ip".to_string()))
            .await
            .is_err());
        let auto_res = host.start_lan_pair_session(None).await;
        if crate::sync::lan_server::detect_lan_ipv4().is_some() {
            assert!(auto_res.is_ok());
            host.stop_lan_pair_session().await.unwrap();
        } else {
            assert!(auto_res.is_err());
        }
    }
}
