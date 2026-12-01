#!/bin/sh
# Installs the environment spack.yaml, then a clingo for each of its interpreters,
# and pushes clingo, GnuPG and patchelf to the build cache /build/mirror.
#
# Runs in ghcr.io/spack/linux-gnu: gcc and the tools Spack needs, built from
# source by Spack on AlmaLinux 8's glibc 2.28, which becomes the minimum glibc
# of the binaries. Mounts: /spack, /spack-packages, /build and this directory.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
view=/opt/view

export PATH="/spack/bin:$PATH" SPACK_DISABLE_LOCAL_CONFIG=1 SPACK_USER_CACHE_PATH=/tmp/spack
export SPACK_ENV=/build/env
mkdir "$SPACK_ENV" && cp "$here/spack.yaml" "$SPACK_ENV"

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

# The interpreters, GnuPG and patchelf.
spack install --fail-fast

# Replace each interpreter with a clingo built for it. The interpreter becomes
# an external, like the python of the host that Spack swaps in when it bootstraps.
pythons=$(spack --color=never find --format '{version} {prefix}' python)
echo "$pythons" | while read -r version python; do
  spack external find --not-buildable --path "$python/bin" python
  spack remove "python@${version%.*}"
  spack add "clingo-bootstrap@spack +optimized ~docs ^python@$version"
done

spack concretize
# A package's own `require` would take precedence over the one for `all`.
test "$(spack --color=never find -c --format '{target}' | awk '{print $NF}' | sort -u)" = "$target"
spack install --fail-fast

# Every clingo is importable by its interpreter.
clingos=$(spack --color=never find --format '{prefix} {^python.prefix}' clingo-bootstrap)
echo "$clingos" | while read -r clingo python; do
  PYTHONPATH=$(echo "$clingo"/lib/python*/site-packages) "$python/bin/python3" -c \
    'import clingo, sys; print("python", sys.version.split()[0], "clingo", clingo.__version__)'
done

spack buildcache push --unsigned --without-build-dependencies /build/mirror
