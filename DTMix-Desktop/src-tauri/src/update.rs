//! Checking GitHub Releases and installing a downloaded update.
//!
//! Mirrors what the Electron build did: Windows runs the new installer (or
//! swaps the portable .exe), macOS replaces DTMix.app in place when it can,
//! otherwise the file is saved to Downloads and shown to the user.

use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_opener::OpenerExt;

pub const LATEST_RELEASE_API: &str =
    "https://api.github.com/repos/dtoffice1921/DTMix/releases/latest";
const ALLOWED_DOWNLOAD_HOSTS: [&str; 3] = [
    "github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
];
const PROGRESS_EVENT: &str = "dtmix://update-progress";

#[derive(Serialize)]
pub struct HttpText {
    status: u16,
    body: String,
}

#[derive(Serialize, Clone)]
#[serde(rename_all = "camelCase")]
struct Progress {
    stage: &'static str,
    received_bytes: u64,
    total_bytes: u64,
    percent: u64,
    message: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct InstallResult {
    mode: &'static str,
    file_path: Option<String>,
    message: String,
}

fn client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .user_agent("DTMix-Desktop")
        .connect_timeout(Duration::from_secs(15))
        .read_timeout(Duration::from_secs(60))
        .build()
        .map_err(|e| format!("Không khởi tạo được kết nối mạng: {e}"))
}

/// GET returning the status and body, so the shared TypeScript code can map
/// HTTP errors to messages exactly as before.
pub async fn fetch_text(url: &str) -> Result<HttpText, String> {
    let response = client()?
        .get(url)
        .header("Accept", "application/vnd.github+json")
        .timeout(Duration::from_secs(12))
        .send()
        .await
        .map_err(|e| format!("Không thể kết nối tới GitHub: {e}"))?;
    let status = response.status().as_u16();
    let body = response
        .text()
        .await
        .map_err(|e| format!("Không đọc được phản hồi từ GitHub: {e}"))?;
    Ok(HttpText { status, body })
}

/// A Windows build is portable when no NSIS uninstaller sits next to it.
pub fn is_portable_windows() -> bool {
    #[cfg(windows)]
    {
        std::env::current_exe()
            .ok()
            .and_then(|exe| exe.parent().map(|dir| !dir.join("uninstall.exe").exists()))
            .unwrap_or(false)
    }
    #[cfg(not(windows))]
    {
        false
    }
}

fn emit_progress(app: &AppHandle, stage: &'static str, received: u64, total: u64, percent: u64, message: String) {
    let _ = app.emit(
        PROGRESS_EVENT,
        Progress {
            stage,
            received_bytes: received,
            total_bytes: total,
            percent,
            message,
        },
    );
}

fn safe_file_name(name: &str) -> String {
    let base = Path::new(name)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("")
        .trim();
    if base.is_empty() || base.starts_with('.') {
        "DTMix-Update".to_string()
    } else {
        base.to_string()
    }
}

fn validate_download_url(url: &str) -> Result<tauri::Url, String> {
    let parsed = tauri::Url::parse(url).map_err(|_| "Nguồn tải bản cập nhật không hợp lệ.")?;
    let host_ok = parsed
        .host_str()
        .is_some_and(|h| ALLOWED_DOWNLOAD_HOSTS.contains(&h));
    if parsed.scheme() != "https" || !host_ok {
        return Err("Nguồn tải bản cập nhật không hợp lệ.".into());
    }
    Ok(parsed)
}

async fn download(app: &AppHandle, url: &str, dest: &Path, expected_size: u64, display: &str) -> Result<(), String> {
    let mut response = client()?
        .get(url)
        .send()
        .await
        .and_then(|r| r.error_for_status())
        .map_err(|e| format!("Không thể tải bản cập nhật: {e}"))?;
    let total = response
        .content_length()
        .filter(|v| *v > 0)
        .unwrap_or(expected_size);

    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("Không tạo được thư mục tải về: {e}"))?;
    }
    let mut part = dest.as_os_str().to_owned();
    part.push(".part");
    let part = PathBuf::from(part);

    let result = async {
        let mut file = File::create(&part).map_err(|e| format!("Không ghi được tệp tải về: {e}"))?;
        let mut received: u64 = 0;
        let mut last_percent = u64::MAX;
        while let Some(chunk) = response
            .chunk()
            .await
            .map_err(|e| format!("Mất kết nối khi tải: {e}"))?
        {
            file.write_all(&chunk).map_err(|e| format!("Không ghi được tệp tải về: {e}"))?;
            received += chunk.len() as u64;
            let percent = if total > 0 { (received * 100 / total).min(99) } else { 0 };
            if percent != last_percent {
                last_percent = percent;
                emit_progress(app, "downloading", received, total, percent, format!("Đang tải {display} ({percent}%)..."));
            }
        }
        file.flush().map_err(|e| format!("Không ghi được tệp tải về: {e}"))?;
        Ok::<u64, String>(received)
    }
    .await;

    let outcome = result.and_then(|received| {
        if received == 0 {
            return Err("Tệp tải về rỗng, vui lòng thử lại.".to_string());
        }
        if expected_size > 0 && received != expected_size {
            return Err(format!("Tệp tải về không khớp dung lượng ({received}/{expected_size} bytes)."));
        }
        std::fs::rename(&part, dest).map_err(|e| format!("Không lưu được tệp tải về: {e}"))
    });
    if outcome.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    outcome
}

