#!/bin/bash
# Generates Packages/PigAPI/Sources/PigAPI/Generated/ (Client.swift, Types*.swift) from the server's OpenAPI spec
# (restructure plan 3.1). The output is committed, so Xcode Cloud and the app build need no generator plugin.
#
#   bash Tools/generate-pigapi.sh           regenerate in place
#   bash Tools/generate-pigapi.sh --check   regenerate into a temporary folder; fail unless git holds exactly what the
#                                           generator writes and the server fixture copies match the pinned commit
#
# The spec comes from the PigTV commit in Tools/server-contract.rev: `git show` from a PigTV clone ($PIGTV_DIR, else
# ../PigTV) when it has that commit, else raw.githubusercontent.com. The generator is built from source at the
# pinned tag below into $PIGAPI_TOOL_CACHE (default ~/.cache/pigapi-generator) and reused after that.
set -euo pipefail

GENERATOR_VERSION=1.14.4    # apple/swift-openapi-generator; keep in step with swift-openapi-runtime in Package.swift
GENERATOR_COMMIT=fbf4512ebc69ccbca33aa3c5fa4393887e687b76   # the commit tag 1.14.4 names
GENERATOR_REPO=https://github.com/apple/swift-openapi-generator.git

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/Packages/PigAPI"
OUT="$PKG/Sources/PigAPI/Generated"
CONFIG="$PKG/openapi-generator-config.yaml"
# The generator's own dependency versions, so a cold and a warm cache build the same tool.
GEN_RESOLVED="$ROOT/Tools/pigapi-generator.resolved"
FIXTURES="$PKG/Tests/PigAPITests/Fixtures"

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

# 1. Files of PigTV at the pinned server commit: the spec, and the goldens the test fixtures copy.
PIGTV_DIR="${PIGTV_DIR:-$ROOT/../PigTV}"
if [ -d "$PIGTV_DIR/.git" ] && git -C "$PIGTV_DIR" cat-file -e "$REV^{commit}" 2>/dev/null; then
  server_file() { git -C "$PIGTV_DIR" show "$REV:$1"; }
  echo "spec: $PIGTV_DIR at $REV"
else
  server_file() { curl -fsSL "https://raw.githubusercontent.com/maroge1990/PigTV/$REV/$1"; }
  echo "spec: raw.githubusercontent.com at $REV"
fi
server_file api/openapi.yaml > "$WORK/openapi.yaml"

# 2. The generator at the pinned commit, built with the pinned dependency versions. The cache holds one build per
#    generator commit and resolved file; a stamp that does not match them means a rebuild.
STAMP="$GENERATOR_COMMIT $(cksum < "$GEN_RESOLVED" | cut -d' ' -f1)"
CACHE="${PIGAPI_TOOL_CACHE:-$HOME/.cache/pigapi-generator}/$GENERATOR_VERSION"
GEN="$CACHE/.build/release/swift-openapi-generator"
if [ ! -x "$GEN" ] || [ "$(cat "$CACHE/.pigapi-stamp" 2>/dev/null)" != "$STAMP" ]; then
  rm -rf "$CACHE"
  mkdir -p "$(dirname "$CACHE")"
  git clone -q --depth 1 --branch "$GENERATOR_VERSION" "$GENERATOR_REPO" "$CACHE"
  got="$(git -C "$CACHE" rev-parse HEAD)"
  [ "$got" = "$GENERATOR_COMMIT" ] || { echo "tag $GENERATOR_VERSION is $got, expected $GENERATOR_COMMIT" >&2; exit 1; }
  cp "$GEN_RESOLVED" "$CACHE/Package.resolved"
  (cd "$CACHE" && swift build -c release --force-resolved-versions --product swift-openapi-generator >&2)
  printf '%s' "$STAMP" > "$CACHE/.pigapi-stamp"
fi

# 3. Generate into a temporary folder. The generator splits the types over several files (Types.swift,
#    Types+Components+Schemas.swift, ...) next to Client.swift; Generated/ holds exactly what it writes.
"$GEN" generate --config "$CONFIG" --output-directory "$WORK/out" "$WORK/openapi.yaml"
for f in Types.swift Client.swift; do
  [ -s "$WORK/out/$f" ] || { echo "the generator wrote no $f" >&2; exit 1; }
done

if [ "$CHECK" = 1 ]; then
  status=0
  # What git holds must be exactly the working tree (nothing uncommitted, untracked or ignored in Generated/) ...
  dirty="$(git -C "$ROOT" status --porcelain --ignored -- "$OUT")"
  if [ -n "$dirty" ]; then
    echo "Generated/ has changes git does not hold:" >&2; echo "$dirty" >&2; status=1
  fi
  committed="$(git -C "$OUT" ls-files | sort)"
  written="$(cd "$WORK/out" && ls -A | sort)"
  if [ "$committed" != "$written" ]; then
    echo "the files git holds in Generated/ are not the files the generator writes:" >&2
    diff <(echo "$committed") <(echo "$written") >&2 || true
    status=1
  fi
  # ... and the working tree must be byte for byte what the generator writes now.
  if ! diff -r -q "$OUT" "$WORK/out" >/dev/null 2>&1; then
    echo "Generated/ differs from what generator $GENERATOR_VERSION writes for PigTV $REV:" >&2
    diff -r -q "$OUT" "$WORK/out" >&2 || true
    diff -r -u "$OUT" "$WORK/out" 2>/dev/null | head -40 >&2 || true
    status=1
  fi
  # Fixtures copied from the server (rows "| file | test/... |" in Fixtures/README.md) must match the pinned commit.
  copies=0
  while IFS='|' read -r _ file src _; do
    file="$(echo "$file" | xargs)"; src="$(echo "$src" | xargs)"
    case "$src" in *' '*) continue ;; test/*.json) ;; *) continue ;; esac
    copies=$((copies + 1))
    if ! server_file "$src" | cmp -s - "$FIXTURES/$file"; then
      echo "fixture $file is not $src at PigTV $REV" >&2; status=1
    fi
  done < "$FIXTURES/README.md"
  [ "$copies" -gt 0 ] || { echo "Fixtures/README.md names no server copies" >&2; status=1; }
  [ "$status" = 0 ] && echo "PigAPI is up to date (generator $GENERATOR_VERSION, PigTV $REV, $copies server fixtures)"
  exit "$status"
fi

rm -rf "$OUT"
mkdir -p "$OUT"
cp "$WORK/out/"*.swift "$OUT/"
echo "wrote $(ls "$OUT" | wc -l) files to $OUT (generator $GENERATOR_VERSION, PigTV $REV)"
