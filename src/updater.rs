//! In-app self-update: GitHub release check, SHA-256 verified download into a
//! staging file next to the running executable, and a detached replace/relaunch
//! helper. This module has no dependencies on the UI, controller or platform
//! backends.

use std::cmp::Ordering;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

use serde_json::Value;
use sha2::{Digest, Sha256};

pub const LATEST_RELEASE_URL: &str =
    "https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest";
pub const CHECKSUMS_ASSET: &str = "SHA256SUMS";
pub const LINUX_ASSET: &str = "radio-medved-widget-linux-x86_64";
pub const WINDOWS_ASSET: &str = "radio-medved-widget-windows-x86_64.exe";

const MAX_RELEASE_JSON_BYTES: u64 = 2 * 1024 * 1024;
const MAX_CHECKSUMS_BYTES: u64 = 512 * 1024;
const MAX_DOWNLOAD_BYTES: u64 = 512 * 1024 * 1024;
const DOWNLOAD_CHUNK: usize = 32 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct UpdateInfo {
    /// Sanitized version without a leading `v`, e.g. `0.5.1`.
    pub version: String,
    pub html_url: String,
    pub asset_name: String,
    pub asset_url: String,
    pub sha256: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum UpdateStatus {
    Idle,
    Checking,
    UpToDate {
        version: String,
    },
    Available(UpdateInfo),
    Downloading {
        version: String,
        downloaded: u64,
        total: Option<u64>,
    },
    ReadyToRestart {
        version: String,
    },
    Error(String),
}

impl UpdateStatus {
    pub fn banner_text(&self) -> Option<String> {
        match self {
            Self::Idle => None,
            Self::Checking => Some("Проверка обновлений…".to_string()),
            Self::UpToDate { version } => Some(format!(
                "Установлена последняя версия {}",
                version_label(version)
            )),
            Self::Available(info) => Some(format!(
                "Доступно обновление {}",
                version_label(&info.version)
            )),
            Self::Downloading {
                version,
                downloaded,
                total,
            } => {
                let label = version_label(version);
                match download_percent(*downloaded, *total) {
                    Some(percent) => Some(format!("Загрузка обновления {label}… {percent}%")),
                    None => Some(format!(
                        "Загрузка обновления {label}… {:.1} МБ",
                        *downloaded as f64 / (1024.0 * 1024.0)
                    )),
                }
            }
            Self::ReadyToRestart { version } => Some(format!(
                "Обновление {} готово, перезапуск…",
                version_label(version)
            )),
            Self::Error(message) => Some(format!("Ошибка обновления: {message}")),
        }
    }

    pub fn action_label(&self) -> Option<&'static str> {
        match self {
            Self::Available(_) => Some("Установить"),
            Self::Error(_) => Some("Повторить"),
            _ => None,
        }
    }

    pub fn progress_fraction(&self) -> Option<f32> {
        match self {
            Self::Downloading {
                downloaded, total, ..
            } => {
                let total = (*total)?;
                if total == 0 {
                    return None;
                }
                Some((*downloaded as f64 / total as f64).clamp(0.0, 1.0) as f32)
            }
            _ => None,
        }
    }

    pub fn is_busy(&self) -> bool {
        matches!(
            self,
            Self::Checking | Self::Downloading { .. } | Self::ReadyToRestart { .. }
        )
    }

    pub fn tray_label(&self) -> String {
        match self {
            Self::Idle | Self::UpToDate { .. } | Self::Error(_) => {
                "Проверить обновления".to_string()
            }
            Self::Checking => "Проверка обновлений…".to_string(),
            Self::Available(info) => {
                format!("Установить обновление {}", version_label(&info.version))
            }
            Self::Downloading {
                version,
                downloaded,
                total,
            } => {
                let label = version_label(version);
                match download_percent(*downloaded, *total) {
                    Some(percent) => {
                        format!("Загрузка обновления {label}… {percent}%")
                    }
                    None => format!("Загрузка обновления {label}…"),
                }
            }
            Self::ReadyToRestart { version } => {
                format!("Перезапуск для обновления {}…", version_label(version))
            }
        }
    }

    pub fn tray_enabled(&self) -> bool {
        !self.is_busy()
    }

    pub fn tray_installs(&self) -> bool {
        matches!(self, Self::Available(_))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct UpdateUiState {
    pub status: UpdateStatus,
    pub dismissed: bool,
}

impl Default for UpdateUiState {
    fn default() -> Self {
        Self {
            status: UpdateStatus::Idle,
            dismissed: false,
        }
    }
}

impl UpdateUiState {
    pub fn banner_visible(&self) -> bool {
        !self.dismissed && self.status.banner_text().is_some()
    }

    pub fn action_label(&self) -> Option<&'static str> {
        self.status.action_label()
    }

    pub fn busy(&self) -> bool {
        self.status.is_busy()
    }

    pub fn tray_label(&self) -> String {
        self.status.tray_label()
    }

    pub fn tray_enabled(&self) -> bool {
        self.status.tray_enabled()
    }

    pub fn tray_installs(&self) -> bool {
        self.status.tray_installs()
    }
}

fn strip_version_prefix(raw: &str) -> &str {
    raw.strip_prefix('v')
        .or_else(|| raw.strip_prefix('V'))
        .unwrap_or(raw)
}

#[derive(Debug, PartialEq, Eq)]
struct ParsedVersion<'a> {
    core: Vec<u64>,
    pre: Option<&'a str>,
}

