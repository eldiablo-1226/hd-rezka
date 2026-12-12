#!/bin/sh
# usage: ./acknowledgements.sh
# Rebuilds HDrezka/Resources/Acknowledgements.txt, the license texts of the packages pinned in Package.resolved, from their
# checkouts in $BUILD_ROOT/spm/checkouts. Run it (and commit the result) whenever Package.resolved changes.
cd "$(dirname "$0")" || exit 1
BUILD_ROOT=${BUILD_ROOT:-$(cd .. && pwd)/.build}
OUT=HDrezka/Resources/Acknowledgements.txt
{
  for location in $(sed -n 's/.*"location" : "\(.*\)".*/\1/p' Package.resolved); do
    name=$(basename "$location" .git)
    # LICENSE-MODEL.md of Libraries.dev covers models the app doesn't ship.
    license=$(ls "$BUILD_ROOT/spm/checkouts/$name"/LICENSE* 2>/dev/null | grep -v -i model | head -1)
    [ -n "$license" ] || { echo "no license file for $name in $BUILD_ROOT/spm/checkouts" >&2; exit 1; }
    printf '%s\n%s\n\n' "$name" "$location"
    cat "$license"
    printf '\n\n'
  done
  # Code ported from the reference client carries the marker voidboost/hdrezka-swiftui in a comment above it.
  if grep -rqs 'voidboost/hdrezka-swiftui' HDrezka --include='*.swift'; then
    printf '%s\n%s\n\n' "hdrezka-swiftui" "https://github.com/voidboost/hdrezka-swiftui"
    cat <<'EOF'
MIT License

Copyright (c) 2025-2026 voidboost

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
EOF
  fi
} > "$OUT" || exit 1
echo "$OUT"
