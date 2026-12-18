<div align="center">
  <img src="https://raw.githubusercontent.com/nguyenls3005-cell/Zalo-LiquidGlass/refs/heads/main/IMG_0464.png" />
</div>

# ZaloLiquidGlass
Tweak ZaloLiquidGlass (⁠com.custom.zaloliquidglass⁠) dành cho Zalo (⁠vn.com.vng.zingalo⁠) trên iOS / iPadOS (build bằng Theos, scheme ⁠rootless⁠, kiến trúc ⁠arm64⁠). Mang giao diện kính trong suốt phong cách Liquid Glass iOS 26 cùng loạt công cụ tùy biến giao diện, riêng tư, âm thanh, ghi âm cuộc gọi và sao lưu dữ liệu.
# Ngôn ngữ 
￼ Objective-C (⁠Tweak.m⁠, ⁠ZolaPush.m⁠) — Phần lõi tweak, giao diện Liquid Glass, Menu Cài đặt, quản lý hình nền, font chữ, ghi âm cuộc gọi, sao lưu Google Drive / offline và xử lý push notification.
￼ C (⁠fishhook.c⁠, ⁠fishhook.h⁠) — Rebinding symbol runtime cho ⁠AudioUnitSetProperty⁠, ⁠AudioUnitInitialize⁠, ⁠AudioUnitRender⁠ phục vụ ghi âm cuộc gọi (tương thích ⁠__DATA_CONST⁠ trên iOS mới).
￼ Logos (⁠Tweak.x⁠) — Hook cú pháp Theos (⁠internal⁠ generator).
￼ Makefile (⁠Makefile⁠) & YAML (⁠.github/workflows/build.yml⁠) — Cấu hình build Theos ⁠rootless⁠ và CI GitHub Actions.
￼ Frameworks liên kết: ⁠Foundation⁠, ⁠Security⁠, ⁠UIKit⁠, ⁠QuartzCore⁠, ⁠PhotosUI⁠, ⁠AuthenticationServices⁠, ⁠UniformTypeIdentifiers⁠, ⁠CoreLocation⁠, ⁠UserNotifications⁠, ⁠AVFoundation⁠, ⁠CallKit⁠, ⁠AudioToolbox⁠, ⁠CoreMedia⁠, ⁠CoreText⁠ và thư viện nén ⁠zlib⁠ (⁠-lz⁠).
# Tính năng chính
# Giao diện & Liquid Glass
￼ 1. **Cụm nút kính Header** iOS 26 — Phủ nền kính trong suốt cho nút trên thanh điều hướng, tự nhận diện và tránh chồng lớp kính kép lên nút có sẵn (như nút ⁠Search⁠).
￼ 2. **Tin nhắn Liquid Glass** — Chuyển bong bóng chat sang hiệu ứng kính trong suốt có viền sáng.
￼ 3. **Hiện / Ẩn tên trên Dock** — Gọn thanh tab bar chỉ hiển thị icon khi tắt nhãn chữ.
￼ 4. **Tắt Liquid Glass** — Quay về giao diện gốc của Zalo (cần mở lại app).**
￼ 5. **Đổi font chữ (Nhập từ ngoài)** — Chọn file font ⁠.ttf⁠, ⁠.otf⁠ hoặc ⁠.ttc⁠ từ ứng dụng Tệp (⁠UIDocumentPickerViewController⁠), đăng ký bằng ⁠CoreText⁠ (⁠CTFontManagerRegisterFontsForURL⁠), tự bỏ qua font icon/emoji để không lỗi ô vuông ⁠□□□⁠. Hỗ trợ khôi phục font mặc định.
# Hình nền (Background)
￼ * **Hình nền khung Chat & Hình nền toàn App — Đưa hình nền lên ⁠UIWindow⁠ đồng bộ, không bị che trắng các ô danh sách.
￼ Làm mờ nhẹ hình nền — Giúp chữ và tin nhắn dễ đọc hơn trên nền ảnh.**
# Ẩn bớt Tab trên Dock
￼ Tùy chọn ẩn riêng lẻ từng tab: Danh bạ (Contacts), Khám phá (Discovery) và Nhật ký (Newsfeed).
# Tiện ích & Riêng tư
￼ 1. Làm mờ khi ra đa nhiệm — Che nội dung chat khi vuốt App Switcher / vào nền.
￼ 2. Xác nhận trước khi gọi — Hỏi xác nhận trước khi bấm gọi thoại hoặc gọi video trong chat.
￼ 3. Xem tin nhắn thu hồi (Anti-Recall) — Giữ lại tin nhắn bị thu hồi kèm tùy chọn chỉnh độ mờ tin nhắn thu hồi.
￼ 4. Chế độ Ghost Mode — Ẩn trạng thái Đã xem, Đang nhập và Online.
￼ 5. Âm thanh thông báo & Nhạc chuông cuộc gọi — Nhập file âm thanh hoặc trích xuất audio từ video (⁠.mp4⁠ / ⁠.mov⁠) qua ⁠PhotosPicker⁠ / Tệp.
￼ 6. Ghi âm cuộc gọi & Danh sách bản ghi — Bắt PCM từ ⁠AudioUnitRender⁠ (bus ⁠1⁠ mic và bus ⁠0⁠ âm thanh cuộc gọi), hỗ trợ buffer non-interleaved/interleaved và lưu thành file ⁠.wav⁠ stereo 48 kHz ngay trong máy.
￼ 7. Tùy chọn zCloud — Mở khoá zCloud , Gửi ảnh Original , gửi file 10gb miễn phí.
# Sao lưu & Khôi phục (Google Drive / Tệp Offline)
￼ 1. Đăng nhập Google Drive & Sao lưu ngay / Tự động liên tục.
￼ 2. Tái sử dụng 1 thư mục ⁠ZaloLiquidGlass_Backup⁠ (cache ID thư mục), tự dọn các file ⁠.zip⁠ sao lưu cũ bên trong sau khi tải lên thành công thay vì tạo thêm nhiều folder trùng lặp.
￼ 3. Tăng tốc tải lên — Gửi trực tiếp 1 lượt (⁠PUT⁠) cho bản backup ⁠<= 128 MB⁠, chia chunk ⁠32 MB⁠ trên hàng đợi ⁠QOS_CLASS_USER_INITIATED⁠ cho file lớn hơn.
￼ 4. Chạy nền (Location Service) — Hỗ trợ giữ tiến trình sao lưu chạy ngầm khi thoát app.
￼ 5. Xuất / Nhập file ⁠.zip⁠ trực tiếp — Sao lưu và khôi phục dữ liệu không cần Google Drive.
# Thông số & Gỡ lỗi
￼ Hiện RAM — Hiển thị lượng RAM đang dùng (MB) và tiến độ backup gọn ở mép trên cùng (không đè lên nút ⁠Search⁠).
￼ Sao chép Log Debug — Xem và copy nhanh log chẩn đoán (gồm ⁠CALLREC_INSTALL⁠, ⁠CALLREC_SAVE⁠, ⁠DRIVE_FOLDER⁠, ⁠DRIVE_CLEAN⁠, v.v.).
# Cấu trúc dự án
ZaloLiquidGlass/
├── .github/workflows/build.yml   # GitHub Actions build workflow.
├── Makefile                      # Cấu hình build Theos (rootless, arm64).
├── control                       # Metadata gói Debian/Cydia/Sileo.
├── ZaloLiquidGlass.plist         # Filter bundle ID: vn.com.vng.zingalo.
├── Tweak.x                       # Hooks Logos.
├── Tweak.m                       # Mã nguồn chính (UI, Font, CallRecorder, Drive Backup...).
├── ZolaPush.m                    # Hỗ trợ xử lý push notification.
├── fishhook.h / fishhook.c       # Rebinding symbol Mach-O cho AudioUnit.
└── README.md

Credits
1. LSNguyen: người làm dự án .
2. Vịt Zời: test app , hỗ trợ
3. FadedRK : Fix thông báo , fix lỗi "You've got new notification" khi dùng Zalo iPA
4. Cộng đồng LSNguyen : hỗ trợ