fn parse_version(raw: &str) -> Option<ParsedVersion<'_>> {
    let trimmed = raw.trim();
    let trimmed = strip_version_prefix(trimmed);
    if trimmed.is_empty() {
        return None;
    }
    let without_build = trimmed.split('+').next().unwrap_or(trimmed);
    let (core_part, pre) = match without_build.split_once('-') {
        Some((core, pre)) if !pre.is_empty() => (core, Some(pre)),
        Some(_) => return None,
        None => (without_build, None),
    };
    if core_part.is_empty() {
        return None;
    }
    let mut core = Vec::new();
    for part in core_part.split('.') {
        if part.is_empty() || !part.bytes().all(|byte| byte.is_ascii_digit()) {
            return None;
        }
        if core.len() >= 4 {
            return None;
        }
        core.push(part.parse::<u64>().ok()?);
    }
    Some(ParsedVersion { core, pre })
}

fn compare_prerelease(left: Option<&str>, right: Option<&str>) -> Ordering {
    match (left, right) {
        (None, None) => Ordering::Equal,
        (None, Some(_)) => Ordering::Greater,
        (Some(_), None) => Ordering::Less,
        (Some(left), Some(right)) => {
            for (a, b) in left.split('.').zip(right.split('.')) {
                let ordering = match (a.parse::<u64>(), b.parse::<u64>()) {
                    (Ok(a), Ok(b)) => a.cmp(&b),
                    (Ok(_), Err(_)) => Ordering::Less,
                    (Err(_), Ok(_)) => Ordering::Greater,
                    (Err(_), Err(_)) => a.cmp(b),
                };
                if ordering != Ordering::Equal {
                    return ordering;
                }
            }
            left.split('.').count().cmp(&right.split('.').count())
        }
    }
}

/// Compares two semantic-ish versions. Leading `v`/`V`, build metadata and
/// missing trailing numeric parts are handled safely; invalid input returns
/// `None`.
pub fn compare_versions(left: &str, right: &str) -> Option<Ordering> {
    let left = parse_version(left)?;
    let right = parse_version(right)?;
    let len = left.core.len().max(right.core.len());
    for index in 0..len {
        let a = left.core.get(index).copied().unwrap_or(0);
        let b = right.core.get(index).copied().unwrap_or(0);
        match a.cmp(&b) {
            Ordering::Equal => {}
            ordering => return Some(ordering),
        }
    }
    Some(compare_prerelease(left.pre, right.pre))
}

/// True only when `candidate` is strictly newer than `current`; equal, older
/// and invalid versions never trigger an update (and never downgrade).
pub fn is_newer_version(candidate: &str, current: &str) -> bool {
    matches!(
        compare_versions(candidate, current),
        Some(Ordering::Greater)
    )
}

pub fn truncate_version(text: &str, max_chars: usize) -> String {
    if max_chars == 0 {
        return String::new();
    }
    let clean: String = text.chars().filter(|ch| !ch.is_control()).collect();
    let trimmed = clean.trim();
    let count = trimmed.chars().count();
    if count <= max_chars {
        return trimmed.to_string();
    }
    if max_chars == 1 {
        return "…".to_string();
    }
    let mut out: String = trimmed.chars().take(max_chars - 1).collect();
    out.push('…');
    out
}

/// Display form of a release tag/version without a leading `v`.
pub fn display_version(raw: &str) -> String {
    let trimmed = raw.trim();
    let stripped = strip_version_prefix(trimmed);
    truncate_version(stripped, 24)
}

/// UI label like `v0.5.1` (control characters stripped and length limited).
pub fn version_label(raw: &str) -> String {
    let version = display_version(raw);
    if version.is_empty() {
        "обновление".to_string()
    } else {
        format!("v{version}")
    }
}

pub fn platform_asset_name_for(os: &str, arch: &str) -> Option<&'static str> {
    match (os, arch) {
        ("linux", "x86_64") => Some(LINUX_ASSET),
        ("windows", "x86_64") => Some(WINDOWS_ASSET),
        _ => None,
    }
}

pub fn platform_asset_name() -> Option<&'static str> {
    platform_asset_name_for(std::env::consts::OS, std::env::consts::ARCH)
}

fn normalize_sums_name(name: &str) -> String {
    let normalized = name.trim().replace('\\', "/");
    normalized
        .strip_prefix("./")
        .unwrap_or(&normalized)
        .to_string()
}

/// Finds the exact asset filename in a `SHA256SUMS` file and returns its
/// lowercase hex digest. Handles CRLF, binary-mode `*` markers, `./` and
/// backslash path separators; malformed or conflicting lines are rejected.
pub fn parse_sha256sums(text: &str, filename: &str) -> Option<String> {
    let expected_name = normalize_sums_name(filename);
    if expected_name.is_empty() {
        return None;
    }
    let mut found: Option<String> = None;
    for raw_line in text.lines() {
        let line = raw_line.trim_end_matches('\r').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut parts = line.splitn(2, |ch: char| ch.is_whitespace());
        let Some(hash) = parts.next() else {
            continue;
        };
        if hash.len() != 64 || !hash.bytes().all(|byte| byte.is_ascii_hexdigit()) {
            continue;
        }
        let Some(rest) = parts.next() else {
            continue;
        };
        let rest = rest.trim_start();
        let rest = rest.strip_prefix('*').unwrap_or(rest);
        if normalize_sums_name(rest) != expected_name {
            continue;
        }
        let hash = hash.to_ascii_lowercase();
        if let Some(previous) = &found {
            if previous != &hash {
                return None;
            }
        } else {
            found = Some(hash);
        }
    }
    found
}

