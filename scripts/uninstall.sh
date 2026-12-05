#!/bin/bash
set -euo pipefail

APP_DEST="/Applications/macsvn.app"
EXT_ID="local.macsvn.FinderSync"
LAUNCH_AGENT="$HOME/Library/LaunchAgents/local.macsvn.plist"
DATA_DIR="$HOME/Library/Application Support/macsvn"
PURGE=0

if [[ "${1:-}" == "--purge" ]]; then
  PURGE=1
fi

echo "正在卸载 macsvn…"

# 1) 退出运行中的主程序
if pgrep -x macsvn >/dev/null 2>&1; then
  osascript -e 'tell application "macsvn" to quit' 2>/dev/null || killall macsvn 2>/dev/null || true
  sleep 1
fi

# 2) 移除开机自启配置
if [[ -f "$LAUNCH_AGENT" ]]; then
  rm -f "$LAUNCH_AGENT"
  echo "已移除开机自启：$LAUNCH_AGENT"
fi

# 3) 注销访达扩展
pluginkit -e ignore -i "$EXT_ID" 2>/dev/null || true
if [[ -d "$APP_DEST/Contents/PlugIns/FinderSync.appex" ]]; then
  pluginkit -r "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
fi

# 4) 删除应用包
if [[ -d "$APP_DEST" ]]; then
  rm -rf "$APP_DEST"
  echo "已删除：$APP_DEST"
fi

# 5) 可选清理用户数据与钥匙串
if [[ "$PURGE" -eq 1 ]]; then
  if [[ -d "$DATA_DIR" ]]; then
    rm -rf "$DATA_DIR"
    echo "已清理数据目录：$DATA_DIR"
  fi
  security delete-generic-password -s "local.macsvn" 2>/dev/null || true
  echo "已清理钥匙串凭据（如存在）。"
else
  echo "保留配置与工作副本列表：$DATA_DIR（如需彻底清除请加 --purge 参数）"
fi

echo ""
echo "卸载完成。如需立即清除访达角标与右键菜单，可执行：killall Finder"
