#!/bin/sh
# Bootstraps Spack from the binaries of a bootstrapping source only, and runs them.
# Usage: test.sh <metadata directory>
set -eu

metadata=$(cd "$1" && pwd)
tmp=$(mktemp -d)

# Spack bootstraps what it does not find: hide the system's GnuPG.
mkdir "$tmp/bin"
IFS=:
for dir in $PATH; do
  for exe in "$dir"/*; do
    case ${exe##*/} in
      gpg*) continue ;;
    esac
    # The first in PATH wins.
    if [ -x "$exe" ] && [ ! -e "$tmp/bin/${exe##*/}" ]; then
      ln -s "$exe" "$tmp/bin"
    fi
  done
done
unset IFS
export PATH="$tmp/bin"

# The only bootstrapping source, and a store of its own.
cat > "$tmp/bootstrap.yaml" <<EOF
bootstrap:
  root: $tmp/root
  sources::
  - name: test
    metadata: $metadata
  trusted::
    test: true
EOF
spack() { command spack --config-scope "$tmp" "$@"; }

# clingo concretizes a package that does not need a compiler, and gpg runs.
spack spec ca-certificates-mozilla
spack gpg list
spack -b find
