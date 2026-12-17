#!/bin/sh
# Pushes installed specs and their runtime dependencies to the build cache of a
# release on GitHub Packages. Without arguments: the active environment.
set -eu

spack mirror add --unsigned \
  --oci-username-variable GITHUB_ACTOR --oci-password-variable GITHUB_TOKEN \
  release "$OCI_MIRROR"

# The first pushes of a release create its package, and GitHub Packages can refuse
# some of their concurrent uploads meanwhile. Specs already pushed are skipped.
for attempt in 1 2 3; do
  spack buildcache push --without-build-dependencies release "$@" && exit 0
  echo "Push attempt $attempt failed" >&2
  sleep 30
done
exit 1
