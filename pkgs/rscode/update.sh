#!/usr/bin/env nix-shell
#!nix-shell -i bash -p bash coreutils curl jq nix nix-prefetch-github gnused
set -euo pipefail

pkg_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sources_json="$pkg_dir/sources.json"

json_get() { jq -r "$1" "$sources_json"; }
json_set() {
  local tmp
  tmp="$(mktemp)"
  jq "$@" "$sources_json" > "$tmp"
  mv "$tmp" "$sources_json"
}

prefetch_github() {
  local owner="$1" repo="$2" rev="$3"
  nix-prefetch-github "$owner" "$repo" --rev "$rev" --json | jq -r '.hash'
}

fake_hash="sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

extract_got_hash() {
  sed -n 's/.*got:[[:space:]]*//p' "$1" | tail -n1 | tr -d '[:space:]'
}

build_attr() {
  local attr="$1" log="$2"
  (cd "$pkg_dir/../.." && nix build --impure --no-link --expr "(import ./default.nix { pkgs = import <nixpkgs> {}; }).rscode.${attr}" 2>&1 | tee "$log") || true
}

version="${1:-}"
if [ -z "$version" ]; then
  version="$(curl -fsSL https://api.github.com/repos/rokartur/rscode/releases/latest | jq -r '.tag_name' | sed 's/^v//')"
fi

tmpdir=""

echo "Updating rscode to $version" >&2

# Update RSCode source
old_version="$(json_get '.version')"
rscode_rev="v${version}"
rscode_hash="$(prefetch_github rokartur rscode "$rscode_rev")"
json_set --arg v "$version" --arg rev "$rscode_rev" --arg hash "$rscode_hash" \
  '.version=$v | .rscode.rev=$rev | .rscode.hash=$hash'

# Determine matching VS Code version from RSCode release metadata if present.
# Fallback: keep existing vscodeVersion unless explicitly passed as second arg.
vscode_version="${2:-$(json_get '.vscodeVersion')}"
if [ -n "${2:-}" ]; then
  :
else
  # Try to read VS Code base version from RSCode's port/product.json in fetched source.
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT
  curl -fsSL "https://raw.githubusercontent.com/rokartur/rscode/${rscode_rev}/port/product.json" -o "$tmpdir/product.json" || true
  curl -fsSL "https://raw.githubusercontent.com/rokartur/rscode/${rscode_rev}/README.md" -o "$tmpdir/README.md" || true
  if [ -s "$tmpdir/README.md" ]; then
    guessed="$(sed -n 's/.*VS Code \([0-9][0-9.]*\).*/\1/p' "$tmpdir/README.md" | head -n1)"
    if [ -n "$guessed" ]; then
      vscode_version="$guessed"
    fi
  fi
fi

echo "Using VS Code version $vscode_version" >&2
vscode_hash="$(prefetch_github microsoft vscode "$vscode_version")"
json_set --arg v "$vscode_version" --arg hash "$vscode_hash" \
  '.vscodeVersion=$v | .vscode.rev=$v | .vscode.hash=$hash'

# Recompute cargo vendor hash.
json_set --arg h "$fake_hash" '.cargoVendorHash=$h'
log="$(mktemp)"
trap 'rm -rf "$tmpdir" "$log"' EXIT
build_attr "cargoDeps" "$log"
cargo_hash="$(extract_got_hash "$log")"
if [ -z "$cargo_hash" ]; then
  echo "Failed to compute cargo vendor hash. See $log" >&2
  exit 1
fi
json_set --arg h "$cargo_hash" '.cargoVendorHash=$h'

# Recompute pnpm deps hashes (root + build).
json_set --arg h "$fake_hash" '.pnpmDeps.rootHash=$h | .pnpmDeps.buildHash=$h'
log="$(mktemp)"
build_attr "vscodePnpmDeps" "$log"
root_hash="$(extract_got_hash "$log")"
if [ -z "$root_hash" ]; then
  echo "Failed to compute root pnpm deps hash. See $log" >&2
  exit 1
fi
json_set --arg h "$root_hash" '.pnpmDeps.rootHash=$h'

log="$(mktemp)"
build_attr "vscodeBuildPnpmDeps" "$log"
build_hash="$(extract_got_hash "$log")"
if [ -z "$build_hash" ]; then
  echo "Failed to compute build pnpm deps hash. See $log" >&2
  exit 1
fi
json_set --arg h "$build_hash" '.pnpmDeps.buildHash=$h'

cat >&2 <<EOF
Updated $sources_json
- rscode: $old_version -> $version
- vscode: $vscode_version

Manual follow-ups (may change between releases):
- builtinExtensions versions/URLs/hashes (from RSCode port/product.json)
- tsrs version/hashes
- electronHeaders url/hash
- ghosttyZigDeps pins/hashes (from libghostty-vt-sys build)
- ghostty source rev/hash if RSCode bumped libghostty-vt
EOF
