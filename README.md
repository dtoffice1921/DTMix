# MMix

MMix là ứng dụng macOS chuyên **trộn đề trắc nghiệm từ file Word**, theo quy trình ngắn gọn:

1. Chọn đề gốc `.docx`.
2. Kiểm tra cấu trúc Phần I, Phần II và Phần III.
3. Chọn mã bắt đầu và số lượng mã đề.
4. Tạo các mã đề, sau đó xuất đề và đáp án.

MMix không còn dùng ma trận, đặc tả hay ngân hàng câu hỏi trong luồng chính. Các phần quản lý câu hỏi cũ vẫn được giữ trong mã nguồn để tránh mất dữ liệu, nhưng không còn là màn hình khởi động.

File `.doc` đời cũ cần được lưu lại thành `.docx` trước khi nạp.

## Nguyên tắc học theo TNMix

- Nhận diện phần theo `PHẦN I`, `PHẦN II`, `PHẦN III`, `PHẦN IV`.
- Nhận diện câu theo `Câu 1.` hoặc `Question 1.`.
- Nhận diện phương án Phần I bằng `A.`, `B.`, `C.`, `D.`.
- Nhận diện mệnh đề Phần II bằng `a)`, `b)`, `c)`, `d)`.
- Phần III giữ đáp án dạng chữ in hoa và số thô, ví dụ `A. 22,4`; không thêm đơn vị hoặc sai số.
- Có bốn chế độ trộn cho từng phần: không trộn, trộn câu, trộn đáp án, trộn cả câu và đáp án.
- Có thể giữ nguyên vị trí một phần bằng tùy chọn giữ thứ tự phần.
- Không tải file lên máy chủ, không gọi API và không yêu cầu Internet.
- Đáp án được xuất thành bảng Excel `.xlsx`, với mã đề theo cột và câu hỏi theo hàng.

## Đóng gói và kiểm thử

- Chạy test hồi quy:
  `swift test --disable-sandbox`
- Biên dịch ứng dụng:
  `swift build --disable-sandbox`
- Tạo gói ứng dụng macOS (`MMix.app` bản release):
  `./build-app.sh`
- Hoặc mở thư mục `MMix` / `Package.swift` bằng Xcode và chạy scheme `MMix`.

## Kiến trúc hiện tại

- Luồng chính dùng `MixerWorkspaceView`, `WordImportService`, `MixingEngine`, `ImportedDraftEditorView`, `WordDocumentQuickLookView` và `MixerExportService` (xuất gói `.docx` từng mã, đề gộp, bảng đáp án `.xlsx` và mã QR TNMaker).
- Các mô hình SwiftData và màn hình Ngân hàng câu hỏi cũ (`Models.swift`, `ExamBuilderView.swift`, `QuestionBankView`, `QuestionExportService.swift`...) vẫn được giữ lại trong `Sources/MMix/` để tương thích dữ liệu tham chiếu, không còn là màn hình khởi động mặc định.
