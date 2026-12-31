#!/usr/bin/env bash
# Use only on an empty CI emulator. No test code goes into the reader APK.
set -euo pipefail
: "${FOLIO_KEY_DIR:?Build the test app with a temporary key directory first}"
test "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" = 1
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
tools="$ANDROID_HOME/build-tools/35.0.0"
jar="$ANDROID_HOME/platforms/android-35/android.jar"
mkdir "$dir/classes"
javac --release 8 -classpath "$jar" -d "$dir/classes" android/smoke/Check.java
"$tools/d8" --lib "$jar" --min-api 26 --output "$dir" "$dir"/classes/io/github/kan9e/folio/test/*.class
"$tools/aapt2" link -I "$jar" --manifest android/smoke/AndroidManifest.xml -o "$dir/check.apk"
(cd "$dir" && zip -q check.apk classes.dex)
"$tools/zipalign" -f 4 "$dir/check.apk" "$dir/aligned.apk"
"$tools/apksigner" sign --ks "$FOLIO_KEY_DIR/folio.p12" --ks-pass "file:$FOLIO_KEY_DIR/pass" --out "$dir/test.apk" "$dir/aligned.apk"
adb install build/android/Folio-1.0.5-Android.apk
adb install "$dir/test.apk"
for phase in add reopen; do
  adb shell am force-stop io.github.kan9e.folio
  timeout 140 adb shell am instrument -w -e phase "$phase" io.github.kan9e.folio.test/.Check | tee "$dir/result"
  grep -q "FOLIO_OK" "$dir/result" || { adb logcat -d -s chromium AndroidRuntime | tail -45; exit 1; }
done
