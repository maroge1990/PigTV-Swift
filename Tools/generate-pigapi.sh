#!/bin/bash
# Generates Packages/PigAPI/Sources/PigAPI/Generated/ (Client.swift, Types*.swift) from the server's OpenAPI spec
# (restructure plan 3.1). The output is committed, so Xcode Cloud and the app build need no generator plugin.
#
#   sh Tools/generate-pigapi.sh           regenerate in place
#   sh Tools/generate-pigapi.sh --check   regenerate into a temporary folder; fail if the committed output differs
#
# The spec comes from the PigTV commit in Tools/server-contract.rev: `git show` from a PigTV clone ($PIGTV_DIR, else
# ../PigTV) when it has that commit, else raw.githubusercontent.com. The generator is built from source at the
# pinned tag below into $PIGAPI_TOOL_CACHE (default ~/.cache/pigapi-generator) and reused after that.
set -euo pipefail

GENERATOR_VERSION=1.14.4    # apple/swift-openapi-generator; keep in step with swift-openapi-runtime in Package.swift
GENERATOR_REPO=https://github.com/apple/swift-openapi-generator.git

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/Packages/PigAPI"
OUT="$PKG/Sources/PigAPI/Generated"
CONFIG="$PKG/openapi-generator-config.yaml"

CHECK=0
case "${1:-}" in
  --check) CHECK=1 ;;
  "") ;;
  *) echo "usage: $0 [--check]" >&2; exit 2 ;;
esac

REV="$(grep -v '^[[:space:]]*#' "$ROOT/Tools/server-contract.rev" | tr -d '[:space:]')"
if ! printf '%s' "$REV" | grep -Eq '^[0-9a-f]{40}$'; then
  echo "Tools/server-contract.rev must hold one full PigTV commit hash, found: '$REV'" >&2; exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 1. The spec at the pinned server commit.
PIGTV_DIR="${PIGTV_DIR:-$ROOT/../PigTV}"
if [ -d "$PIGTV_DIR/.git" ] && git -C "$PIGTV_DIR" cat-file -e "$REV^{commit}" 2>/dev/null; then
  git -C "$PIGTV_DIR" show "$REV:api/openapi.yaml" > "$WORK/openapi.yaml"
  echo "spec: $PIGTV_DIR at $REV"
else
  curl -fsSL "https://raw.githubusercontent.com/maroge1990/PigTV/$REV/api/openapi.yaml" -o "$WORK/openapi.yaml"
  echo "spec: raw.githubusercontent.com at $REV"
fi

# 2. The generator at the pinned version, built once per version.
CACHE="${PIGAPI_TOOL_CACHE:-$HOME/.cache/pigapi-generator}/$GENERATOR_VERSION"
GEN="$CACHE/.build/release/swift-openapi-generator"
if [ ! -x "$GEN" ]; then
  rm -rf "$CACHE"
  mkdir -p "$(dirname "$CACHE")"
  git clone -q --depth 1 --branch "$GENERATOR_VERSION" "$GENERATOR_REPO" "$CACHE"
  (cd "$CACHE" && swift build -c release --product swift-openapi-generator >&2)
fi

# 3. Generate into a temporary folder. The generator splits the types over several files (Types.swift,
#    Types+Components+Schemas.swift, ...) next to Client.swift; Generated/ holds exactly what it writes.
"$GEN" generate --config "$CONFIG" --output-directory "$WORK/out" "$WORK/openapi.yaml"
for f in Types.swift Client.swift; do
  [ -s "$WORK/out/$f" ] || { echo "the generator wrote no $f" >&2; exit 1; }
done

if [ "$CHECK" = 1 ]; then
  if diff -r -q "$OUT" "$WORK/out" >/dev/null 2>&1; then
    echo "PigAPI is up to date (generator $GENERATOR_VERSION, PigTV $REV)"
    exit 0
  fi
  echo "Generated/ differs from what generator $GENERATOR_VERSION writes for PigTV $REV:" >&2
  diff -r -q "$OUT" "$WORK/out" >&2 || true
  diff -r -u "$OUT" "$WORK/out" 2>/dev/null | head -40 >&2 || true
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
cp "$WORK/out/"*.swift "$OUT/"
echo "wrote $(ls "$OUT" | wc -l) files to $OUT (generator $GENERATOR_VERSION, PigTV $REV)"
