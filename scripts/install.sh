#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DEST="/Applications/macsvn.app"
EXT_ID="local.macsvn.FinderSync"

cd "$ROOT"

# 1) 选择签名身份：优先显式指定，其次系统里可用的证书，最后 ad-hoc。
IDENTITY="${MACSVN_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -p codesigning -v 2>/dev/null \
    | sed -n 's/.*"\(.*\)"/\1/p' | head -1 || true)"
  if [[ -n "$IDENTITY" ]]; then
    echo "使用签名身份：$IDENTITY"
  else
    IDENTITY="-"
    echo "未找到开发证书，使用 ad-hoc 签名（访达扩展仍可登记，无需证书）。"
  fi
fi

# 2) 构建 Release 版
make release IDENTITY="$IDENTITY"

# 3) 如正在运行则先退出旧实例，避免替换包体冲突
if pgrep -x macsvn >/dev/null 2>&1; then
  echo "正在退出运行中的 macsvn…"
  osascript -e 'tell application "macsvn" to quit' 2>/dev/null || killall macsvn 2>/dev/null || true
  sleep 1
fi

# 4) 安装到 /Applications/macsvn.app
rm -rf "$APP_DEST"
ditto "$ROOT/build/macsvn.app" "$APP_DEST"
xattr -cr "$APP_DEST"

# 5) 先让 LaunchServices 认识宿主 App，再登记并启用扩展
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$APP_DEST" 2>/dev/null || true

pluginkit -r "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
pluginkit -a "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
pluginkit -e use -i "$EXT_ID" 2>/dev/null || true

echo ""
echo "安装完成：$APP_DEST"

if pluginkit -m -v -p com.apple.FinderSync 2>/dev/null | grep -q "$EXT_ID"; then
  echo "扩展已登记：$EXT_ID"
  echo "提示：打开 macsvn 后，若系统尚未勾选扩展，可按窗口顶部提示一键前往设置并重启访达。"
else
  echo "扩展未登记。查看被拒原因："
  echo "  log show --last 2m --predicate 'process == \"pkd\"' --style compact | grep -i macsvn"
fi
