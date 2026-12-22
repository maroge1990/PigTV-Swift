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

# 2. The generator at the pinned commit, built with the pinned dependency versions. The cache folder is named by
#    the generator commit and the resolved file's checksum, and a build is made in a private folder and moved into
#    place only when finished, so runs with other pins (or at the same time) never share or half-see a build.
#    The resolved file is read once, into a snapshot that both names the cache folder and is built with. Builds of
#    one key are serialised by a lock folder held from the cache check to the publish.
cp "$GEN_RESOLVED" "$WORK/generator.resolved"
CACHE_ROOT="${PIGAPI_TOOL_CACHE:-$HOME/.cache/pigapi-generator}"
CACHE="$CACHE_ROOT/$GENERATOR_VERSION-$GENERATOR_COMMIT-$(cksum < "$WORK/generator.resolved" | cut -d' ' -f1)"
GEN="$CACHE/.build/release/swift-openapi-generator"
if [ ! -x "$GEN" ]; then
  mkdir -p "$CACHE_ROOT"
  LOCK="$CACHE.lock"
  waited=0
  until mkdir "$LOCK" 2>/dev/null; do
    sleep 5; waited=$((waited + 5))
    [ "$waited" -lt 1800 ] || { echo "$LOCK held for 30 min; remove it if no build is running" >&2; exit 1; }
  done
  STAGE=""
  trap 'rm -rf "$WORK" ${STAGE:+"$STAGE"}; rmdir "$LOCK" 2>/dev/null || true' EXIT   # set before anything can fail
  STAGE="$(mktemp -d "$CACHE_ROOT/.staging.XXXXXX")"   # same filesystem as the cache, so the publish is a rename
  if [ ! -x "$GEN" ]; then   # another run may have built it while this one waited
    rm -rf "$CACHE"
    BUILD="$STAGE/generator"
    git clone -q --depth 1 --branch "$GENERATOR_VERSION" "$GENERATOR_REPO" "$BUILD"
    got="$(git -C "$BUILD" rev-parse HEAD)"
    [ "$got" = "$GENERATOR_COMMIT" ] || { echo "tag $GENERATOR_VERSION is $got, expected $GENERATOR_COMMIT" >&2; exit 1; }
    cp "$WORK/generator.resolved" "$BUILD/Package.resolved"
    (cd "$BUILD" && swift build -c release --force-resolved-versions --product swift-openapi-generator >&2)
    mv "$BUILD" "$CACHE"
  fi
  rm -rf "$STAGE"
  rmdir "$LOCK"
  trap 'rm -rf "$WORK"' EXIT
  [ -x "$GEN" ] || { echo "no generator at $GEN after the build" >&2; exit 1; }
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
  # ... HEAD holds exactly the generated file names, each a regular file whose committed bytes are what the generator
  # writes (a symlink or a file only on disk does not count) ...
  REL_OUT="${OUT#"$ROOT"/}"
  committed="$(git -C "$ROOT" ls-tree HEAD -- "$REL_OUT/" | awk -F'\t' '{print $2}' | sed "s#^$REL_OUT/##" | sort)"
  written="$(cd "$WORK/out" && ls -A | sort)"
  if [ "$committed" != "$written" ]; then
    echo "the files HEAD holds in Generated/ are not the files the generator writes:" >&2
    diff <(echo "$committed") <(echo "$written") >&2 || true
    status=1
  fi
  while IFS=$'\t' read -r meta path; do
    [ -n "$path" ] || continue
    read -r mode type sha <<< "$meta"
    name="${path#"$REL_OUT"/}"
    if [ "$mode" != 100644 ] || [ "$type" != blob ]; then
      echo "HEAD holds $name as $type $mode, not a regular file" >&2; status=1; continue
    fi
    [ -f "$WORK/out/$name" ] || continue
    git -C "$ROOT" cat-file blob "$sha" | cmp -s - "$WORK/out/$name" \
      || { echo "HEAD's $name is not what the generator writes" >&2; status=1; }
  done < <(git -C "$ROOT" ls-tree HEAD -- "$REL_OUT/")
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