/// Quits shortly after returning, so the window can show the final message.
#[allow(dead_code)]
fn exit_soon(app: &AppHandle) {
    let app = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(400));
        app.exit(0);
    });
}

/// The user's Downloads folder, or ~/Downloads when the system does not
/// declare one.
fn downloads_dir(app: &AppHandle) -> Result<PathBuf, String> {
    app.path()
        .download_dir()
        .or_else(|_| app.path().home_dir().map(|home| home.join("Downloads")))
        .map_err(|e| format!("Không tìm thấy thư mục Downloads: {e}"))
}

fn reveal(app: &AppHandle, path: &Path) {
    let _ = app.opener().reveal_item_in_dir(path);
}

pub async fn install(app: &AppHandle, name: &str, url: &str, size: u64, save_only: bool) -> Result<InstallResult, String> {
    let parsed = validate_download_url(url)?;
    let file_name = safe_file_name(name);

    let target_dir = if save_only {
        downloads_dir(app)?
    } else {
        std::env::temp_dir().join("dtmix-updates")
    };
    let downloaded = target_dir.join(&file_name);

    emit_progress(app, "downloading", 0, size, 0, format!("Đang tải {file_name}..."));
    download(app, parsed.as_str(), &downloaded, size, &file_name).await?;

    if save_only {
        reveal(app, &downloaded);
        emit_progress(app, "completed", size.max(1), size.max(1), 100, "Đã tải tệp về thư mục Downloads.".into());
        return Ok(InstallResult {
            mode: "downloaded",
            file_path: Some(downloaded.to_string_lossy().into_owned()),
            message: format!("Đã tải {file_name} về thư mục Downloads."),
        });
    }

    emit_progress(app, "installing", size.max(1), size.max(1), 100, "Đang chuẩn bị cài đặt phiên bản mới...".into());

    #[cfg(windows)]
    {
        return install_windows(app, &downloaded, &file_name, &target_dir);
    }
    #[cfg(target_os = "macos")]
    {
        return install_macos(app, &downloaded, &file_name, &target_dir);
    }
    #[allow(unreachable_code)]
    {
        let _ = &target_dir;
        reveal(app, &downloaded);
        Ok(InstallResult {
            mode: "downloaded",
            file_path: Some(downloaded.to_string_lossy().into_owned()),
            message: format!("Đã tải {file_name}."),
        })
    }
}

#[cfg(windows)]
fn install_windows(app: &AppHandle, downloaded: &Path, file_name: &str, target_dir: &Path) -> Result<InstallResult, String> {
    use std::os::windows::process::CommandExt;
    use std::process::Command;

    const DETACHED_PROCESS: u32 = 0x0000_0008;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    let lower = file_name.to_lowercase();
    let is_setup = lower.contains("setup") || lower.contains("installer");

    if is_portable_windows() && !is_setup {
        let current_exe = std::env::current_exe().map_err(|e| format!("Không xác định được tệp DTMix đang chạy: {e}"))?;
        let script = target_dir.join("apply-portable-update.cmd");
        let body = [
            "@echo off",
            "ping 127.0.0.1 -n 3 > nul",
            "move /y \"%DTMIX_SRC%\" \"%DTMIX_DST%\" > nul 2>&1",
            "if errorlevel 1 (",
            "  start \"\" \"%DTMIX_SRC%\"",
            ") else (",
            "  start \"\" \"%DTMIX_DST%\"",
            ")",
            "del \"%~f0\" > nul 2>&1",
        ]
        .join("\r\n");
        std::fs::write(&script, body).map_err(|e| format!("Không tạo được tập lệnh cập nhật: {e}"))?;
        Command::new("cmd.exe")
            .arg("/c")
            .arg(&script)
            .env("DTMIX_SRC", downloaded)
            .env("DTMIX_DST", &current_exe)
            .creation_flags(DETACHED_PROCESS | CREATE_NO_WINDOW)
            .spawn()
            .map_err(|e| format!("Không chạy được tập lệnh cập nhật: {e}"))?;
        exit_soon(app);
        return Ok(InstallResult {
            mode: "installing",
            file_path: Some(downloaded.to_string_lossy().into_owned()),
            message: "Đang cập nhật bản Portable và khởi động lại DTMix...".into(),
        });
    }

    Command::new(downloaded)
        .creation_flags(DETACHED_PROCESS)
        .spawn()
        .map_err(|e| format!("Không mở được trình cài đặt: {e}"))?;
    exit_soon(app);
    Ok(InstallResult {
        mode: "installing",
        file_path: Some(downloaded.to_string_lossy().into_owned()),
        message: "Đang mở trình cài đặt DTMix phiên bản mới...".into(),
    })
}

