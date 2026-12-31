#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
app="$PWD/build/Folio.app"
mkdir -p "$app/Web"
xcodebuild -version
device="$(xcrun simctl list devices available -j | python3 -c 'import sys,json;print([d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone")][-1])')"
xcrun simctl boot "$device" || true
cp ios/Info.plist "$app"
plutil -replace CFBundleSupportedPlatforms.0 -string iPhoneSimulator "$app/Info.plist"
cp -R assets css fonts icons js vendor index.html manifest.webmanifest sw.js LICENSE COPYRIGHT "$app/Web/"
# Observe the existing view without adding a production inspection endpoint.
python3 - <<'PY'
from pathlib import Path
s = Path('ios/Folio.swift').read_text()
s = s.replace('super.viewDidLoad()', '''super.viewDidLoad()
        print("PROBE Reader loaded")
        for tick in [1, 4, 10, 20, 35, 50] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(tick)) {
                self.browser.evaluateJavaScript("[document.readyState,typeof window.folio, !!window.folio?.marks, !!window.folio?.renderer,document.body?.innerText?.slice(-250),performance.getEntriesByType('resource').length, window.folio?.renderer?.info?.render?.frame, window.__folioReport?.(),location.protocol,location.pathname.split('/').pop()]") { value,error in
                    print("PROBE",tick,self.browser.estimatedProgress,value ?? "nil",error?.localizedDescription ?? "")
                    print("PROBE_NATIVE", self.panel.isHidden, self.details.text ?? "")
                    if self.panel.isHidden, let info = value as? [Any], info.count >= 7, info[2] as? Bool == true, info[3] as? Bool == true, (info[6] as? Double ?? 0) > 0 {print("PROBE_READY")}
                    fflush(stdout)
                }
            }
        }''')
Path('build/Folio.swift').write_text(s)
s=Path('ios/LocalAssets.swift').read_text().replace('switch state {','print("PROBE listener", state, server.port as Any); switch state {',1)
s=s.replace('let fields = lines[0]', 'if self.served == 0 { print("PROBE request", lines.first ?? "?", lines.filter { $0.lowercased().hasPrefix("host") }, self.root.path) }; let fields = lines[0]')
s=s.replace('guard file.pathComponents.starts', 'if self.served == 0 { print("PROBE root", file.path, self.canonicalRoot, file.standardizedFileURL.path.hasPrefix(self.root.path + "/")) }; guard file.pathComponents.starts')
Path('build/LocalAssets.swift').write_text(s)
PY
sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
xcrun --sdk iphonesimulator swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$sdk" -module-name Folio build/Folio.swift build/LocalAssets.swift -o "$app/Folio"
codesign --force -s - "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl launch --stdout="$PWD/build/out.log" --stderr="$PWD/build/err.log" "$device" io.github.kan9e.folio
trap 'cat build/out.log 2>/dev/null || true; tail -50 build/err.log 2>/dev/null || true' EXIT
for i in $(seq 1 30); do
    sleep 2
    if grep -q PROBE_READY build/out.log; then sleep 3; break; fi
done
xcrun simctl io "$device" screenshot build/startup.png || true
grep -q PROBE_READY build/out.log
