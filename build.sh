#!/bin/zsh
# 编译 + 自测 + 签名 + 装到 ~/Applications/如意.app。签名固定用开发证书,重新编译后系统权限不用重开。
set -e; cd "${0:A:h}"
APP=build/如意.app; DEST=${DEST:-$HOME/Applications/如意.app}; rm -rf build; mkdir -p $APP/Contents/{MacOS,Resources}
swiftc -swift-version 5 -O -target arm64-apple-macosx26.0 Sources/*.swift -o $APP/Contents/MacOS/Ruyi
cp Info.plist $APP/Contents/; plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD -- .)" $APP/Contents/Info.plist
swift icon.swift build/Ruyi.iconset; iconutil -c icns build/Ruyi.iconset -o $APP/Contents/Resources/Ruyi.icns
cp assets/ruyi.png assets/head.jpg $APP/Contents/Resources/
cp -R assets/en.lproj assets/zh-Hans.lproj $APP/Contents/Resources/
python3 test/lang.py
for l in zh en; do $APP/Contents/MacOS/Ruyi --selftest -language $l; done
codesign --force --options runtime --entitlements entitlements.plist -s "${SIGN_ID:--}" $APP
mkdir -p "${DEST:h}"; rsync -a --delete $APP/ $DEST/
codesign --verify --strict $DEST && echo "✅ 装好 $DEST"
F=~/Library/Application\ Support/Ruyi/failures.jsonl; [[ -s $F ]] && echo "⚠️ 有 $(wc -l < $F | tr -d ' ') 件「没做对」还没加进考题:$F" || true