#[cfg(target_os = "macos")]
fn install_macos(app: &AppHandle, downloaded: &Path, file_name: &str, target_dir: &Path) -> Result<InstallResult, String> {
    use std::process::{Command, Stdio};

    let extract_dir = target_dir.join("extracted");
    let _ = std::fs::remove_dir_all(&extract_dir);
    std::fs::create_dir_all(&extract_dir).map_err(|e| format!("Không tạo được thư mục giải nén: {e}"))?;
    if crate::has_ext(downloaded, "zip") {
        let status = Command::new("/usr/bin/ditto")
            .arg("-x")
            .arg("-k")
            .arg(downloaded)
            .arg(&extract_dir)
            .status()
            .map_err(|e| format!("Không giải nén được bản cập nhật: {e}"))?;
        if !status.success() {
            return Err("Không giải nén được bản cập nhật.".into());
        }
    }

    let extracted_app = std::fs::read_dir(&extract_dir)
        .ok()
        .and_then(|entries| {
            entries
                .filter_map(Result::ok)
                .map(|e| e.path())
                .find(|p| crate::has_ext(p, "app"))
        });
    if let Some(new_app) = &extracted_app {
        let _ = Command::new("/usr/bin/xattr")
            .args(["-dr", "com.apple.quarantine"])
            .arg(new_app)
            .status();
    }

    // .../DTMix.app/Contents/MacOS/DTMix -> .../DTMix.app
    let current_app = std::env::current_exe()
        .ok()
        .and_then(|exe| exe.ancestors().nth(3).map(Path::to_path_buf))
        .filter(|p| crate::has_ext(p, "app"));
    let can_replace = match &current_app {
        Some(app_path) => {
            let text = app_path.to_string_lossy();
            !text.starts_with("/Volumes/")
                && !text.contains("AppTranslocation")
                && app_path.parent().is_some_and(dir_is_writable)
        }
        None => false,
    };

    if let (true, Some(new_app), Some(current_app)) = (can_replace, &extracted_app, &current_app) {
        let script = target_dir.join("apply-mac-update.sh");
        let body = [
            "#!/bin/sh",
            "TRIES=0",
            "while kill -0 \"$DTMIX_PID\" 2>/dev/null && [ \"$TRIES\" -lt 30 ]; do",
            "  sleep 0.5",
            "  TRIES=$((TRIES + 1))",
            "done",
            "rm -rf \"$DTMIX_DST\"",
            "mv \"$DTMIX_SRC\" \"$DTMIX_DST\"",
            "/usr/bin/xattr -dr com.apple.quarantine \"$DTMIX_DST\" 2>/dev/null || true",
            "/usr/bin/open -n \"$DTMIX_DST\"",
            "rm -f \"$0\"",
        ]
        .join("\n");
        std::fs::write(&script, body).map_err(|e| format!("Không tạo được tập lệnh cập nhật: {e}"))?;
        Command::new("/bin/sh")
            .arg(&script)
            .env("DTMIX_PID", std::process::id().to_string())
            .env("DTMIX_SRC", new_app)
            .env("DTMIX_DST", current_app)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("Không chạy được tập lệnh cập nhật: {e}"))?;
        exit_soon(app);
        return Ok(InstallResult {
            mode: "installing",
            file_path: Some(current_app.to_string_lossy().into_owned()),
            message: "Đang thay thế ứng dụng bằng phiên bản mới và mở lại DTMix...".into(),
        });
    }

    // Read-only location or not a .zip: hand the file to the user.
    let downloads_dir = downloads_dir(app)?;
    std::fs::create_dir_all(&downloads_dir).map_err(|e| format!("Không tạo được thư mục Downloads: {e}"))?;
    let downloads_copy = downloads_dir.join(file_name);
    if downloads_copy != downloaded {
        std::fs::copy(downloaded, &downloads_copy).map_err(|e| format!("Không sao chép được bản cập nhật: {e}"))?;
    }
    reveal(app, &downloads_copy);
    Ok(InstallResult {
        mode: "downloaded",
        file_path: Some(downloads_copy.to_string_lossy().into_owned()),
        message: format!("Đã tải {file_name} về thư mục Downloads. Giải nén và kéo vào Applications để cập nhật."),
    })
}

#[cfg(target_os = "macos")]
fn dir_is_writable(dir: &Path) -> bool {
    let probe = dir.join(format!(".dtmix-write-test-{}", std::process::id()));
    match std::fs::OpenOptions::new().write(true).create_new(true).open(&probe) {
        Ok(_) => {
            let _ = std::fs::remove_file(&probe);
            true
        }
        Err(_) => false,
    }
}
