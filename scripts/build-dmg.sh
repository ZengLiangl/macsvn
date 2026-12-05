#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$(tr -d ' \n' < "$ROOT/VERSION")"
ARCH="${ARCH:-$(uname -m)}"
DIST_DIR="$ROOT/dist"
STAGE_DIR="$ROOT/build/dmg-stage"
DMG_NAME="macsvn-${VERSION}-${ARCH}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
RW_DMG="$ROOT/build/macsvn-${VERSION}-${ARCH}-rw.dmg"
VOL_NAME="macsvn ${VERSION}"

# 1) 选择签名身份：优先显式指定，其次本机 Developer ID / Apple Development 证书，最后 ad-hoc。
IDENTITY="${MACSVN_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -p codesigning -v 2>/dev/null \
    | sed -n 's/.*"\(Developer ID Application:[^"]*\)"/\1/p' | head -1 || true)"
fi
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -p codesigning -v 2>/dev/null \
    | sed -n 's/.*"\(Apple Development:[^"]*\)"/\1/p' | head -1 || true)"
fi
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="-"
  echo "未找到开发证书，使用 ad-hoc 签名打包 DMG。"
else
  echo "使用签名身份：$IDENTITY"
fi

# 2) 构建 Release 版 macsvn.app
make release ARCH="$ARCH" IDENTITY="$IDENTITY"

# 3) 准备 DMG 暂存目录（包含 macsvn.app、Applications 快捷方式与一键安装脚本）
rm -rf "$STAGE_DIR" "$RW_DMG" "$DMG_PATH" "${DMG_PATH}.sha256"
mkdir -p "$STAGE_DIR" "$DIST_DIR"
ditto "$ROOT/build/macsvn.app" "$STAGE_DIR/macsvn.app"
ln -s /Applications "$STAGE_DIR/Applications"
cp "$ROOT/scripts/first-install.command" "$STAGE_DIR/首次安装点我.command"
chmod +x "$STAGE_DIR/首次安装点我.command"

# 4) 生成可写临时 DMG，并在可用图形会话下美化拖拽窗口布局
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

# 尝试在图形会话中调整 Finder 视图（无头环境自动跳过，不中断打包）
if [[ -z "${CI:-}" ]]; then
  MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" 2>/dev/null || true)"
  DEVICE="$(echo "$MOUNT_OUT" | awk '/^\/dev\// {print $1; exit}')"
  if [[ -n "$DEVICE" ]]; then
    osascript >/dev/null 2>&1 <<EOF || true
tell application "Finder"
  tell disk "${VOL_NAME}"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {240, 140, 760, 520}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set position of item "macsvn.app" of container window to {140, 130}
    set position of item "Applications" of container window to {380, 130}
    set position of item "首次安装点我.command" of container window to {260, 275}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
    sync
    hdiutil detach "$DEVICE" -quiet 2>/dev/null || hdiutil detach "$DEVICE" -force -quiet 2>/dev/null || true
  fi
fi

# 5) 压缩转换为只读标准 DMG (UDZO)
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH" -ov >/dev/null
rm -rf "$STAGE_DIR" "$RW_DMG"

# 6) 如果使用 Developer ID 证书，签名 DMG；如配置了公证 Profile，则自动公证并装订
if [[ "$IDENTITY" != "-" ]]; then
  codesign --force --sign "$IDENTITY" --timestamp "$DMG_PATH"
  if [[ -n "${MACSVN_NOTARY_PROFILE:-}" ]]; then
    echo "正在提交 Apple 公证（profile: $MACSVN_NOTARY_PROFILE）…"
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$MACSVN_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    echo "公证与装订完成。"
  fi
fi

# 7) 生成 SHA256 校验和
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")

echo ""
echo "DMG 打包完成："
echo "  安装包：$DMG_PATH"
echo "  校验和：${DMG_PATH}.sha256"
cat "${DMG_PATH}.sha256"
