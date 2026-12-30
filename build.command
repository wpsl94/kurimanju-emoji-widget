#!/bin/zsh
set -e
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Xcode Command Line Tools가 필요해요. 설치 창을 열게요."
  xcode-select --install || true
  echo "설치가 끝나면 build.command를 다시 더블클릭해주세요."
  read -k 1 "?아무 키나 누르면 닫혀요."
  exit 1
fi

APP="쿠리만쥬 이모지.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>쿠리만쥬 이모지</string>
  <key>CFBundleDisplayName</key><string>쿠리만쥬 이모지</string>
  <key>CFBundleIdentifier</key><string>local.kurimanju.emoji</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleExecutable</key><string>KurimanjuEmoji</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# 앱 아이콘 만들기 (icon.png가 있을 때만)
if [ -f icon.png ]; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size*2)) $((size*2)) icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || true
fi

swiftc -O -framework AppKit -framework Foundation -framework ApplicationServices main.swift EmojiData.swift -o "$APP/Contents/MacOS/KurimanjuEmoji"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

# 로그인할 때 자동으로 뜨도록 등록 (이미 있으면 건너뜀, 실패해도 앱은 실행됨)
APP_PATH="$PWD/$APP"
osascript >/dev/null 2>&1 <<OSA || true
tell application "System Events"
  if not (exists login item "쿠리만쥬 이모지") then
    make login item at end with properties {path:"$APP_PATH", hidden:false}
  end if
end tell
OSA

pkill -x KurimanjuEmoji >/dev/null 2>&1 || true
sleep 0.5
open "$APP"
echo "쿠리만쥬 이모지 위젯이 떴어요."
echo "이모지를 클릭하면 복사돼요. 커서에 바로 넣으려면 위젯을 우클릭해서 '바로 입력 권한 허용하기'를 눌러주세요."
