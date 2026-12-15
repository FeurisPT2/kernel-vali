# Universal Kernel Health

Module chẩn đoán Android có quyền root. WebUI hiển thị thông tin thiết bị, cảm biến, nhật ký và điểm ổn định kernel. Các phép đo phụ thuộc vào trình điều khiển, quyền đọc và dữ liệu mà máy cung cấp.

## Cài đặt và cập nhật

1. Tải tệp **Universal-Kernel-Health-v…zip** trong mục **Assets** của [bản phát hành mới nhất](https://github.com/FeurisPT2/kernel-vali/releases/latest). Tệp Source code do GitHub tạo không phải gói cài đặt.
2. Cài ZIP trong trình quản lý root tương thích với module KernelSU, sau đó khởi động lại.
3. Mở **Universal Kernel Health** trong danh sách module. WebUI yêu cầu trình quản lý hỗ trợ giao diện KernelSU.

Từ bản 0.1.1, trình quản lý hỗ trợ `updateJson` có thể kiểm tra [manifest](https://raw.githubusercontent.com/FeurisPT2/kernel-vali/main/update.json) và tải bản mới. Các bản cũ cần cài đè thủ công một lần. ID `tb322fc_health` được giữ để nâng cấp tại chỗ.

Nhật ký được lưu trên thiết bị. Nút **Xuất log** tạo báo cáo trong Download. Hãy kiểm tra thông tin thiết bị trong báo cáo trước khi chia sẻ.

## Đọc điểm và cảnh báo

WebUI dùng tối đa 72 mẫu trong lần khởi động hiện tại. Khởi động chiếm 20 điểm, lỗi kernel 25 điểm, I/O 15 điểm, GPU và module mỗi mục 10 điểm. Chế độ ngủ được tối đa 10 điểm theo tỷ lệ thành công tích lũy. Nhiệt được tối đa 10 điểm theo tỷ lệ mẫu có mức giới hạn dưới 3. Điểm được quy về thang 100 trên các mục đo được. Khi thiếu toàn bộ mẫu dmesg, WebUI chỉ hiển thị điểm thành phần.

Độ tin cậy là chỉ số tham khảo về dữ liệu, không phải xác suất máy ổn định. Module nhân tổng trọng số có dữ liệu với tỷ lệ mẫu có dmesg và hệ số tăng dần từ 0 đến 1 trong ba mẫu có dmesg đầu tiên. Nếu có số lần ngủ nhưng phát hiện thời lượng sai, trọng số dùng cho độ tin cậy giảm 5 điểm. Điểm ổn định được gắn nhãn tạm tính khi độ tin cậy dưới 80% hoặc có ít hơn ba mẫu dmesg.

Mục Chẩn đoán hiển thị nhiệt độ cao nhất của từng nhóm cảm biến đọc được. Mỗi dòng theo trạng thái sạc gồm nhiệt độ pin cao nhất và số mẫu bị giới hạn nhiệt từ mức 3 trên tổng số mẫu có số đo. Hai số liệu này không nhất thiết xảy ra cùng lúc. Các nhóm lỗi trong log được nhận diện bằng mẫu văn bản và có thể lặp lại. Dữ liệu pstore hoặc last_kmsg có thể thuộc lần khởi động trước.

## Mã nguồn

- [src/](src/) chứa các script Android, bộ lọc AWK và thông tin module.
- [src/webroot/](src/webroot/) chứa giao diện WebUI.
- [tests/](tests/) chứa các bài kiểm thử ngoại tuyến dùng dữ liệu mô phỏng.

### Kiểm thử và đóng gói

Chạy từ thư mục gốc của repo bằng shell trên Linux hoặc Git Bash. Các bài thử không cần kết nối thiết bị.

```sh
sh tests/tb322fc_builder.sh
sh tests/tb322fc_logs.sh
sh tests/universal_sensors.sh
python3 build.py
```

Trên Windows có thể dùng `py -3 build.py`. Script chỉ dùng thư viện chuẩn Python và ghi ZIP cài đặt vào `dist/`. Khi phát hành bản mới, đồng bộ phiên bản trong [module.prop](src/module.prop) và [update.json](update.json), tăng `versionCode`, cập nhật đường dẫn ZIP và [changelog](CHANGELOG.md).