pub fn download_percent(downloaded: u64, total: Option<u64>) -> Option<u64> {
    let total = total?;
    if total == 0 {
        return None;
    }
    let percent = (u128::from(downloaded.min(total)) * 100 / u128::from(total)).min(100);
    Some(percent as u64)
}

#[derive(Debug, PartialEq, Eq)]
struct ReleaseCandidate {
    version: String,
    html_url: String,
    asset_name: String,
    asset_url: String,
    checksums_url: String,
}

fn find_asset_url(assets: &[Value], name: &str) -> Option<String> {
    assets
        .iter()
        .find(|asset| asset.get("name").and_then(Value::as_str) == Some(name))
        .and_then(|asset| asset.get("browser_download_url").and_then(Value::as_str))
        .map(|url| url.trim().to_string())
        .filter(|url| !url.is_empty())
}

fn parse_release(
    body: &str,
    current_version: &str,
    platform_asset: &str,
) -> Result<Option<ReleaseCandidate>, String> {
    let value: Value = serde_json::from_str(body)
        .map_err(|err| format!("ответ GitHub: некорректный JSON: {err}"))?;
    let draft = value.get("draft").and_then(Value::as_bool).unwrap_or(false);
    let prerelease = value
        .get("prerelease")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if draft || prerelease {
        return Ok(None);
    }
    let tag = value
        .get("tag_name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|tag| !tag.is_empty())
        .ok_or_else(|| "в ответе GitHub нет tag_name".to_string())?;
    if !is_newer_version(tag, current_version) {
        return match compare_versions(tag, current_version) {
            Some(_) => Ok(None),
            None => Err(format!(
                "некорректная версия релиза: {}",
                display_version(tag)
            )),
        };
    }
    let assets = value
        .get("assets")
        .and_then(Value::as_array)
        .ok_or_else(|| "в ответе GitHub нет списка assets".to_string())?;
    let asset_url = find_asset_url(assets, platform_asset)
        .ok_or_else(|| format!("в релизе {} нет файла {platform_asset}", version_label(tag)))?;
    if !asset_url.starts_with("https://") {
        return Err("некорректная ссылка на файл обновления".to_string());
    }
    let checksums_url = find_asset_url(assets, CHECKSUMS_ASSET).ok_or_else(|| {
        format!(
            "в релизе {} нет {CHECKSUMS_ASSET} — обновление отклонено",
            version_label(tag)
        )
    })?;
    if !checksums_url.starts_with("https://") {
        return Err(format!("некорректная ссылка на {CHECKSUMS_ASSET}"));
    }
    let html_url = value
        .get("html_url")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|url| !url.is_empty())
        .unwrap_or(LATEST_RELEASE_URL)
        .to_string();
    Ok(Some(ReleaseCandidate {
        version: display_version(tag),
        html_url,
        asset_name: platform_asset.to_string(),
        asset_url,
        checksums_url,
    }))
}

fn make_update_agent(user_agent: &str) -> ureq::Agent {
    ureq::AgentBuilder::new()
        .user_agent(user_agent)
        .timeout_connect(Duration::from_secs(10))
        .timeout_read(Duration::from_secs(20))
        .timeout_write(Duration::from_secs(10))
        .build()
}

fn request_error(what: &str, error: ureq::Error) -> String {
    match error {
        ureq::Error::Status(404, _) => format!("{what}: релиз не найден (HTTP 404)"),
        ureq::Error::Status(code, _) => format!("{what}: GitHub вернул HTTP {code}"),
        ureq::Error::Transport(transport) => format!("{what}: сеть недоступна: {transport}"),
    }
}

fn http_get_limited(
    agent: &ureq::Agent,
    url: &str,
    accept: Option<&str>,
    limit: u64,
    what: &str,
) -> Result<Vec<u8>, String> {
    let mut request = agent.get(url);
    if let Some(accept) = accept {
        request = request.set("Accept", accept);
    }
    let response = request.call().map_err(|error| request_error(what, error))?;
    let mut reader = response.into_reader().take(limit.saturating_add(1));
    let mut bytes = Vec::new();
    reader
        .read_to_end(&mut bytes)
        .map_err(|error| format!("{what}: ошибка чтения ответа: {error}"))?;
    if bytes.len() as u64 > limit {
        return Err(format!("{what}: ответ слишком большой"));
    }
    Ok(bytes)
}

