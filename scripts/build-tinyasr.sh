#!/bin/bash
# Builds the TinyASR speech library (Rust) from source into Vendor/TinyASR.xcframework, which git ignores.
# Run it once after cloning, and again after changing COMMIT. Needs git, Xcode and Rust 1.85 or later.
#
# COMMIT must read the model files of LocalSpeechPack.revision, so change both together.
# Intel is included only when its Rust target is installed (rustup target add x86_64-apple-darwin).
set -euo pipefail

REPO="https://github.com/dkaraush/tinyasr.git"
COMMIT="c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
export MACOSX_DEPLOYMENT_TARGET=14.6

cd "$(dirname "$0")/.."
OUT="$PWD/Vendor/TinyASR.xcframework"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The repository also holds more than 1 GB of models, so only the source folders are fetched.
git init -q "$WORK/src"
cd "$WORK/src"
git sparse-checkout set src include
git fetch -q --depth 1 --filter=blob:none "$REPO" "$COMMIT"
git remote add origin "$REPO"
git config remote.origin.promisor true
git checkout -q FETCH_HEAD

LIBS=()
for arch in aarch64 x86_64; do
  target="$arch-apple-darwin"
  if [ "$arch" = x86_64 ] && [ ! -d "$(rustc --print sysroot)/lib/rustlib/$target/lib" ]; then
    echo "Skipping Intel: Rust target $target is not installed"
    continue
  fi
  cargo build --release --features c-api --target "$target"
  LIBS+=("target/$target/release/libtinyasr.a")
done

mkdir "$WORK/headers"
cp include/tinyasr.h "$WORK/headers/"
printf 'module TinyASR {\n    header "tinyasr.h"\n    export *\n}\n' > "$WORK/headers/module.modulemap"
lipo -create "${LIBS[@]}" -output "$WORK/libtinyasr.a"
rm -rf "$OUT"
xcodebuild -create-xcframework -library "$WORK/libtinyasr.a" -headers "$WORK/headers" -output "$OUT"
