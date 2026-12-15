# Universal Kernel Health 0.2.1

- WebUI gọn hơn trên điện thoại. Trên màn hình rộng, điểm ổn định và biểu đồ nằm cạnh nhau.
- Biểu đồ hiển thị các mốc giá trị, đánh dấu mẫu mới nhất và giữ khoảng trống khi thiếu số đo.
- Giữ thanh chuyển mục khi cuộn nhật ký. Các giá trị cấu hình dài có thêm chỗ để xuống dòng.
- Ẩn số đo cũ khi đọc thất bại và cho phép thử lại với chế độ kiểm tra cơ bản.

Cài đè bản 0.2 rồi khởi động lại. Bản này giữ nguyên cách thu thập dữ liệu và tính điểm.

## Universal Kernel Health 0.2

- Loại thời lượng ngủ bất hợp lý trong mẫu mới và khi đọc nhật ký cũ. Giữ riêng bộ đếm ngủ thành công và thất bại.
- Hiển thị các giai đoạn ngủ hoặc thức gặp lỗi khi kernel công bố bộ đếm.
- Theo dõi nhiệt CPU, GPU và SoC. Tách các mẫu đang sạc, dùng pin, đầy pin và không sạc.
- Phân loại panic, Oops, watchdog, lockup, lỗi Binder và SELinux. Hiển thị trạng thái pstore và tách sự kiện lưu lại khỏi điểm của phiên hiện tại.
- Tính điểm ngủ và nhiệt theo tỷ lệ. Hiển thị độ tin cậy dữ liệu trên WebUI và trong báo cáo xuất.

Cài đè bản 0.1.1 rồi khởi động lại. Một số cảm biến và bộ đếm có thể không có trên máy của bạn.

## Universal Kernel Health 0.1.1

- Thêm kiểm tra cập nhật qua `updateJson` trong trình quản lý root có hỗ trợ.
- Giữ ID module `tb322fc_health` và cơ chế giữ nhật ký khi cài đè.
- Đồng bộ số phiên bản trên WebUI, nút Action và báo cáo xuất.

Nếu đang dùng bản 0.1 hoặc cũ hơn, hãy cài đè ZIP 0.1.1 một lần rồi khởi động lại. Từ bản này, trình quản lý có thể kiểm tra các bản mới qua GitHub.
