#!/bin/sh
# Installs the environment spack.yaml, then a clingo for each of its interpreters,
# and pushes clingo and GnuPG to the build cache build/mirror.
#
# Everything is built from source by Spack, with Apple Clang and the SDK of Xcode.
# Run from the root of the repository, with only the directories of the system and
# of Spack on PATH, and spack-packages checked out in ./spack-packages.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
build=$PWD/build

export SPACK_DISABLE_LOCAL_CONFIG=1 SPACK_USER_CACHE_PATH="$build/cache"
export SPACK_ENV="$build/env"
mkdir -p "$SPACK_ENV" && cp "$here/spack.yaml" "$SPACK_ENV"
spack config add "repos:builtin:$PWD/spack-packages/repos/spack_repo/builtin"
spack config add "config:install_tree:root:$build/store"

spack compiler find /usr/bin

# Generic microarchitecture, not the one of the runner.
target=$(spack arch --family --target)
spack config add "packages:all:require:[target=$target]"

# The interpreters and GnuPG.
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

# Every binary runs on macOS $MACOSX_DEPLOYMENT_TARGET, and loads libraries of the
# store and of the system only: Apple Clang searches /usr/local by default.
find "$build/store" -type f \( -perm -u+x -o -name '*.dylib' -o -name '*.so' \) |
  while read -r file; do
    otool -l "$file" 2>/dev/null | awk -v f="$file" '
      $1 == "minos" { print f ": minos " $2 }
      $1 == "name" || $1 == "path" { print f ": " $2 }'
  done > "$build/linkage.txt"
grep -c ': minos ' "$build/linkage.txt"
if grep -v -e ": minos ${MACOSX_DEPLOYMENT_TARGET}.0\$" -e ": $build/store/" \
  -e ': /usr/lib/' -e ': /System/Library/' -e ': @rpath/' -e ': @loader_path' \
  -e ': @executable_path' "$build/linkage.txt"; then
  echo "Binaries above load libraries outside the store and the system" >&2
  exit 1
fi

spack buildcache push --unsigned --without-build-dependencies "$build/mirror"
