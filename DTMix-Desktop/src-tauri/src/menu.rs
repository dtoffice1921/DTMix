use tauri::menu::{Menu, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::{AppHandle, Emitter, Wry};

const OPEN_DOCX: &str = "open_docx";
const CHECK_UPDATE: &str = "check_update";

pub fn build(app: &AppHandle) -> tauri::Result<Menu<Wry>> {
    let open = MenuItemBuilder::with_id(OPEN_DOCX, "Mở đề Word (.docx)...")
        .accelerator("CmdOrCtrl+O")
        .build(app)?;
    let check_update = MenuItemBuilder::with_id(CHECK_UPDATE, "Kiểm tra cập nhật...").build(app)?;

    #[cfg(target_os = "macos")]
    {
        use tauri::menu::AboutMetadataBuilder;

        let about = AboutMetadataBuilder::new()
            .name(Some("DTMix"))
            .version(Some(app.package_info().version.to_string()))
            .copyright(Some("Created by Van Loi Nguyen"))
            .build();
        let app_menu = SubmenuBuilder::new(app, "DTMix")
            .about_with_text("Giới thiệu DTMix", Some(about))
            .separator()
            .item(&check_update)
            .separator()
            .hide_with_text("Ẩn DTMix")
            .hide_others_with_text("Ẩn các cửa sổ khác")
            .show_all_with_text("Hiện tất cả")
            .separator()
            .quit_with_text("Thoát DTMix")
            .build()?;
        let file = SubmenuBuilder::new(app, "Tệp")
            .item(&open)
            .separator()
            .close_window_with_text("Đóng cửa sổ")
            .build()?;
        // Needed on macOS for Cmd+C / Cmd+V / Cmd+Z to work in text fields.
        let edit = SubmenuBuilder::new(app, "Chỉnh sửa")
            .undo_with_text("Hoàn tác")
            .redo_with_text("Làm lại")
            .separator()
            .cut_with_text("Cắt")
            .copy_with_text("Sao chép")
            .paste_with_text("Dán")
            .select_all_with_text("Chọn tất cả")
            .build()?;
        let window = SubmenuBuilder::new(app, "Cửa sổ")
            .minimize_with_text("Thu nhỏ")
            .fullscreen_with_text("Toàn màn hình")
            .build()?;
        MenuBuilder::new(app)
            .items(&[&app_menu, &file, &edit, &window])
            .build()
    }

    #[cfg(not(target_os = "macos"))]
    {
        let file = SubmenuBuilder::new(app, "Tệp")
            .item(&open)
            .item(&check_update)
            .separator()
            .quit_with_text("Thoát")
            .build()?;
        MenuBuilder::new(app).item(&file).build()
    }
}

pub fn handle_event(app: &AppHandle, id: &str) {
    let event = match id {
        OPEN_DOCX => "dtmix://menu-open",
        CHECK_UPDATE => "dtmix://menu-check-update",
        _ => return,
    };
    let _ = app.emit(event, ());
}
