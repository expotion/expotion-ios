#!/usr/bin/env bash
set -euo pipefail

platform="${1:-}"
case "$platform" in
  iphoneos) rust_targets=(aarch64-apple-ios) ;;
  iphonesimulator) rust_targets=(aarch64-apple-ios-sim x86_64-apple-ios) ;;
  *)
    echo "Usage: $0 iphoneos|iphonesimulator" >&2
    exit 2
    ;;
esac

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
build_root="$repo_root/.build/tinyasr"
source_dir="$build_root/source"
revision=e4faba513ab85def7327b09df39feb0edb06e3d6
toolchain=1.91.1
export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"

if ! command -v rustup >/dev/null || ! rustup run "$toolchain" cargo --version >/dev/null 2>&1; then
  echo "Install rustup, then run: rustup toolchain install $toolchain --profile minimal" >&2
  exit 1
fi
rustup target add --toolchain "$toolchain" "${rust_targets[@]}"

mkdir -p "$build_root"
# Lock source preparation so device and simulator builds can prepare in parallel.
lock_dir="$build_root/prepare.lock"
if ! mkdir "$lock_dir" 2>/dev/null; then
  echo "Another tinyasr preparation is running. Retry after it finishes." >&2
  exit 1
fi
scratch=""
cleanup() {
  if [ -n "$scratch" ]; then rm -rf "$scratch"; fi
  rmdir "$lock_dir"
}
trap cleanup EXIT
scratch="$(mktemp -d "$build_root/prepare.XXXXXX")"

if [ ! -d "$source_dir/.git" ] || [ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" ]; then
  git -C "$scratch" init -q source
  git -C "$scratch/source" remote add origin https://github.com/dkaraush/tinyasr.git
  git -C "$scratch/source" sparse-checkout set --no-cone '/Cargo.toml' '/src/' '/include/' '/LICENSE' '/models/en-ru-uk.tzf.gz' '/models/silero_vad.onnx.gz'
  git -C "$scratch/source" fetch --filter=blob:none --depth 1 origin "$revision"
  git -C "$scratch/source" -c advice.detachedHead=false checkout "$revision"
  if [ -d "$source_dir" ]; then mv "$source_dir" "$scratch/previous-source"; fi
  mv "$scratch/source" "$source_dir"
fi

export IPHONEOS_DEPLOYMENT_TARGET=26.0
archives=()
for rust_target in "${rust_targets[@]}"; do
  rustup run "$toolchain" cargo build --manifest-path "$source_dir/Cargo.toml" \
    --target-dir "$build_root/cargo-target" --offline --release \
    --features c-api --target "$rust_target"
  archives+=("$build_root/cargo-target/$rust_target/release/libtinyasr.a")
done

xcrun lipo -create "${archives[@]}" -output "$scratch/libtinyasr.a"
mkdir -p "$build_root/$platform" "$build_root/include" "$build_root/models"
cp "$source_dir/include/tinyasr.h" "$build_root/include/"
cp "$repo_root/ThirdParty/TinyASR/module.modulemap" "$repo_root/ThirdParty/TinyASR/ExpotionTinyASR.h" "$build_root/include/"
for name in en-ru-uk.tzf silero_vad.onnx; do
  gzip -dc "$source_dir/models/$name.gz" > "$scratch/$name"
  mv -f "$scratch/$name" "$build_root/models/$name"
done
cp "$source_dir/LICENSE" "$build_root/models/tinyasr-LICENSE.txt"
cp "$repo_root/ThirdParty/TinyASR/NOTICE.md" "$build_root/models/NOTICE.md"
mv -f "$scratch/libtinyasr.a" "$build_root/$platform/libtinyasr.a"