/// Checks GitHub for a newer stable release containing the platform asset and
/// verifies that the release's `SHA256SUMS` names that asset.
pub fn check_latest(current_version: &str, user_agent: &str) -> Result<Option<UpdateInfo>, String> {
    let platform_asset = platform_asset_name().ok_or_else(|| {
        format!(
            "обновления не поддерживаются для {} {}",
            std::env::consts::OS,
            std::env::consts::ARCH
        )
    })?;
    let agent = make_update_agent(user_agent);
    let body = http_get_limited(
        &agent,
        LATEST_RELEASE_URL,
        Some("application/vnd.github+json"),
        MAX_RELEASE_JSON_BYTES,
        "проверка обновлений",
    )?;
    let body = String::from_utf8(body)
        .map_err(|error| format!("ответ GitHub: некорректный UTF-8: {error}"))?;
    let Some(candidate) = parse_release(&body, current_version, platform_asset)? else {
        return Ok(None);
    };
    let sums = http_get_limited(
        &agent,
        &candidate.checksums_url,
        Some("application/octet-stream"),
        MAX_CHECKSUMS_BYTES,
        "загрузка SHA256SUMS",
    )?;
    let sums = String::from_utf8(sums)
        .map_err(|error| format!("{CHECKSUMS_ASSET}: некорректный UTF-8: {error}"))?;
    let sha256 = parse_sha256sums(&sums, &candidate.asset_name).ok_or_else(|| {
        format!(
            "в {CHECKSUMS_ASSET} нет контрольной суммы для {}",
            candidate.asset_name
        )
    })?;
    Ok(Some(UpdateInfo {
        version: candidate.version,
        html_url: candidate.html_url,
        asset_name: candidate.asset_name,
        asset_url: candidate.asset_url,
        sha256,
    }))
}

pub fn staging_file_name(stem: &str, pid: u32, windows: bool) -> String {
    if windows {
        format!("{stem}.update.exe")
    } else {
        format!("{stem}.update.{pid}")
    }
}

pub fn backup_file_name(stem: &str, windows: bool) -> String {
    if windows {
        format!("{stem}.old.exe")
    } else {
        format!("{stem}.old")
    }
}

fn exe_stem_and_dir(current_exe: &Path) -> Result<(&Path, &str), String> {
    let directory = current_exe
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .ok_or_else(|| "у исполняемого файла нет каталога".to_string())?;
    let stem = current_exe
        .file_stem()
        .and_then(|stem| stem.to_str())
        .filter(|stem| !stem.is_empty())
        .ok_or_else(|| "некорректное имя исполняемого файла".to_string())?;
    Ok((directory, stem))
}

pub fn current_exe_path() -> Result<PathBuf, String> {
    std::env::current_exe()
        .map_err(|error| format!("не удалось определить путь к исполняемому файлу: {error}"))
}

/// Staging path next to the running executable (same directory, same
/// filesystem). On Windows it keeps the `.exe` extension required by the
/// replace script; on Linux it includes the process id.
pub fn staging_path(current_exe: &Path) -> Result<PathBuf, String> {
    let (directory, stem) = exe_stem_and_dir(current_exe)?;
    Ok(directory.join(staging_file_name(
        stem,
        std::process::id(),
        cfg!(target_os = "windows"),
    )))
}

fn backup_path(current_exe: &Path) -> Result<PathBuf, String> {
    let (directory, stem) = exe_stem_and_dir(current_exe)?;
    Ok(directory.join(backup_file_name(stem, cfg!(target_os = "windows"))))
}

fn writable_error(path: &Path, error: std::io::Error) -> String {
    let directory = path
        .parent()
        .map(|parent| parent.display().to_string())
        .unwrap_or_else(|| ".".to_string());
    if error.kind() == std::io::ErrorKind::PermissionDenied {
        format!(
            "нет прав на запись в каталог {directory}. Запустите виджет из каталога с правами на запись или обновите вручную ({error})"
        )
    } else {
        format!("не удалось записать файл обновления в {directory}: {error}")
    }
}

fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }
    out
}

fn stream_download(
    file: &mut File,
    reader: &mut dyn Read,
    info: &UpdateInfo,
    total: Option<u64>,
    on_progress: &mut dyn FnMut(u64, Option<u64>),
    destination: &Path,
) -> Result<(), String> {
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; DOWNLOAD_CHUNK];
    let mut downloaded = 0u64;
    loop {
        let read = reader
            .read(&mut buffer)
            .map_err(|error| format!("загрузка обновления: ошибка чтения: {error}"))?;
        if read == 0 {
            break;
        }
        downloaded = downloaded.saturating_add(read as u64);
        if downloaded > MAX_DOWNLOAD_BYTES {
            return Err("файл обновления слишком большой".to_string());
        }
        file.write_all(&buffer[..read])
            .map_err(|error| writable_error(destination, error))?;
        hasher.update(&buffer[..read]);
        on_progress(downloaded, total);
    }
    if let Some(total) = total {
        if downloaded != total {
            return Err(format!(
                "загрузка обновления прервана: получено {downloaded} из {total} байт"
            ));
        }
    }
    let digest = hasher.finalize();
    let actual = hex_encode(&digest);
    if !actual.eq_ignore_ascii_case(&info.sha256) {
        return Err(format!(
            "контрольная сумма не совпала для {}: файл обновления повреждён или подменён",
            info.asset_name
        ));
    }
    Ok(())
}

