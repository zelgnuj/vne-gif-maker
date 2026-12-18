# Vendor/ffmpeg

Bản ffmpeg 9.0.1 tối giản, build tĩnh (arm64, macOS 14+) kèm dav1d 1.5.5 (giải mã AV1 bằng phần mềm), chỉ dùng thư viện hệ thống. `build.sh` nhúng nó vào app.
Nguồn: https://ffmpeg.org/releases/ffmpeg-9.0.1.tar.xz (sha256 cf38e0e28c7e5605942c4a77755349b0145804a397af37eb1fb4c77cb237f635), giấy phép GPLv2+.

Build lại (đúng cấu hình của bản đang nhúng, kể cả danh sách bộ giải mã/bộ lọc):
```bash
# dav1d 1.5.5 (https://code.videolan.org/videolan/dav1d): meson setup build --buildtype=release --default-library=static \
#   -Denable_tools=false -Denable_tests=false -Dc_args=-mmacosx-version-min=14.0 -Dc_link_args=-mmacosx-version-min=14.0 \
#   --prefix=$DAV1D && ninja -C build install
Vendor/build-ffmpeg.sh <thư-mục-mã-nguồn-ffmpeg> $DAV1D
```
`ffmpeg -version` của bản nhúng in ra toàn bộ cấu hình để đối chiếu.

# Vendor/gifsicle

gifsicle 1.96 (https://www.lcdf.org/gifsicle/gifsicle-1.96.tar.gz,
sha256 fd23d279681a6dfe3c15264e33f344045b3ba473da4d19f49e67a50994b077fb), GPLv2.
Dùng cho bước tối ưu/nén có mất mát khi GIF vượt giới hạn dung lượng.

```bash
./configure --disable-gifview --disable-gifdiff CFLAGS="-O2 -mmacosx-version-min=14.0" LDFLAGS="-mmacosx-version-min=14.0"
make && cp src/gifsicle <repo>/Vendor/gifsicle
```
