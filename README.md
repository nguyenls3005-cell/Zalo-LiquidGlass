# ZaloLiquidGlass (v5.4.0)

- **Chuyển hình nền toàn app lên `UIWindow`:** Không còn chèn `UIImageView` vào mọi VC gây che trắng/trống toàn màn hình.
- **Ép trong suốt 100% ở `setBackgroundColor:`:** Mọi ô trong danh sách Chat và Settings đều trong suốt đồng bộ, không bị xen kẽ ô trắng.
- **Khóa đa nhiệm chỉ chạy khi vào Background:** Chụp màn hình, mở Control Center hay Photo Picker không bao giờ bị dính lớp mờ làm đơ app.
- **Tin nhắn Liquid Glass:** Kiểm tra cả `parentViewController` để nhận diện đúng khung Chat và phủ `UIGlassEffectStyleClear` có viền sáng iOS 26.
