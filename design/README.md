# PlanteraGo – Logo & Icon

**Logo:** máy bay bay vòng quanh quả cầu trắng, ba người đeo balo cùng đi trên một con đường dẫn tới ghim điểm đến, đặt trên nền xanh dương. Nghĩa là cả nhóm cùng lên lịch và đi chung một hành trình.

| Màu | Hex | Dùng cho |
|---|---|---|
| Sky | `#1AA6FF` | Đầu gradient (góc trên trái) |
| Blue | `#0066FA` | Giữa gradient, màu splash native |
| Deep | `#0044F2` | Cuối gradient (góc dưới phải) |

## File gốc
- `source/logo_reference.webp`: logo đã duyệt (ô xanh + hình trắng)
- `logo/logo_background.svg`: lớp nền adaptive, dạng vector (canvas 108×108)
- `logo/logo_foreground.png`: lớp trước 1080×1080, **do script sinh ra** từ ảnh gốc. Phần trắng giữ nguyên; người và ghim màu xanh được khoét trong suốt để lộ nền. Hình nằm trong vùng an toàn 66dp.

## Đã sinh ra
- Android adaptive icon: `res/mipmap-anydpi-v26/ic_launcher(_round).xml`
  - nền: `res/drawable/ic_launcher_background.xml` (vector)
  - trước + monochrome (icon theo theme Android 13+): `res/drawable-*dpi/ic_launcher_foreground.png`
- Android legacy icon: `res/mipmap-*/ic_launcher.png`, `ic_launcher_round.png`
- iOS: `AppIcon.appiconset/*`, `LaunchImage.imageset/*`
- Splash: Android 12+ (`values-v31/styles.xml`), Android 7–11 (`drawable/launch_background.xml`), iOS `LaunchScreen.storyboard`, rồi màn hình splash Flutter `lib/features/splash/`
- `export/`: ảnh Play Store 512px và ảnh xem trước từng lớp

## Sinh lại
```powershell
$env:NODE_PATH="D:\Claude-Temp\icon-tools\node_modules"; node design/render_icons.js
```
(Cần `sharp`: `npm install sharp@0.33.5` trong `D:\Claude-Temp\icon-tools`.)
Khi thay ảnh logo gốc, sửa `ART` (khung chứa hình trắng, tính bằng px) trong `render_icons.js`. Khi đổi nền, sửa cả `logo_background.svg` lẫn `ic_launcher_background.xml`.
