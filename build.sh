#!/bin/bash
# Crea Paint.app Universal (Apple Silicon + Intel) e lo zip da pubblicare.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Paint.app
rm -rf build
mkdir -p "$APP/Contents/MacOS"

for arch in arm64 x86_64; do
  echo "Compilo per $arch..."
  swiftc -O -target "$arch-apple-macos12.0" Sources/*.swift -o "build/Paint-$arch"
done
lipo -create build/Paint-arm64 build/Paint-x86_64 -output "$APP/Contents/MacOS/Paint"
cp Info.plist "$APP/Contents/Info.plist"

# Icona: tutte le dimensioni richieste da macOS, a partire da Assets/icon.png.
SET=build/AppIcon.iconset
mkdir -p "$SET" "$APP/Contents/Resources"
for s in 16 32 128 256 512; do
  sips -z $s $s Assets/icon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Assets/icon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"

# Cartelle delle lingue, così anche le finestre di sistema si traducono.
while IFS='|' read -r code name; do
  mkdir -p "$APP/Contents/Resources/$code.lproj"
  : > "$APP/Contents/Resources/$code.lproj/InfoPlist.strings"
done < languages.txt

# Firma locale (ad hoc): non sostituisce l'autenticazione di Apple.
codesign --force --sign - "$APP"
lipo -info "$APP/Contents/MacOS/Paint"

# ---------- Installer .pkg ----------
ID=io.github.builder29.paint
P=build/pkg
mkdir -p "$P/root" "$P/parts"
ditto "$APP" "$P/root/Paint.app"
pkgbuild --analyze --root "$P/root" "$P/component.plist"
# Installa sempre in Applicazioni, anche se esiste un'altra copia di Paint.
plutil -replace 0.BundleIsRelocatable -bool NO "$P/component.plist"
pkgbuild --root "$P/root" --component-plist "$P/component.plist" \
  --identifier "$ID" --version 1.0 --install-location /Applications "$P/parts/app.pkg"

outline='<line choice="app"/>'
choices="<choice id=\"app\" title=\"Paint\" visible=\"false\"><pkg-ref id=\"$ID\"/></choice>"
refs="<pkg-ref id=\"$ID\" version=\"1.0\">app.pkg</pkg-ref>"
ids=""
while IFS='|' read -r code name; do
  c="lang_${code//-/_}"
  mkdir -p "$P/scripts-$code"
  cat > "$P/scripts-$code/postinstall" <<SCRIPT
#!/bin/sh
mkdir -p "\$3/Library/Application Support/Paint"
echo "$code" > "\$3/Library/Application Support/Paint/language.txt"
exit 0
SCRIPT
  chmod +x "$P/scripts-$code/postinstall"
  pkgbuild --nopayload --scripts "$P/scripts-$code" --identifier "$ID.$c" --version 1.0 "$P/parts/$c.pkg" >/dev/null
  outline="$outline<line choice=\"$c\"/>"
  choices="$choices<choice id=\"$c\" title=\"$name\" start_selected=\"false\" selected=\"pick() == '$c'\"><pkg-ref id=\"$ID.$c\"/></choice>"
  refs="$refs<pkg-ref id=\"$ID.$c\" version=\"1.0\">$c.pkg</pkg-ref>"
  ids="$ids'$c',"
done < languages.txt

cat > "$P/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
<title>Paint</title>
<options customize="always" require-scripts="false" hostArchitectures="x86_64,arm64"/>
<domains enable_localSystem="true"/>
<volume-check><allowed-os-versions><os-version min="12.0"/></allowed-os-versions></volume-check>
<script><![CDATA[
var ids = [${ids%,}];
var current = 'lang_en_US';
// Una sola lingua alla volta: scegliendone una si tolgono le altre.
function pick() {
  for (var i = 0; i < ids.length; i++) {
    if (ids[i] != current && choices[ids[i]].selected) {
      current = ids[i];
      for (var j = 0; j < ids.length; j++) { choices[ids[j]].selected = (ids[j] == current); }
      break;
    }
  }
  return current;
}
]]></script>
<choices-outline>$outline</choices-outline>
$choices
$refs
</installer-gui-script>
XML

OUT="$HOME/Desktop/Paint finale"
mkdir -p "$OUT"
productbuild --distribution "$P/distribution.xml" --package-path "$P/parts" "$OUT/Paint-1.0.pkg"
echo "Fatto: sulla Scrivania, in 'Paint finale', trovi Paint-1.0.pkg"
