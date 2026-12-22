#!/usr/bin/env bash
# Chép phần máy chủ Metal của Syphon-Framework (BSD-3) vào Packages/Vendor/Syphon (TX.1 PR 3, Phuoc duyệt 2026-12-23).
#
#   scripts/cap-nhat-syphon.sh [commit]
#
# Không có tệp nhị phân: tải mã nguồn ở commit ghim, chép đúng danh sách tệp dưới đây, áp hai chỗ sửa ghi ở
# Packages/Vendor/Syphon/README.md. Đổi commit thì chạy lại, đọc `git diff`, dựng và test trên Mac rồi mới đẩy.
set -euo pipefail

COMMIT="${1:-f4761677a45b8034a3c2069ec0f3d2553da81fba}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/Packages/Vendor/Syphon/Sources/Syphon/Syphon"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

FILES=(
  SyphonCFMessageReceiver.h SyphonCFMessageReceiver.m SyphonCFMessageSender.h SyphonCFMessageSender.m
  SyphonClientBase.h SyphonClientBase.m SyphonClientConnectionManager.h SyphonClientConnectionManager.m
  SyphonDispatch.c SyphonDispatch.h SyphonMessageQueue.h SyphonMessageQueue.m SyphonMessageReceiver.h
  SyphonMessageReceiver.m SyphonMessageSender.h SyphonMessageSender.m SyphonMessaging.h SyphonMessaging.m
  SyphonMetalServer.h SyphonMetalServer.m SyphonPrivate.h SyphonPrivate.m SyphonServerBase.h SyphonServerBase.m
  SyphonServerConnectionManager.h SyphonServerConnectionManager.m SyphonServerDirectory.h SyphonServerDirectory.m
  SyphonServerMetalTypes.h SyphonServerRendererMetal.h SyphonServerRendererMetal.m SyphonSubclassing.h
  License.txt
)

git -C "$WORK" init -q
git -C "$WORK" remote add origin https://github.com/Syphon/Syphon-Framework.git
git -C "$WORK" fetch -q --depth 1 origin "$COMMIT"
git -C "$WORK" checkout -q FETCH_HEAD

rm -rf "$DEST"
mkdir -p "$DEST"
for f in "${FILES[@]}"; do
  cp "$WORK/$f" "$DEST/$f"
done
# Tiền tố của dự án Xcode gốc (Syphon_Prefix.pch): SwiftPM không có tệp .pch nên mỗi tệp nguồn nạp tệp này.
cp "$WORK/Syphon_Prefix.pch" "$DEST/Syphon_Prefix.h"

python3 - "$DEST" <<'PY'
import pathlib, sys
dest = pathlib.Path(sys.argv[1])

# Sửa 1: nạp tiền tố ở dòng đầu mỗi tệp nguồn (giữ nguyên lời giấy phép bên dưới).
for path in sorted(list(dest.glob("*.m")) + list(dest.glob("*.c"))):
    text = path.read_text()
    path.write_text('#import "Syphon_Prefix.h"  // TrinhChieu: thay cho Syphon_Prefix.pch\n' + text)

# Sửa 2: chỉ dựng bộ vẽ Metal khi cần (ảnh lật hoặc khác định dạng). Thư viện shader của Syphon không đi kèm khi
# liên kết tĩnh, nên dựng sẵn ở init làm init trả nil; TrinhChieu luôn gửi BGRA không lật nên đi đường blit.
path = dest / "SyphonMetalServer.m"
text = path.read_text()
old_init = """        _renderer = [[SyphonServerRendererMetal alloc] initWithDevice:theDevice colorPixelFormat:MTLPixelFormatBGRA8Unorm];
        if (!_renderer)
        {
            return nil;
        }
"""
new_init = """        // TrinhChieu: bộ vẽ dựng khi cần ở publishFrameTexture (xem Packages/Vendor/Syphon/README.md).
        _renderer = nil;
"""
old_draw = """        [_renderer renderFromTexture:textureToPublish inTexture:destination region:region onCommandBuffer:commandBuffer flip:isFlipped];
"""
new_draw = """        SyphonServerRendererMetal *renderer;
        @synchronized (self) {
            if (_renderer == nil && _device != nil)
            {
                _renderer = [[SyphonServerRendererMetal alloc] initWithDevice:_device colorPixelFormat:MTLPixelFormatBGRA8Unorm];
            }
            renderer = _renderer;
        }
        if (renderer == nil)
        {
            return;
        }
        [renderer renderFromTexture:textureToPublish inTexture:destination region:region onCommandBuffer:commandBuffer flip:isFlipped];
"""
for old, new in ((old_init, new_init), (old_draw, new_draw)):
    if old not in text:
        sys.exit("Syphon đổi mã ở SyphonMetalServer.m: sửa lại bước vá trong scripts/cap-nhat-syphon.sh")
    text = text.replace(old, new, 1)
path.write_text(text)
PY

echo "$COMMIT" > "$ROOT/Packages/Vendor/Syphon/COMMIT"
echo "Đã chép Syphon-Framework @ $COMMIT vào $DEST"
