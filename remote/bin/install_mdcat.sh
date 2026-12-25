#!/usr/bin/env bash
#
# Installs mdcat ("cat for Markdown") on Ubuntu from the release binaries at
# https://github.com/BIRSAx2/mdcat, together with its man page, its bash
# completions, and the mdless and mdpick links.
#
# The release binaries are linked against glibc 2.39 and OpenSSL 3, so this
# needs Ubuntu 24.04 or newer, on x86_64 or arm64.
#
# Usage:
#     bash install_mdcat.sh
#     MDCAT_VERSION=2.20.2 bash install_mdcat.sh    # a different release
#     PREFIX="$HOME/.local" bash install_mdcat.sh   # per-user, without sudo
#
# Safe to run again: the files are replaced in place.

set -euo pipefail

MDCAT_VERSION="${MDCAT_VERSION:-2.21.0}"
PREFIX="${PREFIX:-/usr/local}"
# What the 2.21.0 binaries ask for. Ubuntu 22.04 has glibc 2.35.
MIN_GLIBC="2.39"

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# sudo only where the prefix needs it, so a prefix in $HOME works without it.
need_sudo=1
if [[ $EUID -eq 0 ]] || { mkdir -p "$PREFIX" 2>/dev/null && [[ -w $PREFIX ]]; }; then
  need_sudo=0
fi
as_root() { if (( need_sudo )); then sudo "$@"; else "$@"; fi; }

# ---------------------------------------------------------------------------
log "Checking this machine"
# ---------------------------------------------------------------------------
case "$(uname -m)" in
  x86_64)        target="x86_64-unknown-linux-gnu" ;;
  aarch64|arm64) target="aarch64-unknown-linux-gnu" ;;
  *) die "No mdcat release binary for $(uname -m). Only x86_64 and arm64 are published." ;;
esac

glibc_version="$(getconf GNU_LIBC_VERSION | awk '{print $2}')" \
  || die "Could not read the glibc version. Is this a glibc-based Linux such as Ubuntu?"
dpkg --compare-versions "$glibc_version" ge "$MIN_GLIBC" \
  || die "mdcat $MDCAT_VERSION needs glibc $MIN_GLIBC or newer (Ubuntu 24.04+). This machine has $glibc_version."
echo "$(uname -m), glibc $glibc_version"

# b2sum and tar are part of every Ubuntu install; curl is missing from minimal
# images. The libraries the binary loads are named libssl3t64 from 24.04 on.
# (No grep -q: it would exit early and fail the pipeline through SIGPIPE.)
if ! command -v curl >/dev/null || ! ldconfig -p | grep 'libssl\.so\.3' >/dev/null; then
  # Another apt job may hold the package lock on a new instance, so wait for it.
  as_root apt-get -o DPkg::Lock::Timeout=300 update
  as_root env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y \
    curl ca-certificates libssl3t64 zlib1g
fi

# ---------------------------------------------------------------------------
log "Downloading mdcat $MDCAT_VERSION"
# ---------------------------------------------------------------------------
name="mdcat-$MDCAT_VERSION-$target"
archive="$name.tar.gz"
base_url="https://github.com/BIRSAx2/mdcat/releases/download/mdcat-$MDCAT_VERSION"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

curl -fsSL --retry 3 -o "$tmp/$archive" "$base_url/$archive" \
  || die "Could not download $base_url/$archive. Is $MDCAT_VERSION a published release?"
curl -fsSL --retry 3 -o "$tmp/B2SUMS.txt" "$base_url/B2SUMS.txt" \
  || die "Could not download $base_url/B2SUMS.txt"

# The file lists every platform's archive. --ignore-missing skips the ones not
# downloaded, and b2sum still fails if this archive is not listed at all.
(cd "$tmp" && b2sum --check --strict --ignore-missing B2SUMS.txt) \
  || die "The checksum of $archive does not match the one published with the release."

tar -xzf "$tmp/$archive" -C "$tmp"
src="$tmp/$name"
[[ -x $src/mdcat ]] || die "$archive does not contain the mdcat binary where expected."

# ---------------------------------------------------------------------------
log "Installing into $PREFIX"
# ---------------------------------------------------------------------------
bin_dir="$PREFIX/bin"
man_dir="$PREFIX/share/man/man1"
completion_dir="$PREFIX/share/bash-completion/completions"

as_root install -D -m 0755 "$src/mdcat" "$bin_dir/mdcat"
as_root install -D -m 0644 "$src/mdcat.1" "$man_dir/mdcat.1"

# mdcat looks at the name it is run as: mdless pages its output, and mdpick
# opens a fuzzy file picker (which needs fzf: sudo apt-get install -y fzf).
for alias in mdless mdpick; do
  as_root ln -sf mdcat "$bin_dir/$alias"
  as_root ln -sf mdcat.1 "$man_dir/$alias.1"
done

# Completions are not essential, so a failure here does not undo the install.
for cmd in mdcat mdless mdpick; do
  if "$bin_dir/$cmd" --completions bash >"$tmp/$cmd.bash" 2>/dev/null; then
    as_root install -D -m 0644 "$tmp/$cmd.bash" "$completion_dir/$cmd"
  else
    echo "Skipped the bash completions for $cmd."
  fi
done

# ---------------------------------------------------------------------------
log "Verifying the install"
# ---------------------------------------------------------------------------
"$bin_dir/mdcat" --version || die "$bin_dir/mdcat was installed but does not run."

case ":$PATH:" in
  *":$bin_dir:"*) ;;
  *) printf '\nNote: %s is not on your PATH. Add it with:\n    export PATH="%s:$PATH"\n' "$bin_dir" "$bin_dir" ;;
esac

cat <<EOF

mdcat is installed. Try:

    mdcat README.md          # render a Markdown file
    mdless README.md         # the same, in a pager
    mdcat --list-themes      # preview the built-in colour themes

EOF
