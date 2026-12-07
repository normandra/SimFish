#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:${PATH:-/usr/local/bin:/usr/bin:/bin}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/web"

cd "$ROOT_DIR"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/pkg"

echo "==> Compiling Rust + wgpu engine to wasm32-unknown-unknown..."
cargo build --lib --release --target wasm32-unknown-unknown

echo "==> Generating JS + WebAssembly bindings via wasm-bindgen..."
wasm-bindgen \
  --out-dir "$BUILD_DIR/pkg" \
  --target web \
  --no-typescript \
  "$ROOT_DIR/target/wasm32-unknown-unknown/release/simfish.wasm"

cp -R "$ROOT_DIR/web/." "$BUILD_DIR/"
CACHE_VERSION="simfish-$(git -C "$ROOT_DIR" rev-parse --short HEAD)-$(date +%s)"
sed -i.bak "s/__SIMFISH_CACHE_VERSION__/${CACHE_VERSION}/g" "$BUILD_DIR/sw.js"
rm -f "$BUILD_DIR/sw.js.bak"
touch "$BUILD_DIR/.nojekyll"

echo "==> Publishing build/web to gh-pages..."
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"; git -C "$ROOT_DIR" worktree prune' EXIT

if git -C "$ROOT_DIR" show-ref --verify --quiet refs/heads/gh-pages; then
  git -C "$ROOT_DIR" worktree add "$TMP_DIR" gh-pages
else
  git -C "$ROOT_DIR" worktree add --orphan -b gh-pages "$TMP_DIR"
fi

find "$TMP_DIR" -mindepth 1 -maxdepth 1 ! -name '.git' -exec rm -rf {} +
cp -R "$BUILD_DIR"/. "$TMP_DIR"/

git -C "$TMP_DIR" add -A
if git -C "$TMP_DIR" diff --cached --quiet; then
  echo "No web build changes to commit."
else
  git -C "$TMP_DIR" commit -m "Deploy SimFish HTML5 build"
fi

git -C "$ROOT_DIR" push -f origin gh-pages
echo "==> Published to gh-pages!"
