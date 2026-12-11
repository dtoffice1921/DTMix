# DTMix – Trộn đề trắc nghiệm từ file Word (.docx)

**DTMix** là ứng dụng desktop ngoại tuyến (hoạt động không cần Internet) hỗ trợ giáo viên trộn đề kiểm tra/đề thi từ tệp Microsoft Word (`.docx`) chuẩn cấu trúc GDPT 2018 cho **Windows** và **macOS**, giữ nguyên công thức Toán/Lý/Hóa (OMML & MathType), hình ảnh, bảng biểu và xuất trọn gói **Word + Đáp án Excel + mã QR TNMaker**.

---

## Tải về sử dụng ngay (Dành cho bạn bè & giáo viên)

Vào mục **[Releases](https://github.com/dtoffice1921/DTMix/releases/latest)** để tải bản phù hợp với máy tính của bạn:

- **Windows (64-bit)**:
  - `DTMix Setup 2.0.1.exe` — Bộ cài đặt có shortcut Desktop / Start Menu.
  - `DTMix 2.0.1.exe` — Bản chạy trực tiếp (Portable), không cần cài đặt.
  - *(Lưu ý: Nếu Windows Defender SmartScreen hiện cảnh báo do app chưa ký số, chọn **More info** → **Run anyway**.)*
- **macOS (Apple Silicon M1/M2/M3/M4)**:
  - `DTMix-2.0.1-arm64-mac.zip` — Giải nén và kéo `DTMix.app` vào thư mục **Applications**.
  - *(Lưu ý: Lần đầu mở nếu macOS báo app từ nhà phát triển chưa xác định, nhấn **Chuột phải → Open**, hoặc chạy `xattr -cr /Applications/DTMix.app`.)*

---

## Quy trình trộn đề 4 bước

1. **Chọn đề Word (`.docx`)**: Kéo thả hoặc chọn tệp `.docx` *(tệp `.doc` đời cũ cần mở trong Word và Lưu dưới dạng `.docx`)*.
2. **Kiểm tra nhanh câu hỏi & đáp án**:
   - Hỗ trợ `PHẦN I` (Trắc nghiệm 4 lựa chọn `A. B. C. D.`), `PHẦN II` (Đúng/Sai `a) b) c) d)`), `PHẦN III` (Trả lời ngắn `Đáp án: ...`) và `PHẦN IV` / `B. TỰ LUẬN`.
   - Đáp án đúng được đánh dấu bằng **gạch chân** hoặc **tô màu đỏ** trong file Word gốc; có thể chỉnh sửa trực tiếp hoặc tách câu bị dính ngay trên giao diện.
3. **Thiết lập mã đề**: Chọn mã bắt đầu, số mã đề, quy tắc trộn từng phần (`0`: giữ nguyên, `1`: chỉ xáo câu hỏi, `2`: chỉ xáo đáp án, `3`: xáo cả câu & đáp án) và chế độ tự động dàn gọn **≤ 4 trang A4** (`13pt → 12pt`).
4. **Xuất gói đề thi (`_TNMaker.zip`)**:
   - `Đề gộp tất cả các mã đề.docx`
   - Từng file `Mã đề XXXX.docx` riêng lẻ
   - `Đáp án.xlsx`
   - `QRCode_TNMaker.png` để quét chấm bài qua TNMaker

---

## Cấu trúc mã nguồn

- [`DTMix-Desktop/`](./DTMix-Desktop) — Phiên bản đa nền tảng **Windows & macOS** (Electron + TypeScript + `jszip` + `sax` + `qrcode`).
- [`Sources/`](./Sources) & [`Tests/`](./Tests) — Phiên bản Swift/macOS gốc (đã được sao lưu tại nhánh `backup/swift-macos` và tag `swift-backup-2026-12-02`).

### Tự biên dịch từ mã nguồn (`DTMix-Desktop`)

Yêu cầu **Node.js >= 22**:

```bash
cd DTMix-Desktop
npm install
npm test          # Biên dịch & chạy 7 bộ kiểm thử lõi
npm start         # Mở ứng dụng Electron ở chế độ phát triển
npm run pack:mac  # Đóng gói bản macOS (.app / .zip)
npm run pack:win  # Đóng gói bản Windows (.exe Setup & Portable)
```

### Phát hành phiên bản cập nhật mới cho người dùng

Ứng dụng kiểm tra phiên bản mới qua GitHub Releases (`/repos/dtoffice1921/DTMix/releases/latest`). Để phát hành bản mới (ví dụ `2.0.1`):

1. Tăng `"version"` trong `DTMix-Desktop/package.json` lên `"2.0.1"`.
2. Chạy `npm run pack:mac` và `npm run pack:win` để tạo bộ cài mới trong `DTMix-Desktop/release/`.
3. Tạo GitHub Release tag `v2.0.1` và đính kèm:
   - `DTMix Setup 2.0.1.exe`
   - `DTMix 2.0.1.exe`
   - `DTMix-2.0.1-arm64-mac.zip`
4. Người dùng đang mở DTMix chỉ cần nhấn **Cập nhật** trên thanh tiêu đề để tải và cài bản mới.

---

*Created by Van Loi Nguyen*
