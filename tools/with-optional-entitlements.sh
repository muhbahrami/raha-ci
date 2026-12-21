#!/usr/bin/env bash
# بیلدِ جداگانه با entitlementهای اختیاری (Default Calling/Messaging App، Communication Notification).
# پیش‌فرض خاموش است؛ فقط وقتی با حسابِ توسعه‌دهنده/بازامضای مناسب بیلد می‌کنی اجرا کن.
# استفاده: tools/with-optional-entitlements.sh [خروجی=build/optional]  (روی macOS با xcodegen و Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-build/optional}
xcodegen generate
xcodebuild build -project Pol.xcodeproj -scheme Pol -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath "$out" \
  CODE_SIGN_ENTITLEMENTS=Pol.optional.entitlements \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
app=$(find "$out/Build/Products" -name Pol.app -maxdepth 3 | head -1)
rm -rf "$out/ipa" && mkdir -p "$out/ipa/Payload" && cp -R "$app" "$out/ipa/Payload/"
(cd "$out/ipa" && zip -qry ../Pol-optional-unsigned.ipa Payload)
echo "IPA: $out/Pol-optional-unsigned.ipa"
echo "بازامضا با گواهیِ دارای این entitlementها لازم است: codesign --entitlements Pol.optional.entitlements"
