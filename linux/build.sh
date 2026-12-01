#!/bin/sh
# Builds clingo (for every Python), GnuPG and patchelf, and pushes them to the
# build cache /build/mirror.
#
# Runs in ghcr.io/spack/linux-gnu: gcc and the tools Spack needs, built from
# source by Spack on AlmaLinux 8's glibc 2.28, which becomes the minimum glibc
# of the binaries. Mounts: /spack, /spack-packages, /build and this directory.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
view=/opt/view

# curl and make are in the view of the image, but not on PATH.
tools() { PATH="$view/bin:$PATH" "$@"; }

# The interpreters to build clingo for: CPython without optional modules. Only
# their headers matter for the binaries; Spack replaces python by the one of
# the host when it bootstraps.
mkdir /tmp/python && cd /tmp/python
while read -r sha256 tarball; do
  version=${tarball#Python-} version=${version%.tgz}
  tools curl -fsSLO "https://www.python.org/ftp/python/$version/$tarball"
  echo "$sha256  $tarball" | sha256sum -c
  tar -xzf "$tarball"
  (
    cd "Python-$version" \
      && tools ./configure --prefix="/build/python/$version" --without-ensurepip \
      && tools make -j"$(nproc)" \
      && tools make install
  ) > "$version.log" 2>&1 || { tail -n 100 "$version.log"; exit 1; }
done < "$here/python.sha256"

export PATH="/spack/bin:$PATH" SPACK_DISABLE_LOCAL_CONFIG=1 SPACK_USER_CACHE_PATH=/tmp/spack
export SPACK_ENV=/build/env
mkdir "$SPACK_ENV" && cp "$here/spack.yaml" "$SPACK_ENV"

for python in /build/python/*; do
  spack external find --not-buildable --path "$python/bin" python
  spack add "clingo-bootstrap@spack +optimized ~docs ^python@${python##*/}"
done

# The compiler and a few build tools of the image. The tools are registered by
# their own prefix: the view would expose everything else in the image too.
spack compiler find "$view/gcc/bin"
set --
for exe in gawk make curl; do
  set -- "$@" --path "$(dirname "$(readlink -f "$view/bin/$exe")")"
done
spack external find --not-buildable "$@" gawk gmake curl

# Generic microarchitecture, not the one of the runner.
target=$(uname -m)
spack config add "packages:all:require:[target=$target]"

spack concretize
# A package's own `require` would take precedence over the one for `all`.
test "$(spack find -c --format '{target}' | awk '{print $NF}' | sort -u)" = "$target"
spack install --fail-fast

# Every clingo is importable by its interpreter.
clingos=$(spack find --format '{prefix} {^python.prefix}' clingo-bootstrap)
echo "$clingos" | while read -r clingo python; do
  PYTHONPATH=$(echo "$clingo"/lib/python*/site-packages) "$python/bin/python3" -c \
    'import clingo, sys; print("python", sys.version.split()[0], "clingo", clingo.__version__)'
done

spack buildcache push --unsigned --without-build-dependencies /build/mirror
