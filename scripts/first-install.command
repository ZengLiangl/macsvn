#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_APP="$DIR/macsvn.app"
APP_DEST="/Applications/macsvn.app"
EXT_ID="local.macsvn.FinderSync"

clear 2>/dev/null || true
echo "========================================"
echo "        macsvn 首次安装向导"
echo "========================================"
echo ""

if [[ ! -d "$SRC_APP" ]]; then
  echo "❌ 未在当前目录找到 macsvn.app：$SRC_APP"
  echo "请直接从打开的 DMG 窗口中双击本脚本。"
  echo ""
  read -r -p "按回车键退出…"
  exit 1
fi

# 1) 退出正在运行的旧版 macsvn
echo "[1/5] 检查运行状态…"
if pgrep -x macsvn >/dev/null 2>&1; then
  echo "  正在退出旧版 macsvn…"
  osascript -e 'tell application "macsvn" to quit' 2>/dev/null || killall macsvn 2>/dev/null || true
  sleep 1
fi

# 2) 复制到 /Applications 并移除隔离属性
echo "[2/5] 安装到 /Applications/macsvn.app 并解除系统隔离…"
if [[ -w "/Applications" ]]; then
  rm -rf "$APP_DEST"
  ditto "$SRC_APP" "$APP_DEST"
  xattr -cr "$APP_DEST" 2>/dev/null || true
else
  echo "  需要管理员权限写入 /Applications，请输入开机密码："
  sudo rm -rf "$APP_DEST"
  sudo ditto "$SRC_APP" "$APP_DEST"
  sudo xattr -cr "$APP_DEST" 2>/dev/null || true
fi
echo "  ✅ 已安装到 $APP_DEST"

# 3) 登记宿主应用与访达扩展
echo "[3/5] 登记访达扩展…"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$APP_DEST" 2>/dev/null || true
pluginkit -r "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
pluginkit -a "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
pluginkit -e use -i "$EXT_ID" 2>/dev/null || true

if pluginkit -m -v -p com.apple.FinderSync 2>/dev/null | grep -q "$EXT_ID"; then
  echo "  ✅ 访达扩展已登记：$EXT_ID"
else
  echo "  ⚠️  访达扩展暂未登记成功，稍后可在 macsvn 窗口内点击「一键登记扩展」重试。"
fi

# 4) 检测本机 svn
echo "[4/5] 检测本机 svn 命令行…"
SVN_BIN=""
for candidate in /opt/homebrew/bin/svn /usr/local/bin/svn /usr/bin/svn; do
  if [[ -x "$candidate" ]]; then
    SVN_BIN="$candidate"
    break
  fi
done
if [[ -z "$SVN_BIN" ]] && command -v svn >/dev/null 2>&1; then
  SVN_BIN="$(command -v svn)"
fi

if [[ -n "$SVN_BIN" ]]; then
  SVN_VER="$("$SVN_BIN" --version --quiet 2>/dev/null || echo "未知版本")"
  echo "  ✅ 已检测到 svn：$SVN_BIN（版本 $SVN_VER）"
else
  echo "  ⚠️  未检测到 svn 可执行文件（macOS 10.15+ 不再自带 svn）。"
  BREW_BIN=""
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$b" ]]; then
      BREW_BIN="$b"
      break
    fi
  done
  if [[ -n "$BREW_BIN" ]]; then
    echo ""
    read -r -p "  已检测到 Homebrew，是否现在自动安装 svn？[Y/n] " ans
    if [[ -z "$ans" || "$ans" =~ ^[Yy]$ ]]; then
      echo "  正在执行 $BREW_BIN install svn …"
      "$BREW_BIN" install svn || echo "  ⚠️  安装未完成，可稍后手动执行：brew install svn"
    fi
  else
    echo "  请先安装 Homebrew 后执行：brew install svn"
    echo "  Homebrew 官网：https://brew.sh"
  fi
fi

# 5) 启动 macsvn
echo "[5/5] 正在启动 macsvn…"
open "$APP_DEST"

echo ""
echo "========================================"
echo "  安装完成！"
echo "  1. 将 SVN 工作副本文件夹拖入 macsvn 主窗口即可登记。"
echo "  2. 如访达未出现右键菜单，按窗口顶部引导勾选扩展并重启访达。"
echo "========================================"
echo ""
read -r -p "按回车键关闭本窗口…"