/// Streams the release asset to `destination`, verifies its SHA-256 and (on
/// Linux) marks it executable. Any partial or mismatching file is removed.
pub fn download_update(
    info: &UpdateInfo,
    destination: &Path,
    user_agent: &str,
    mut on_progress: impl FnMut(u64, Option<u64>),
) -> Result<(), String> {
    if let Some(parent) = destination.parent() {
        if !parent.is_dir() {
            return Err(format!(
                "каталог для обновления не найден: {}",
                parent.display()
            ));
        }
    }
    if destination.exists() {
        if let Err(error) = fs::remove_file(destination) {
            if error.kind() == std::io::ErrorKind::PermissionDenied {
                return Err(writable_error(destination, error));
            }
            return Err(format!(
                "не удалось удалить временный файл {}: {error}",
                destination.display()
            ));
        }
    }
    let agent = make_update_agent(user_agent);
    let response = agent
        .get(&info.asset_url)
        .set("Accept", "application/octet-stream")
        .call()
        .map_err(|error| request_error("загрузка обновления", error))?;
    let total = response
        .header("Content-Length")
        .and_then(|value| value.trim().parse::<u64>().ok());
    if total.is_some_and(|total| total > MAX_DOWNLOAD_BYTES) {
        return Err("файл обновления слишком большой".to_string());
    }
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(destination)
        .map_err(|error| writable_error(destination, error))?;
    let stream_result = {
        let mut reader = response.into_reader();
        stream_download(
            &mut file,
            &mut reader,
            info,
            total,
            &mut on_progress,
            destination,
        )
    };
    if let Err(error) = stream_result {
        drop(file);
        let _ = fs::remove_file(destination);
        return Err(error);
    }
    if let Err(error) = file.flush() {
        drop(file);
        let _ = fs::remove_file(destination);
        return Err(writable_error(destination, error));
    }
    drop(file);
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::fs::PermissionsExt;
        if let Err(error) = fs::set_permissions(destination, fs::Permissions::from_mode(0o755)) {
            let _ = fs::remove_file(destination);
            return Err(format!(
                "не удалось сделать файл обновления исполняемым {}: {error}",
                destination.display()
            ));
        }
    }
    Ok(())
}

#[allow(dead_code)]
pub fn unix_helper_script() -> &'static str {
    r#"#!/bin/sh
# Radio Medved Widget self-update helper (Linux).
# Positional arguments: PID CURRENT_EXE STAGED_EXE BACKUP_EXE
set -u
pid="$1"
exe="$2"
staged="$3"
backup="$4"
cleanup() {
  rm -f "$staged" "$0"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
i=0
while kill -0 "$pid" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -ge 600 ]; then
    exit 1
  fi
  sleep 0.1 2>/dev/null || sleep 1
done
rm -f "$backup"
if ! mv -f "$exe" "$backup"; then
  exit 1
fi
if mv -f "$staged" "$exe"; then
  chmod 0755 "$exe" 2>/dev/null || true
  rm -f "$backup"
  if command -v setsid >/dev/null 2>&1; then
    setsid "$exe" </dev/null >/dev/null 2>&1 &
  else
    nohup "$exe" </dev/null >/dev/null 2>&1 &
  fi
  exit 0
fi
mv -f "$backup" "$exe" || true
exit 1
"#
}

#[allow(dead_code)]
pub fn windows_helper_script() -> &'static str {
    r#"param(
    [Parameter(Mandatory = $true)][int]$ProcessId,
    [Parameter(Mandatory = $true)][string]$Exe,
    [Parameter(Mandatory = $true)][string]$New,
    [Parameter(Mandatory = $true)][string]$Old
)
$ErrorActionPreference = 'Stop'
$exitCode = 1
try {
    $deadline = (Get-Date).AddSeconds(60)
    while (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue) {
        if ((Get-Date) -gt $deadline) {
            throw 'timeout'
        }
        Start-Sleep -Milliseconds 200
    }
    if (Test-Path -LiteralPath $Old) {
        Remove-Item -LiteralPath $Old -Force -ErrorAction SilentlyContinue
    }
    Move-Item -LiteralPath $Exe -Destination $Old -Force
    try {
        Move-Item -LiteralPath $New -Destination $Exe -Force
    } catch {
        Move-Item -LiteralPath $Old -Destination $Exe -Force -ErrorAction SilentlyContinue
        throw
    }
    try {
        Start-Process -FilePath $Exe -WorkingDirectory ([System.IO.Path]::GetDirectoryName($Exe)) | Out-Null
    } catch {
        Remove-Item -LiteralPath $Exe -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $Old) {
            Move-Item -LiteralPath $Old -Destination $Exe -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Remove-Item -LiteralPath $Old -Force -ErrorAction SilentlyContinue
    $exitCode = 0
} catch {
    Remove-Item -LiteralPath $New -Force -ErrorAction SilentlyContinue
} finally {
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
}
exit $exitCode
"#
}

fn validate_update_paths(exe: &Path, staged: &Path) -> Result<(), String> {
    if !exe.is_file() {
        return Err(format!("исполняемый файл не найден: {}", exe.display()));
    }
    if !staged.is_file() {
        return Err(format!(
            "загруженный файл обновления не найден: {}",
            staged.display()
        ));
    }
    Ok(())
}

#[cfg(target_os = "linux")]
fn apply_update_linux(exe: &Path, staged: &Path) -> Result<(), String> {
    let backup = backup_path(exe)?;
    let script_path = std::env::temp_dir().join(format!(
        "radio-medved-widget-update-{}.sh",
        std::process::id()
    ));
    if let Err(error) = fs::write(&script_path, unix_helper_script()) {
        let _ = fs::remove_file(&script_path);
        return Err(format!(
            "не удалось создать скрипт обновления {}: {error}",
            script_path.display()
        ));
    }
    let spawn = Command::new("/bin/sh")
        .arg(&script_path)
        .arg(std::process::id().to_string())
        .arg(exe)
        .arg(staged)
        .arg(&backup)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    match spawn {
        Ok(_child) => Ok(()),
        Err(error) => {
            let _ = fs::remove_file(&script_path);
            Err(format!("не удалось запустить помощник обновления: {error}"))
        }
    }
}

