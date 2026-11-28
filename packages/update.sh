#!/usr/bin/env nix
#!nix shell --ignore-environment nixpkgs#cacert nixpkgs#coreutils nixpkgs#curl nixpkgs#gnused nixpkgs#gnugrep nixpkgs#gawk nixpkgs#nix nixpkgs#bash --command bash

# Update the manually-packaged apps in this directory: refresh version(s) and
# hash(es) in place so a plain `nh os build` picks up the new release.
#
# Usage: ./update.sh <package|all> [version]
#
#   all                        update every package below to its latest
#   claude-code    [version]   refresh claude-code-manifest.json   (default: latest)
#   claude-desktop [version]   bump version + both .deb hashes      (default: latest in apt index)
#   f5vpn-ng                   re-prefetch the latest linux_f5vpn.x86_64.deb
#   spytify        [version]   bump version + src and vendor hashes (default: latest GitHub release)
#
# f5vpn-ng tracks a fixed "latest" URL on Airbus's portal, so it takes no
# version argument.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

# Prefetch a URL into the store and echo its SRI hash (sha256-...).
prefetch_sri() {
  nix store prefetch-file --json "$1" \
    | sed -n 's/.*"hash":"\([^"]*\)".*/\1/p'
}

# Echo the tag of a GitHub repo's latest release.
latest_release() {
  curl -fsSL "https://api.github.com/repos/$1/releases/latest" \
    | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p'
}

# Read the SHA256 hex from the apt Packages stanza (on stdin) whose Version is $1.
sha256_for_version() {
  awk -v ver="$1" 'BEGIN { RS = ""; FS = "\n" } {
    v = ""; s = "";
    for (i = 1; i <= NF; i++) {
      if ($i ~ /^Version: /) { v = substr($i, 10) }
      if ($i ~ /^SHA256: /)  { s = substr($i, 9)  }
    }
    if (v == ver) { print s; exit }
  }'
}

update_claude_code() {
  local base="https://downloads.claude.ai/claude-code-releases"
  local version="${1:-$(curl -fsSL "$base/latest")}"
  local current
  current=$(sed -n 's/^  "version": "\([^"]*\)",$/\1/p' claude-code-manifest.json)
  if [ "$version" = "$current" ]; then
    echo "claude-code: already up to date"
    return
  fi
  curl -fsSL "$base/$version/manifest.zst.json" --output claude-code-manifest.json
  echo "claude-code: manifest updated to $version"
}

update_claude_desktop() {
  local dist="https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main"
  local version="$1"
  if [ -z "$version" ]; then
    version=$(curl -fsSL "$dist/binary-amd64/Packages" \
      | awk '/^Version: /{print $2}' | sort -V | tail -1)
  fi
  # Both arch hashes (hex) come straight from the apt Packages index.
  local amd64 arm64
  amd64=$(curl -fsSL "$dist/binary-amd64/Packages" | sha256_for_version "$version")
  arm64=$(curl -fsSL "$dist/binary-arm64/Packages" | sha256_for_version "$version")
  if [ -z "$amd64" ] || [ -z "$arm64" ]; then
    echo "claude-desktop: version $version not found in apt index" >&2
    exit 1
  fi
  if grep -q "version = \"$version\";" claude-desktop.nix \
    && grep -q "sha256 = \"$amd64\";" claude-desktop.nix \
    && grep -q "sha256 = \"$arm64\";" claude-desktop.nix; then
    echo "claude-desktop: already up to date"
    return
  fi
  sed -i \
    -e "s/version = \"[^\"]*\";/version = \"$version\";/" \
    -e "/_amd64.deb/{n;s/sha256 = \"[^\"]*\"/sha256 = \"$amd64\"/;}" \
    -e "/_arm64.deb/{n;s/sha256 = \"[^\"]*\"/sha256 = \"$arm64\"/;}" \
    claude-desktop.nix
  echo "claude-desktop: bumped to $version"
}

update_f5vpn_ng() {
  local sri
  sri=$(prefetch_sri "https://axess.airbus.com/public/download/linux_f5vpn.x86_64.deb")
  if grep -q "hash = \"$sri\";" f5vpn-ng.nix; then
    echo "f5vpn-ng: already up to date"
    return
  fi
  sed -i "s|hash = \"sha256-[^\"]*\"|hash = \"$sri\"|" f5vpn-ng.nix
  echo "f5vpn-ng: hash updated to $sri (check the .deb's Version: against f5vpn-ng.nix)"
}

# Echo the SRI hash nix reports for a fixed-output attribute of the
# khazad-dum package set whose hash has been blanked. path: rather than the
# git flake, so files jj hasn't exported yet are seen.
fod_hash() {
  local log sri
  if log=$(nix build --no-link --impure --expr \
    "(builtins.getFlake \"path:$(dirname "$PWD")\").nixosConfigurations.khazad-dum.pkgs.$1" 2>&1); then
    echo "$1: built with an empty hash, expected a mismatch" >&2
    exit 1
  fi
  sri=$(sed -n 's/.*got: *\(sha256-[^ ]*\).*/\1/p' <<<"$log")
  if [ -z "$sri" ]; then
    echo "$log" >&2
    echo "$1: no hash mismatch in the build output above" >&2
    exit 1
  fi
  echo "$sri"
}

update_spytify() {
  local version="${1:-$(latest_release spytify/spytify)}"
  if grep -q "version = \"$version\";" spytify.nix; then
    echo "spytify: already up to date"
    return
  fi
  local src_sri
  src_sri=$(nix store prefetch-file --unpack --json \
    "https://github.com/spytify/spytify/archive/refs/tags/$version.tar.gz" \
    | sed -n 's/.*"hash":"\([^"]*\)".*/\1/p')
  # An empty vendorHash makes buildGoModule fail and print the real one.
  sed -i \
    -e "s/version = \"[^\"]*\";/version = \"$version\";/" \
    -e "s|^    hash = \"sha256-[^\"]*\"|    hash = \"$src_sri\"|" \
    -e "s|vendorHash = \"[^\"]*\"|vendorHash = \"\"|" \
    spytify.nix
  local vendor_sri
  vendor_sri=$(fod_hash spytify.goModules)
  sed -i "s|vendorHash = \"\"|vendorHash = \"$vendor_sri\"|" spytify.nix
  echo "spytify: bumped to $version (postPatch --replace-fail lines may need a look)"
}

case "${1:-}" in
  all)
    update_claude_code
    update_claude_desktop ""
    update_f5vpn_ng
    update_spytify
    ;;
  claude-code)    update_claude_code    "${2:-}" ;;
  claude-desktop) update_claude_desktop "${2:-}" ;;
  f5vpn-ng)       update_f5vpn_ng ;;
  spytify)        update_spytify        "${2:-}" ;;
  "" | -h | --help | help)
    sed -n '4,16p' "$0"
    ;;
  *)
    echo "unknown package: ${1:-}" >&2
    echo "  known: all, claude-code, claude-desktop, f5vpn-ng, spytify" >&2
    exit 1
    ;;
esac
