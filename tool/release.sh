#!/bin/sh
# Builds the Android app from the last commit and puts it on the download page.
#   tool/release.sh "What changed, in words the people using it understand"
#   tool/release.sh          builds and checks it, publishes nothing
# First raise `version` in pubspec.yaml, commit and push. Needs env/prod.json, android/key.properties and gh.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
fail() { echo "Stopped: $1" >&2; exit 1; }
version=$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' pubspec.yaml)
[ -f env/prod.json ] || fail "env/prod.json is missing"
[ -f android/key.properties ] || fail "android/key.properties is missing, so phones would refuse the update"
[ -z "$(git status --porcelain)" ] || fail "commit your changes first"

# An app file remembers the folder it was built in, so use one that doesn't name anyone.
dir=$(mktemp -d /tmp/aaruush-crew.XXXXXX)
trap 'rm -rf "$dir"' EXIT
git archive HEAD | tar -x -C "$dir"
cp env/prod.json "$dir/env/"
cp android/key.properties "$dir/android/"
(cd "$dir" && flutter build apk --release --target-platform android-arm,android-arm64 --dart-define-from-file=env/prod.json)
mkdir -p build/release
apk=$root/build/release/aaruush-crew.apk
cp "$dir/build/app/outputs/flutter-apk/app-release.apk" "$apk"

# Look inside before anyone downloads it.
unzip -q "$apk" -d "$dir/apk"
for abi in arm64-v8a armeabi-v7a; do
  [ -f "$dir/apk/lib/$abi/libapp.so" ] && [ -f "$dir/apk/lib/$abi/libflutter.so" ] || fail "no app code for $abi phones"
done
for word in "$(id -un)" sb_secret_[A-Za-z0-9]{8} demo.local; do
  ! LC_ALL=C grep -raqE "$word" "$dir/apk" || fail "the app file contains $word"
done
LC_ALL=C grep -raqF "$(sed -n 's/.*"SUPABASE_URL": *"\([^"]*\)".*/\1/p' env/prod.json)" "$dir/apk" || fail "it does not point at the online database"
echo "Version $version is ready: $apk"

[ $# -gt 0 ] || exit 0
gh release create "v$version" "$apk" --title "Aaruush Crew $version" --notes "$1" --target "$(git rev-parse HEAD)"