#[cfg(target_os = "windows")]
fn apply_update_windows(exe: &Path, staged: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let backup = backup_path(exe)?;
    let script_path = std::env::temp_dir().join(format!(
        "radio-medved-widget-update-{}.ps1",
        std::process::id()
    ));
    if let Err(error) = fs::write(&script_path, windows_helper_script()) {
        let _ = fs::remove_file(&script_path);
        return Err(format!(
            "не удалось создать скрипт обновления {}: {error}",
            script_path.display()
        ));
    }
    let spawn = Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-WindowStyle",
            "Hidden",
            "-File",
        ])
        .arg(&script_path)
        .arg("-ProcessId")
        .arg(std::process::id().to_string())
        .arg("-Exe")
        .arg(exe)
        .arg("-New")
        .arg(staged)
        .arg("-Old")
        .arg(&backup)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .creation_flags(CREATE_NO_WINDOW)
        .spawn();
    match spawn {
        Ok(_child) => Ok(()),
        Err(error) => {
            let _ = fs::remove_file(&script_path);
            Err(format!("не удалось запустить помощник обновления: {error}"))
        }
    }
}

fn apply_update_inner(staged: &Path) -> Result<(), String> {
    let exe = current_exe_path()?;
    validate_update_paths(&exe, staged)?;
    #[cfg(target_os = "linux")]
    {
        apply_update_linux(&exe, staged)
    }
    #[cfg(target_os = "windows")]
    {
        apply_update_windows(&exe, staged)
    }
    #[cfg(not(any(target_os = "linux", target_os = "windows")))]
    {
        let _ = (&exe, staged);
        Err("обновление поддерживается только в Windows и Linux".to_string())
    }
}

