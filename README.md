# DTMix – Trộn đề trắc nghiệm từ file Word (.docx)

**DTMix** là ứng dụng desktop ngoại tuyến (hoạt động không cần Internet) hỗ trợ giáo viên trộn đề kiểm tra/đề thi từ tệp Microsoft Word (`.docx`) chuẩn cấu trúc GDPT 2018 cho **Windows** và **macOS**, giữ nguyên công thức Toán/Lý/Hóa (OMML & MathType), hình ảnh, bảng biểu và xuất trọn gói **Word + Đáp án Excel + mã QR TNMaker**.

---

## Tải về sử dụng ngay (Dành cho bạn bè & giáo viên)

Vào mục **[Releases](https://github.com/dtoffice1921/DTMix/releases/latest)** để tải bản phù hợp với máy tính của bạn:

- **Windows 10/11 (64-bit)**:
  - `DTMix.Setup.<phiên bản>.exe` — Bộ cài đặt có shortcut Desktop / Start Menu.
  - `DTMix.<phiên bản>.exe` — Bản chạy trực tiếp (Portable), không cần cài đặt.
  - *(DTMix dùng Microsoft Edge WebView2 có sẵn trên Windows 10/11. Nếu máy chưa có, bộ cài sẽ tự cài thêm; bản Portable thì cần máy đã có WebView2.)*
  - *(Lưu ý: Nếu Windows Defender SmartScreen hiện cảnh báo do app chưa ký số, chọn **More info** → **Run anyway**.)*
- **macOS 11 Big Sur trở lên, đã cập nhật Safari 16.4+ (Apple Silicon M1–M4 và Intel)**:
  - `DTMix-<phiên bản>-universal-mac.zip` — Giải nén và kéo `DTMix.app` vào thư mục **Applications**.
  - *(Lưu ý: Lần đầu mở nếu macOS báo app từ nhà phát triển chưa xác định, nhấn **Chuột phải → Open**, hoặc chạy `xattr -cr /Applications/DTMix.app`.)*

Từ bản chạy trên **Tauri**, bộ cài nhỏ hơn nhiều so với các bản Electron trước (75–100 MB), vì DTMix dùng trình duyệt có sẵn của hệ điều hành thay vì mang theo cả Chromium.

---

## Quy trình trộn đề 4 bước

1. **Chọn đề Word (`.docx`)**: Kéo thả hoặc chọn tệp `.docx` *(tệp `.doc` đời cũ cần mở trong Word và Lưu dưới dạng `.docx`)*.
2. **Kiểm tra nhanh câu hỏi & đáp án**:
   - Hỗ trợ `PHẦN I` (Trắc nghiệm 4 lựa chọn `A. B. C. D.`), `PHẦN II` (Đúng/Sai `a) b) c) d)`), `PHẦN III` (Trả lời ngắn `Đáp án: ...`) và `PHẦN IV` / `B. TỰ LUẬN`.
   - Đáp án đúng được đánh dấu bằng **gạch chân** hoặc **tô màu đỏ** trong file Word gốc; có thể chỉnh sửa trực tiếp hoặc tách câu bị dính ngay trên giao diện.
3. **Thiết lập mã đề**: Chọn mã bắt đầu, số mã đề, quy tắc trộn từng phần (`0`: giữ nguyên, `1`: chỉ xáo câu hỏi, `2`: chỉ xáo đáp án, `3`: xáo cả câu & đáp án) và chế độ tự động dàn gọn **≤ 4 trang A4** (`13pt → 12pt`; đề quá dài để vừa 4 trang được giữ ở 13pt).
4. **Xuất gói đề thi (`_TNMaker.zip`)**:
   - `Đề gộp tất cả các mã đề.docx` *(mã đề có số trang lẻ được chèn thêm 1 trang trống phía sau, để khi in 2 mặt mã sau không nằm ở mặt lưng của mã trước)*
   - Từng file `Mã đề XXXX.docx` riêng lẻ
   - `Đáp án.xlsx`
   - `QRCode_TNMaker.png` để quét chấm bài qua TNMaker

---

## Cấu trúc mã nguồn

- [`DTMix-Desktop/`](./DTMix-Desktop) — Phiên bản đa nền tảng **Windows & macOS** chạy trên [Tauri 2](https://tauri.app):
  - `src/core/` — Lõi TypeScript: đọc đề Word, trộn đề, xuất Word/Excel/QR (`jszip`, `sax`, `qrcode`, `pako`). Chạy ngay trong giao diện, không cần Node.js.
  - `src/renderer/` — Giao diện; `tauriBridge.ts` nối giao diện với phần Rust.
  - `src-tauri/` — Phần Rust: hộp thoại chọn/lưu tệp, đọc/ghi tệp, mở tệp & thư mục, menu, mở tệp `.docx` bằng double-click, kiểm tra và tải bản cập nhật.
- [`Sources/`](./Sources) & [`Tests/`](./Tests) — Phiên bản Swift/macOS gốc (đã được sao lưu tại nhánh `backup/swift-macos` và tag `swift-backup-2026-12-02`).

### Tự biên dịch từ mã nguồn (`DTMix-Desktop`)

Yêu cầu **Node.js >= 22** và **[Rust](https://rustup.rs)** (bản stable). Trên Windows cần thêm *Visual Studio Build Tools* (C++); trên macOS cần *Xcode Command Line Tools*; trên Linux cần các gói trong [hướng dẫn của Tauri](https://tauri.app/start/prerequisites/).

```bash
cd DTMix-Desktop
npm install
npm test           # Biên dịch & chạy các bộ kiểm thử lõi
npm start          # Mở ứng dụng ở chế độ phát triển
npm run pack:mac   # Đóng gói bản macOS universal (.app) — cần chạy trên máy Mac
npm run pack:win   # Đóng gói bộ cài Windows (.exe) — cần chạy trên Windows
```

Bộ cài Windows được GitHub Actions tự build ([`.github/workflows/dtmix-desktop.yml`](./.github/workflows/dtmix-desktop.yml)) mỗi khi `DTMix-Desktop/` thay đổi; tệp build nằm trong mục *Artifacts* của lượt chạy. Bản macOS được build trên máy Mac bằng `npm run pack:mac`.

### Phát hành phiên bản cập nhật mới cho người dùng

Ứng dụng kiểm tra phiên bản mới qua GitHub Releases (`/repos/dtoffice1921/DTMix/releases/latest`). Để phát hành bản mới (ví dụ `2.1.0`):

1. Tăng `"version"` trong `DTMix-Desktop/package.json` lên `"2.1.0"` và đẩy lên `main`.
2. Tạo và đẩy tag `v2.1.0` (`git tag v2.1.0 && git push origin v2.1.0`).
3. GitHub Actions build bản Windows rồi tạo một **bản nháp** Release `v2.1.0` có sẵn `DTMix.Setup.2.1.0.exe` và `DTMix.2.1.0.exe`.
4. Trên máy Mac, từ đúng tag đó, build bản macOS và thêm vào bản nháp (cần thêm target `aarch64-apple-darwin` và `x86_64-apple-darwin` bằng `rustup target add`):

   ```bash
   cd DTMix-Desktop
   npm run pack:mac
   ditto -c -k --sequesterRsrc --keepParent \
     src-tauri/target/universal-apple-darwin/release/bundle/macos/DTMix.app \
     DTMix-2.1.0-universal-mac.zip
   gh release upload v2.1.0 DTMix-2.1.0-universal-mac.zip
   ```

5. Kiểm tra bản nháp đã có đủ 3 tệp, viết ghi chú phát hành và bấm **Publish release**. Người dùng đang mở DTMix chỉ cần nhấn **Cập nhật** trên thanh tiêu đề để tải và cài bản mới.

---

*Created by Van Loi Nguyen*
