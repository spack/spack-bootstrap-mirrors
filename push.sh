#!/bin/sh
# Pushes installed specs and their runtime dependencies to the build cache of a
# release on GitHub Packages. Without arguments: the active environment.
set -eu

spack mirror add --unsigned \
  --oci-username-variable GITHUB_ACTOR --oci-password-variable GITHUB_TOKEN \
  release "$OCI_MIRROR"
spack buildcache push --without-build-dependencies release "$@"