/// Spawns the detached helper that waits for this process to exit, swaps the
/// staged binary into place (restoring the backup on failure) and relaunches
/// the widget. The caller must then trigger a clean shutdown/exit.
pub fn apply_update(staged: &Path) -> Result<(), String> {
    let result = apply_update_inner(staged);
    if result.is_err() {
        let _ = fs::remove_file(staged);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_asset(version: &str) -> UpdateInfo {
        UpdateInfo {
            version: version.to_string(),
            html_url: "https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"
                .to_string(),
            asset_name: LINUX_ASSET.to_string(),
            asset_url: "https://example.test/radio-medved-widget-linux-x86_64".to_string(),
            sha256: "a".repeat(64),
        }
    }

    #[test]
    fn semver_comparison_handles_prefix_suffix_and_downgrades() {
        assert_eq!(compare_versions("v0.5.1", "0.5.0"), Some(Ordering::Greater));
        assert_eq!(compare_versions("V1.0.0", "0.9.9"), Some(Ordering::Greater));
        assert_eq!(compare_versions("0.5.0", "v0.5.0"), Some(Ordering::Equal));
        assert_eq!(compare_versions("0.6", "0.6.0"), Some(Ordering::Equal));
        assert_eq!(compare_versions("0.4.9", "0.5.0"), Some(Ordering::Less));
        assert_eq!(
            compare_versions("0.5.1+build.7", "0.5.1"),
            Some(Ordering::Equal)
        );
        assert_eq!(
            compare_versions("0.5.1-rc.1", "0.5.0"),
            Some(Ordering::Greater)
        );
        assert_eq!(
            compare_versions("0.5.1-rc.1", "0.5.1"),
            Some(Ordering::Less)
        );
        assert_eq!(
            compare_versions("0.5.1-rc.2", "0.5.1-rc.10"),
            Some(Ordering::Less)
        );
        assert_eq!(compare_versions("0.5.1-", "0.5.0"), None);
        assert_eq!(compare_versions("0.5.x", "0.5.0"), None);
        assert_eq!(compare_versions("", "0.5.0"), None);

        assert!(is_newer_version("v0.5.1", "0.5.0"));
        assert!(is_newer_version("0.6.0", "0.6.0-rc.1"));
        assert!(!is_newer_version("0.5.0", "0.5.0"));
        assert!(!is_newer_version("0.5.0", "0.5.1"));
        assert!(!is_newer_version("v0.5.1-rc.1", "0.5.1"));
        assert!(!is_newer_version("garbage", "0.5.0"));
        assert!(!is_newer_version("0.5.1", "garbage"));
    }

    #[test]
    fn version_display_strips_prefix_and_truncates_safely() {
        assert_eq!(display_version("v0.5.1"), "0.5.1");
        assert_eq!(display_version(" V0.5.1-beta "), "0.5.1-beta");
        assert_eq!(version_label("v0.5.1"), "v0.5.1");
        assert_eq!(version_label("0.5.1"), "v0.5.1");
        assert_eq!(truncate_version("abcdef", 4), "abc…");
        assert_eq!(truncate_version("abc", 4), "abc");
        assert_eq!(truncate_version("abc", 1), "…");
        assert_eq!(truncate_version("abc", 0), "");
        assert_eq!(display_version("v1.2.3\n"), "1.2.3");
        let long = "1.2.3-very-long-prerelease-suffix";
        let shown = display_version(long);
        assert!(shown.ends_with('…'));
        assert!(shown.chars().count() <= 24);
        assert_eq!(display_version(""), "");
    }

    #[test]
    fn sha256sums_parser_finds_exact_asset_and_rejects_malformed() {
        let hash = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        let other = "f".repeat(64);
        let sums = format!(
            "# comment\r\n{other}  other-file\r\n{hash}  {LINUX_ASSET}\r\n{other} *{WINDOWS_ASSET}\r\n"
        );
        assert_eq!(parse_sha256sums(&sums, LINUX_ASSET), Some(hash.to_string()));
        assert_eq!(parse_sha256sums(&sums, WINDOWS_ASSET), Some(other.clone()));
        assert_eq!(parse_sha256sums(&sums, "SHA256SUMS"), None);
        assert_eq!(
            parse_sha256sums(&sums, "radio-medved-widget-linux-x86_64.bak"),
            None
        );
        assert_eq!(
            parse_sha256sums(&format!("{hash}  ./{LINUX_ASSET}\n"), LINUX_ASSET),
            Some(hash.to_string())
        );
        assert_eq!(
            parse_sha256sums(
                &format!("{hash} *sub\\{LINUX_ASSET}\n"),
                &format!("sub/{LINUX_ASSET}")
            ),
            Some(hash.to_string())
        );
        assert_eq!(
            parse_sha256sums(&format!("xyz  {LINUX_ASSET}\n"), LINUX_ASSET),
            None
        );
        assert_eq!(
            parse_sha256sums(
                &format!("{hash}  {LINUX_ASSET}\n{other}  {LINUX_ASSET}\n"),
                LINUX_ASSET
            ),
            None
        );
        assert_eq!(parse_sha256sums("", LINUX_ASSET), None);
    }

    #[test]
    fn platform_assets_are_selected_for_windows_and_linux_x86_64() {
        assert_eq!(
            platform_asset_name_for("linux", "x86_64"),
            Some("radio-medved-widget-linux-x86_64")
        );
        assert_eq!(
            platform_asset_name_for("windows", "x86_64"),
            Some("radio-medved-widget-windows-x86_64.exe")
        );
        assert_eq!(platform_asset_name_for("linux", "aarch64"), None);
        assert_eq!(platform_asset_name_for("macos", "x86_64"), None);
        assert!(platform_asset_name().is_some());
    }

    #[test]
    fn release_parsing_requires_checksums_and_skips_unsafe_releases() {
        let asset_url = "https://github.com/Vudek/radio-medved-widget/releases/download/v0.5.1/radio-medved-widget-linux-x86_64";
        let sums_url =
            "https://github.com/Vudek/radio-medved-widget/releases/download/v0.5.1/SHA256SUMS";
        let release = |tag: &str, draft: bool, prerelease: bool, with_sums: bool| {
            let sums_asset = if with_sums {
                format!(r#",{{"name":"SHA256SUMS","browser_download_url":"{sums_url}"}}"#)
            } else {
                String::new()
            };
            format!(
                r#"{{"tag_name":"{tag}","draft":{draft},"prerelease":{prerelease},"html_url":"https://github.com/Vudek/radio-medved-widget/releases/tag/{tag}","assets":[{{"name":"radio-medved-widget-linux-x86_64","browser_download_url":"{asset_url}"}}{sums_asset}]}}"#
            )
        };
        let parsed = parse_release(&release("v0.5.1", false, false, true), "0.5.0", LINUX_ASSET)
            .unwrap()
            .unwrap();
        assert_eq!(parsed.version, "0.5.1");
        assert_eq!(parsed.asset_url, asset_url);
        assert_eq!(parsed.checksums_url, sums_url);

        assert_eq!(
            parse_release(&release("v0.5.1", false, true, true), "0.5.0", LINUX_ASSET).unwrap(),
            None
        );
        assert_eq!(
            parse_release(&release("v0.5.1", true, false, true), "0.5.0", LINUX_ASSET).unwrap(),
            None
        );
        assert_eq!(
            parse_release(&release("v0.5.0", false, false, true), "0.5.0", LINUX_ASSET).unwrap(),
            None
        );
        assert_eq!(
            parse_release(&release("v0.4.9", false, false, true), "0.5.0", LINUX_ASSET).unwrap(),
            None
        );
        assert!(parse_release(
            &release("v0.5.1", false, false, false),
            "0.5.0",
            LINUX_ASSET
        )
        .unwrap_err()
        .contains("SHA256SUMS"));
        assert!(parse_release("not json", "0.5.0", LINUX_ASSET).is_err());
        assert!(parse_release(
            &release("v0.5.1", false, false, true),
            "0.5.0",
            WINDOWS_ASSET
        )
        .unwrap_err()
        .contains(WINDOWS_ASSET));
        assert!(parse_release(
            r#"{"tag_name":"bad-tag","draft":false,"prerelease":false,"assets":[]}"#,
            "0.5.0",
            LINUX_ASSET
        )
        .is_err());
    }

    #[test]
    fn staging_and_backup_names_follow_platform_rules() {
        assert_eq!(
            staging_file_name("radio-medved-widget", 42, true),
            "radio-medved-widget.update.exe"
        );
        assert_eq!(
            staging_file_name("radio-medved-widget-linux-x86_64", 42, false),
            "radio-medved-widget-linux-x86_64.update.42"
        );
        assert_eq!(
            backup_file_name("radio-medved-widget", true),
            "radio-medved-widget.old.exe"
        );
        assert_eq!(
            backup_file_name("radio-medved-widget-linux-x86_64", false),
            "radio-medved-widget-linux-x86_64.old"
        );
        let dir = std::env::temp_dir().join("radio-medved-widget-updater-tests");
        let exe = dir.join(if cfg!(target_os = "windows") {
            "radio-medved-widget.exe"
        } else {
            "radio-medved-widget"
        });
        let staged = staging_path(&exe).unwrap();
        assert_eq!(staged.parent(), Some(dir.as_path()));
        assert_eq!(
            staged.file_name().and_then(|name| name.to_str()),
            Some(
                staging_file_name(
                    "radio-medved-widget",
                    std::process::id(),
                    cfg!(target_os = "windows")
                )
                .as_str()
            )
        );
        assert!(backup_path(&exe).unwrap().parent() == Some(dir.as_path()));
    }

    #[test]
    fn helper_scripts_use_quoted_arguments_not_interpolated_paths() {
        let unix = unix_helper_script();
        assert!(unix.contains("pid=\"$1\""));
        assert!(unix.contains("exe=\"$2\""));
        assert!(unix.contains("staged=\"$3\""));
        assert!(unix.contains("backup=\"$4\""));
        assert!(unix.contains("while kill -0 \"$pid\""));
        assert!(unix.contains("mv -f \"$staged\" \"$exe\""));
        assert!(unix.contains("mv -f \"$backup\" \"$exe\""));
        assert!(unix.contains("setsid \"$exe\""));
        assert!(!unix.contains("/home/"));
        assert!(!unix.contains("C:\\"));

        let windows = windows_helper_script();
        assert!(windows.contains("[int]$ProcessId"));
        assert!(windows.contains("[string]$Exe"));
        assert!(windows.contains("[string]$New"));
        assert!(windows.contains("[string]$Old"));
        assert!(windows.contains("Get-Process -Id $ProcessId"));
        assert!(windows.contains("Move-Item -LiteralPath $Exe -Destination $Old"));
        assert!(windows.contains("Move-Item -LiteralPath $New -Destination $Exe"));
        assert!(windows.contains("Move-Item -LiteralPath $Old -Destination $Exe"));
        assert!(windows.contains("Start-Process -FilePath $Exe"));
        assert!(windows.contains("Remove-Item -LiteralPath $PSCommandPath"));
        assert!(!windows.contains("/home/"));
        assert!(!windows.contains("C:\\"));
    }

    #[test]
    fn update_status_text_and_tray_labels_reflect_progress() {
        assert_eq!(UpdateStatus::Idle.banner_text(), None);
        assert_eq!(
            UpdateStatus::UpToDate {
                version: "0.5.0".to_string()
            }
            .banner_text()
            .unwrap(),
            "Установлена последняя версия v0.5.0"
        );
        let available = UpdateStatus::Available(sample_asset("0.5.1"));
        assert_eq!(
            available.banner_text().unwrap(),
            "Доступно обновление v0.5.1"
        );
        assert_eq!(available.action_label(), Some("Установить"));
        assert_eq!(available.tray_label(), "Установить обновление v0.5.1");
        assert!(available.tray_enabled());
        assert!(available.tray_installs());

        let downloading = UpdateStatus::Downloading {
            version: "0.5.1".to_string(),
            downloaded: 50,
            total: Some(200),
        };
        assert_eq!(
            downloading.banner_text().unwrap(),
            "Загрузка обновления v0.5.1… 25%"
        );
        assert!((downloading.progress_fraction().unwrap() - 0.25).abs() < 0.001);
        assert_eq!(downloading.action_label(), None);
        assert!(!downloading.tray_enabled());
        assert!(!downloading.tray_installs());
        assert_eq!(
            UpdateStatus::Downloading {
                version: "0.5.1".to_string(),
                downloaded: 2 * 1024 * 1024,
                total: None,
            }
            .banner_text()
            .unwrap(),
            "Загрузка обновления v0.5.1… 2.0 МБ"
        );
        assert_eq!(
            UpdateStatus::Error("сеть недоступна".to_string()).action_label(),
            Some("Повторить")
        );
        assert_eq!(
            UpdateStatus::Error("сеть недоступна".to_string()).tray_label(),
            "Проверить обновления"
        );
        assert_eq!(download_percent(0, Some(0)), None);
        assert_eq!(download_percent(10, Some(4)), Some(100));
        assert_eq!(download_percent(1, Some(3)), Some(33));

        let mut ui = UpdateUiState::default();
        assert!(!ui.banner_visible());
        ui.status = available;
        assert!(ui.banner_visible());
        assert_eq!(ui.action_label(), Some("Установить"));
        ui.dismissed = true;
        assert!(!ui.banner_visible());
    }

    #[test]
    fn hex_encoding_matches_known_sha256() {
        let digest = Sha256::digest(b"abc");
        assert_eq!(
            hex_encode(&digest),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        assert_eq!(hex_encode(&[0x00, 0x0f, 0xa5, 0xff]), "000fa5ff");
    }
}
