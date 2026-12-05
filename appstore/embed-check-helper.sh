#!/bin/sh
# Xcode build phase: puts a copy of the app's binary in Contents/Helpers/RepeatAndCropCheck,
# signed with ArtworkCheckHelper.entitlements (app-sandbox + inherit), for the artwork check
# (Sources/Render/ArtworkCheck.swift). A sandboxed app may only start a helper that inherits
# its sandbox. Runs before Xcode signs the app, so the app's signature seals the helper.
set -eu
HELPERS="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers"
HELPER="$HELPERS/RepeatAndCropCheck"
mkdir -p "$HELPERS"
rm -f "$HELPER"
ditto "$TARGET_BUILD_DIR/$EXECUTABLE_PATH" "$HELPER"
# Unsigned builds (CODE_SIGNING_ALLOWED=NO) still get an ad hoc signature, so the helper
# carries `inherit` when the app is later signed ad hoc to try it sandboxed.
IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-}"
[ -n "$IDENTITY" ] && [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ] || IDENTITY=-
codesign --force --options runtime --timestamp=none \
  --identifier "${PRODUCT_BUNDLE_IDENTIFIER}.check" \
  --entitlements "$SRCROOT/ArtworkCheckHelper.entitlements" \
  --sign "$IDENTITY" "$HELPER"
