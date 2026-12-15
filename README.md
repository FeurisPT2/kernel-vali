# Universal Kernel Health

Module chẩn đoán Android có quyền root. WebUI hiển thị thông tin thiết bị, cảm biến, nhật ký và điểm ổn định kernel. Các phép đo phụ thuộc vào trình điều khiển, quyền đọc và dữ liệu mà máy cung cấp.

## Cài đặt và cập nhật

1. Tải tệp **Universal-Kernel-Health-v…zip** trong mục **Assets** của [bản phát hành mới nhất](https://github.com/FeurisPT2/kernel-vali/releases/latest). Tệp Source code do GitHub tạo không phải gói cài đặt.
2. Cài ZIP trong trình quản lý root tương thích với module KernelSU, sau đó khởi động lại.
3. Mở **Universal Kernel Health** trong danh sách module. WebUI yêu cầu trình quản lý hỗ trợ giao diện KernelSU.

Từ bản 0.1.1, trình quản lý hỗ trợ `updateJson` có thể kiểm tra [manifest](https://raw.githubusercontent.com/FeurisPT2/kernel-vali/main/update.json) và tải bản mới. Các bản cũ cần cài đè thủ công một lần. ID `tb322fc_health` được giữ để nâng cấp tại chỗ.

Nhật ký được lưu trên thiết bị. Nút **Xuất log** tạo báo cáo trong Download. Hãy kiểm tra thông tin thiết bị trong báo cáo trước khi chia sẻ.
