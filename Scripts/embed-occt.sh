#!/bin/bash
# Copies the Homebrew OpenCascade dylib closure (plus tbb/freetype/etc.) into PeekForge.app/Contents/Frameworks,
# rewrites absolute /opt/homebrew install names to @rpath, and re-signs. Runs as the app's last build phase.
set -euo pipefail

APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
FW="$APP/Contents/Frameworks"
OCCT_LIB="$(brew --prefix opencascade 2>/dev/null || echo /opt/homebrew/opt/opencascade)/lib"
SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:--}"
mkdir -p "$FW"

queue=("$APP/Contents/MacOS/$EXECUTABLE_NAME")
appexes=()
for appex in "$APP"/Contents/PlugIns/*.appex; do
  [ -d "$appex" ] || continue
  appexes+=("$appex")
  queue+=("$appex/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$appex/Contents/Info.plist")")
done

copied=()
# Re-scan dylibs left by earlier builds so incremental builds stay complete.
for lib in "$FW"/*.dylib; do [ -f "$lib" ] && queue+=("$lib"); done
while [ ${#queue[@]} -gt 0 ]; do
  bin="${queue[0]}"; queue=("${queue[@]:1}")
  while read -r dep; do
    name="$(basename "$dep")"
    case "$dep" in
      /opt/homebrew/*) src="$dep" ;;
      @rpath/*.dylib)
        [ -f "$FW/$name" ] && continue
        src="$OCCT_LIB/$name"
        [ -f "$src" ] || src="$(ls /opt/homebrew/opt/*/lib/"$name" 2>/dev/null | head -1)"
        [ -n "$src" ] || { echo "error: cannot resolve $dep needed by $bin" >&2; exit 1; } ;;
      *) continue ;;
    esac
    if [ ! -f "$FW/$name" ]; then
      cp -L "$src" "$FW/$name"
      chmod u+w "$FW/$name"
      install_name_tool -id "@rpath/$name" "$FW/$name" 2>/dev/null
      queue+=("$FW/$name")
      copied+=("$FW/$name")
    fi
    [[ "$dep" == /opt/homebrew/* ]] && install_name_tool -change "$dep" "@rpath/$name" "$bin" 2>/dev/null
  done < <(otool -L "$bin" | awk 'NR>1 {print $1}')
done

for lib in "${copied[@]+"${copied[@]}"}"; do
  codesign --force --sign "$SIGN_ID" --timestamp=none "$lib"
done
for appex in "${appexes[@]+"${appexes[@]}"}"; do
  codesign --force --sign "$SIGN_ID" --timestamp=none --options runtime \
    --preserve-metadata=identifier,entitlements,flags "$appex"
done
echo "embed-occt: copied ${#copied[@]} dylibs"
