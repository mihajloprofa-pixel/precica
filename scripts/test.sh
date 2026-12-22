#!/bin/sh
# swift test i bez Xcode-a: Command Line Tools imaju Testing van podrazumevane putanje.
set -eu
cd "$(dirname "$0")/.."
dev="$(xcode-select -p)"
case "$dev" in
*CommandLineTools*)
    f="$dev/Library/Developer"
    set -- -Xswiftc -F"$f/Frameworks" -Xlinker -F"$f/Frameworks" \
        -Xlinker -rpath -Xlinker "$f/Frameworks" -Xlinker -rpath -Xlinker "$f/usr/lib" "$@" ;;
esac
exec swift test "$@"
