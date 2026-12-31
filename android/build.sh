#!/usr/bin/env bash
# JDK 17 + Android SDK. No Gradle project or IDE required.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
tools="${BUILD_TOOLS:-$sdk/build-tools/35.0.0}"
platform="${ANDROID_JAR:-$sdk/platforms/android-35/android.jar}"
out="${1:-$PWD/build/android}"
mkdir -p "$out"
out=$(cd "$out" && pwd)
stage=$(mktemp -d "$out/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/{classes,dex,assets,res/mipmap-xxxhdpi}
cp icons/icon-192.png "$stage/res/mipmap-xxxhdpi/folio.png"
cp -R assets css fonts icons js vendor index.html manifest.webmanifest sw.js LICENSE COPYRIGHT "$stage/assets/"
cp android/bridge.js "$stage/assets/"
python3 - "$stage/assets/index.html" <<'PY'
import pathlib,sys
index=pathlib.Path(sys.argv[1])
src=index.read_text()
tag='<script type="module" src="js/main.js"></script>'
assert src.count(tag)==1
index.write_text(src.replace(tag,'<script src="bridge.js"></script>\n'+tag))
PY
node android/test.mjs
"$tools/aapt2" compile --dir "$stage/res" -o "$stage/res.zip"
"$tools/aapt2" link -I "$platform" --manifest android/AndroidManifest.xml \
    -A "$stage/assets" -o "$stage/app.apk" "$stage/res.zip"
javac -encoding UTF-8 --release 8 -classpath "$platform" \
    -d "$stage/classes" android/src/io/github/kan9e/folio/*.java
"$tools/d8" --release --min-api 26 --lib "$platform" --output "$stage/dex" "$stage"/classes/io/github/kan9e/folio/*.class
(cd "$stage/dex" && zip -q -X "$stage/app.apk" classes.dex)
"$tools/zipalign" -f 4 "$stage/app.apk" "$stage/aligned.apk"
# Use an external directory for repeatable local signing. CI signs temporary tests only.
keys="${FOLIO_KEY_DIR:-$stage/keys}"
umask 077
mkdir -p "$keys"
if [ ! -e "$keys/folio.p12" ]; then
    test ! -e "$keys/pass"
    openssl rand -hex 32 > "$keys/pass"
    keytool -genkeypair -keystore "$keys/folio.p12" -storetype PKCS12 -storepass:file "$keys/pass" \
        -alias folio -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Folio Android"
fi
apk="$out/Folio-1.0.5-Android.apk"
"$tools/apksigner" sign --ks "$keys/folio.p12" --ks-pass "file:$keys/pass" --out "$stage/signed.apk" "$stage/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs "$stage/signed.apk"
"$tools/zipalign" -c 4 "$stage/signed.apk"
python3 android/check.py "$stage/signed.apk" "$stage/assets"
mv "$stage/signed.apk" "$apk"
shasum -a 256 "$apk"
