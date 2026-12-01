#!/bin/bash
# Compila y empaqueta Isla.app (con el puente de «Reproduciendo ahora») y lo firma.
set -e
cd "$(dirname "$0")/.."
ROOT="$PWD"; APP="$ROOT/build/Isla.app"
clang -dynamiclib -fobjc-arc -arch "$(uname -m)" -framework Foundation -o Adapter/libisla_mr.dylib Adapter/isla_mr.m
swift build -c release
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/IslaDinamica "$APP/Contents/MacOS/IslaDinamica"
BUNDLE_ID="${BUNDLE_ID:-$( [ -f .bundle-id ] && cat .bundle-id || echo com.isladinamica.app )}"
sed "s/__BUNDLE_ID__/$BUNDLE_ID/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Adapter/libisla_mr.dylib Adapter/stream.pl "$APP/Contents/Resources/"
cp scripts/instalar_hooks_claude.py scripts/isla_claude_evento.sh "$APP/Contents/Resources/"
if [ -f Resources/icon_1024.png ]; then
  I="$ROOT/build/AppIcon.iconset"; rm -rf "$I"; mkdir -p "$I"
  for s in 16 32 128 256 512; do sips -z $s $s Resources/icon_1024.png --out "$I/icon_${s}x${s}.png" >/dev/null; sips -z $((s*2)) $((s*2)) Resources/icon_1024.png --out "$I/icon_${s}x${s}@2x.png" >/dev/null; done
  iconutil -c icns "$I" -o "$APP/Contents/Resources/AppIcon.icns" && rm -rf "$I"
fi
# firma: con el certificado local estable si existe (así los permisos de macOS no se pierden entre versiones); si no, ad-hoc
ID="IslaDinamica Local"
if security find-identity -p codesigning 2>/dev/null | grep -q "$ID"; then SIGN="$ID"; else SIGN="-"; fi
codesign --force --deep --sign "$SIGN" "$APP/Contents/Resources/libisla_mr.dylib"
codesign --force --deep --sign "$SIGN" "$APP"
echo "OK: $APP (firma: $SIGN)"
