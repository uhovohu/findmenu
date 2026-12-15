#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ $# -gt 1 || ( $# -eq 1 && $1 != --install ) ]]; then
  echo "用法: $0 [--install]" >&2
  exit 1
fi

identity="${FINDMENU_SIGN_IDENTITY:-Nook Local Signing}"
if ! security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null; then
  echo "错误：未找到有效的代码签名证书「${identity}」。" >&2
  exit 1
fi

xcodegen generate
xcodebuild -quiet -project Findmenu.xcodeproj -scheme Findmenu \
  -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

app=build/Build/Products/Release/Findmenu.app
plugin=Contents/PlugIns/FindmenuFinderSync.appex
codesign --force --sign "$identity" --entitlements FindmenuFinderSync/FindmenuFinderSync.entitlements "$app/$plugin"
codesign --force --sign "$identity" --entitlements Findmenu/Findmenu.entitlements "$app"
codesign --verify --deep --strict "$app"
# 编译产物与已安装的应用是同一个标识，从系统登记里注销，免得系统认到这份副本。
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$app" >/dev/null 2>&1 || true

if [[ ${1:-} == --install ]]; then
  destination=/Applications/Findmenu.app
  pkill -x Findmenu || true
  rm -rf "$destination"
  ditto "$app" "$destination"
  codesign --verify --deep --strict "$destination"
  open -gj "$destination"
  pluginkit -a "$destination/$plugin"
  pluginkit -e use -i com.uhovohu.findmenu.FinderSync
  pluginkit -m -v -i com.uhovohu.findmenu.FinderSync | grep '^+' | grep -F "$destination/$plugin"
fi
