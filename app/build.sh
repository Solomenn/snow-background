#!/bin/sh
# 在 Mac 上编译出 build/Snow.app（Apple 芯片和 Intel 芯片都能运行）
set -e
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/Snow.app/Contents/MacOS build/Snow.app/Contents/Resources
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos13 main.swift wallpaper.swift gallery.swift motion.swift testmotion.swift -o build/Snow-$arch
done
lipo -create build/Snow-arm64 build/Snow-x86_64 -output build/Snow.app/Contents/MacOS/Snow
cp Info.plist build/Snow.app/Contents/Info.plist
cp AppIcon.icns build/Snow.app/Contents/Resources/AppIcon.icns   # 图标
cp ../snow.mp4 build/Snow.app/Contents/Resources/snow.mp4
codesign --force --deep -s - build/Snow.app
