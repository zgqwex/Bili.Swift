#!/bin/bash
# mpv-core ships a flat framework. Assemble a versioned macOS framework in the product.
set -euo pipefail
source_dir="$1"
framework="$2/mpv.framework"
version="$framework/Versions/A"
identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"

mkdir -p "$version/Resources"
cp -X "$source_dir/Info.plist" "$version/Resources/Info.plist"
cp -X "$source_dir/mpv" "$source_dir"/*.dylib "$version/"
sed 's|"\./libMoltenVK|"../libMoltenVK|' "$source_dir/MoltenVK_icd.json" > "$version/Resources/MoltenVK_icd.json"
ln -sfn A "$framework/Versions/Current"
ln -sfn Versions/Current/mpv "$framework/mpv"
ln -sfn Versions/Current/Resources "$framework/Resources"
# Re-sign only the copies. The original zip contains unpacked aliases.
for lib in "$version"/*.dylib; do
    codesign --force --sign "$identity" --timestamp=none "$lib"
done
codesign --force --sign "$identity" --timestamp=none "$framework"
