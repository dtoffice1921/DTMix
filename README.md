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

Khung ứng dụng macOS bằng SwiftUI cho ngân hàng câu hỏi Vật lí.

## Mở bằng Xcode

Mở thư mục `MMix` trong Xcode hoặc mở trực tiếp file `Package.swift`. Chọn scheme `MMix`, chọn máy Mac làm đích chạy, rồi bấm Run.

## Trạng thái hiện tại

- Khung cửa sổ macOS và sidebar.
- Các màn hình Tổng quan, Ngân hàng câu hỏi, Nhập Word, Tạo đề, Đề đã tạo và Cài đặt.
- Tổng quan hiển thị số câu hỏi, số đề đã tạo và số câu cần rà soát theo dữ liệu thực tế.
- Mô hình SwiftData cho câu hỏi, phương án, mệnh đề Đúng/Sai, trả lời ngắn, nguồn và đề.
- Màn hình Ngân hàng đã đọc dữ liệu câu hỏi từ SwiftData.
- Màn hình thêm và sửa câu hỏi trắc nghiệm một đáp án.
- Màn hình thêm và sửa câu hỏi Đúng / Sai với bốn mệnh đề.
- Màn hình thêm và sửa câu hỏi trả lời ngắn, giữ nguyên văn đáp án.
- Quản lý danh mục chủ đề theo khối 9–12 và nạp danh mục mặc định.
- Tìm kiếm và lọc câu hỏi theo nội dung, khối, mức độ, dạng câu và trạng thái đáp án.
- Xem trước câu hỏi ở chế độ làm bài, đáp án và đầy đủ; mệnh đề đúng được gạch dưới trong chế độ đáp án.
- Chọn file Word, nhận diện Phần I–III và rà soát trước khi lưu.
- Chỉnh sửa trực tiếp từng bản nháp câu hỏi trước khi lưu vào ngân hàng.
- Nhận diện hình ảnh nhúng và sao chép chúng vào thư viện MMix khi lưu câu.
- Hiển thị hình ảnh đã nhập trong khung xem trước câu hỏi.
- Xuất câu hỏi hiện tại ra Word và PDF từ khung xem trước, giữ hình ảnh theo đúng thứ tự.
- Màn hình Tạo đề với thông tin đề, ma trận theo chủ đề/mức độ/dạng câu và số lượng câu.
- Lưu đề nháp và hiển thị danh sách các đề đã tạo.
- Mở đề nháp để xem số lượng câu phù hợp từng ô ma trận, chọn câu vào đề gốc và khóa đề.
- Khi chọn câu vào đề, MMix lưu ảnh chụp nội dung, đáp án và đường dẫn hình ảnh cùng phiên bản nguồn.
- Với đề đã khóa, có màn hình chuẩn bị trộn mã: chọn số mã, mã bắt đầu và xem trước thứ tự câu bằng xáo trộn xác định.
- Ma trận và câu trong đề gốc đã có thông tin Phần I, Phần II hoặc Phần III; chế độ xem trước có thể xáo trộn riêng trong từng phần.
- Mỗi dòng ma trận có thể đặt điểm/câu; đề gốc hiển thị tổng điểm theo các câu đã chọn.
- Có thể xuất mã đầu tiên trong bản xem trước ra PDF theo thứ tự Phần I–III.
- Có thể xuất toàn bộ mã đề và đáp án riêng ra PDF hoặc Word; hình ảnh được lấy từ đề gốc khi có file.

Bước tiếp theo là kiểm thử thực tế trên Xcode với bộ câu hỏi mẫu và hoàn thiện các quy tắc định dạng đặc thù của từng trường.
