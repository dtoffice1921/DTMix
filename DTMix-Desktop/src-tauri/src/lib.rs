//! Native shell of DTMix. Word parsing, mixing and export run in the webview
//! (see `src/renderer/tauriBridge.ts`); this side only provides file dialogs,
//! file I/O, opening files and folders, menus, single-instance handling and
//! downloading updates.

mod menu;
mod update;

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use percent_encoding::percent_decode_str;
use serde::Serialize;
use tauri::ipc::{InvokeBody, Request, Response};
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;

const MAX_DOCX_BYTES: u64 = 200 * 1024 * 1024;
const PENDING_DOCX_EVENT: &str = "dtmix://pending-docx";

#[derive(Default)]
struct AppState {
    /// A .docx opened from Finder/Explorer, the command line or a second
    /// instance, waiting to be picked up by the window.
    pending_docx: Mutex<Option<PathBuf>>,
    /// ZIP paths the user chose in the save dialog; only these may be written.
    allowed_exports: Mutex<HashSet<String>>,
}

pub(crate) fn has_ext(path: &Path, ext: &str) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case(ext))
}

fn path_string(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

/// Finds the first existing .docx among command-line arguments.
fn docx_from_args<I: IntoIterator<Item = String>>(args: I, cwd: Option<&Path>) -> Option<PathBuf> {
    args.into_iter()
        .skip(1)
        .filter(|a| !a.starts_with('-'))
        .map(PathBuf::from)
        .map(|p| match cwd {
            Some(dir) if p.is_relative() => dir.join(p),
            _ => p,
        })
        .find(|p| has_ext(p, "docx") && p.is_file())
}

fn focus_main_window(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn set_pending_docx(app: &AppHandle, path: PathBuf) {
    *app.state::<AppState>().pending_docx.lock().unwrap() = Some(path);
    let _ = app.emit(PENDING_DOCX_EVENT, ());
    focus_main_window(app);
}

#[derive(Serialize)]
struct AppInfo {
    version: String,
    /// Node-style platform name ("win32", "darwin", "linux"), as the update
    /// asset selection expects.
    platform: &'static str,
    arch: &'static str,
    portable: bool,
}

#[tauri::command]
fn app_info(app: AppHandle) -> AppInfo {
    let platform = match std::env::consts::OS {
        "windows" => "win32",
        "macos" => "darwin",
        other => other,
    };
    let arch = match std::env::consts::ARCH {
        "x86_64" => "x64",
        "aarch64" => "arm64",
        other => other,
    };
    AppInfo {
        version: app.package_info().version.to_string(),
        platform,
        arch,
        portable: update::is_portable_windows(),
    }
}

#[tauri::command]
fn take_pending_docx(state: State<'_, AppState>) -> Option<String> {
    state.pending_docx.lock().unwrap().take().map(|p| path_string(&p))
}

#[tauri::command]
async fn choose_docx(app: AppHandle) -> Option<String> {
    let mut dialog = app
        .dialog()
        .file()
        .set_title("Chọn đề Word (.docx)")
        .add_filter("Tài liệu Word (.docx)", &["docx"]);
    if let Some(window) = app.get_webview_window("main") {
        dialog = dialog.set_parent(&window);
    }
    let picked = dialog.blocking_pick_file()?.into_path().ok()?;
    Some(path_string(&picked))
}

#[tauri::command]
async fn read_docx(path: String) -> Result<Response, String> {
    let path = PathBuf::from(path);
    if !has_ext(&path, "docx") {
        return Err("Chỉ đọc được tệp Word có đuôi .docx.".into());
    }
    let meta = std::fs::metadata(&path).map_err(|e| format!("Không mở được tệp Word: {e}"))?;
    if !meta.is_file() {
        return Err("Đường dẫn không phải là tệp Word.".into());
    }
    if meta.len() > MAX_DOCX_BYTES {
        return Err("Tệp Word quá lớn (trên 200 MB).".into());
    }
    let bytes = std::fs::read(&path).map_err(|e| format!("Không đọc được tệp Word: {e}"))?;
    Ok(Response::new(bytes))
}

#[tauri::command]
async fn choose_export_zip(
    app: AppHandle,
    source_name: String,
    source_path: Option<String>,
) -> Option<String> {
    let stem = Path::new(&source_name)
        .file_stem()
        .and_then(|s| s.to_str())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("DeThi")
        .to_string();
    let directory = source_path
        .map(PathBuf::from)
        .and_then(|p| p.parent().map(Path::to_path_buf))
        .filter(|d| d.is_dir())
        .or_else(|| app.path().document_dir().ok());

    let mut dialog = app
        .dialog()
        .file()
        .set_title("Lưu gói đề thi TNMaker (.zip)")
        .add_filter("Gói đề thi ZIP", &["zip"])
        .set_file_name(format!("{stem}_TNMaker.zip"));
    if let Some(dir) = directory {
        dialog = dialog.set_directory(dir);
    }
    if let Some(window) = app.get_webview_window("main") {
        dialog = dialog.set_parent(&window);
    }
    let mut picked = dialog.blocking_save_file()?.into_path().ok()?;
    if !has_ext(&picked, "zip") {
        let mut with_ext = picked.into_os_string();
        with_ext.push(".zip");
        picked = PathBuf::from(with_ext);
    }
    let picked = path_string(&picked);
    app.state::<AppState>()
        .allowed_exports
        .lock()
        .unwrap()
        .insert(picked.clone());
    Some(picked)
}

/// Receives the ZIP bytes as the raw request body and the destination (chosen
/// earlier in `choose_export_zip`) in the `x-dtmix-path` header.
#[tauri::command]
async fn write_export_zip(request: Request<'_>, state: State<'_, AppState>) -> Result<(), String> {
    let InvokeBody::Raw(bytes) = request.body() else {
        return Err("Dữ liệu gói đề thi không hợp lệ.".into());
    };
    let encoded = request
        .headers()
        .get("x-dtmix-path")
        .and_then(|v| v.to_str().ok())
        .ok_or("Thiếu đường dẫn lưu gói đề thi.")?;
    let path = percent_decode_str(encoded)
        .decode_utf8()
        .map_err(|_| "Đường dẫn lưu không hợp lệ.")?
        .into_owned();
    if !state.allowed_exports.lock().unwrap().contains(&path) {
        return Err("Vui lòng chọn nơi lưu gói đề thi qua hộp thoại Lưu.".into());
    }

    let path = PathBuf::from(path);
    let mut temp = path.clone().into_os_string();
    temp.push(".part");
    let temp = PathBuf::from(temp);
    std::fs::write(&temp, bytes).map_err(|e| format!("Không ghi được gói đề thi: {e}"))?;
    std::fs::rename(&temp, &path).map_err(|e| {
        let _ = std::fs::remove_file(&temp);
        format!("Không ghi được gói đề thi: {e}")
    })
}

#[tauri::command]
fn open_path(app: AppHandle, path: String) -> Result<(), String> {
    let target = PathBuf::from(&path);
    if !(has_ext(&target, "docx") || has_ext(&target, "zip")) || !target.is_file() {
        return Err("Chỉ mở được tệp Word hoặc gói đề thi đã có trên máy.".into());
    }
    app.opener()
        .open_path(path, None::<&str>)
        .map_err(|e| format!("Không mở được tệp: {e}"))
}

#[tauri::command]
fn reveal_path(app: AppHandle, path: String) -> Result<(), String> {
    let target = PathBuf::from(&path);
    if !target.exists() {
        return Err("Tệp không còn tồn tại.".into());
    }
    app.opener()
        .reveal_item_in_dir(target)
        .map_err(|e| format!("Không mở được thư mục: {e}"))
}

#[tauri::command]
fn open_external_url(app: AppHandle, url: String) -> Result<(), String> {
    let parsed = tauri::Url::parse(&url).map_err(|_| "Liên kết không hợp lệ.")?;
    if parsed.scheme() != "https" {
        return Err("Chỉ cho phép mở liên kết HTTPS an toàn.".into());
    }
    app.opener()
        .open_url(parsed.as_str(), None::<&str>)
        .map_err(|e| format!("Không mở được liên kết: {e}"))
}

#[tauri::command]
async fn fetch_release_info(url: String) -> Result<update::HttpText, String> {
    if url != update::LATEST_RELEASE_API {
        return Err("Địa chỉ kiểm tra cập nhật không hợp lệ.".into());
    }
    update::fetch_text(&url).await
}

#[tauri::command]
async fn install_update(
    app: AppHandle,
    name: String,
    url: String,
    size: u64,
    save_only: bool,
) -> Result<update::InstallResult, String> {
    update::install(&app, &name, &url, size, save_only).await
}

pub fn run() {
    let initial_docx = docx_from_args(std::env::args(), None);

    let app = tauri::Builder::default()
        // Must be registered first: a second launch (e.g. double-clicking
        // another .docx) hands its arguments to the running window.
        .plugin(tauri_plugin_single_instance::init(|app, argv, cwd| {
            match docx_from_args(argv, Some(Path::new(&cwd))) {
                Some(path) => set_pending_docx(app, path),
                None => focus_main_window(app),
            }
        }))
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .manage(AppState {
            pending_docx: Mutex::new(initial_docx),
            ..Default::default()
        })
        .setup(|app| {
            let menu = menu::build(app.handle())?;
            app.set_menu(menu)?;
            app.on_menu_event(|app, event| menu::handle_event(app, event.id().as_ref()));
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            app_info,
            take_pending_docx,
            choose_docx,
            read_docx,
            choose_export_zip,
            write_export_zip,
            open_path,
            reveal_path,
            open_external_url,
            fetch_release_info,
            install_update,
        ])
        .build(tauri::generate_context!())
        .expect("không khởi động được DTMix");

    app.run(|app, event| {
        // macOS delivers files opened from Finder as an event, not as arguments.
        #[cfg(target_os = "macos")]
        if let tauri::RunEvent::Opened { urls } = &event {
            if let Some(path) = urls
                .iter()
                .filter_map(|u| u.to_file_path().ok())
                .find(|p| has_ext(p, "docx"))
            {
                set_pending_docx(app, path);
            }
        }
        let _ = (app, event);
    });
}
