#!/usr/bin/env bash
# GreenFare iOS sürümünü derler ve imzalar; --upload verilirse TestFlight'a yükler. App Store incelemesine göndermez.
#   tool/store/release-ios.sh            yalnız paket (build/ios/ipa)
#   tool/store/release-ios.sh --upload   paket + TestFlight
# App Store Connect anahtarı depoda değildir. ASC_ENV, ASC_KEY_ID ve ASC_ISSUER_ID değerlerini veren dosyayı gösterir; .p8 dosyası ~/.appstoreconnect/private_keys içindedir.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -z "$(git status --porcelain)" ] || { echo "Kaydedilmemiş değişiklik var; önce commit."; exit 1; }
# shellcheck source=/dev/null
. "${ASC_ENV:?App Store Connect ayar dosyasının yolunu ASC_ENV ile verin}"
BUILD=$(date +%y%m%d%H%M)
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
rm -rf build/ios/ipa build/ios/archive
flutter build ios --release --no-codesign --build-number "$BUILD" </dev/null | tail -1
xcodebuild -project ios/Runner.xcodeproj -scheme Runner -configuration Release -destination 'generic/platform=iOS' -archivePath build/ios/archive/Runner.xcarchive archive "${AUTH[@]}" -quiet
xcodebuild -exportArchive -archivePath build/ios/archive/Runner.xcarchive -exportPath build/ios/ipa -exportOptionsPlist ios/ExportOptions.plist "${AUTH[@]}" -quiet
echo "Paket hazır: yapı $BUILD"
if [ "${1:-}" = "--upload" ]; then
  xcrun altool --upload-app --type ios -f build/ios/ipa/*.ipa --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
  echo "Yüklendi: yapı $BUILD"
fi
