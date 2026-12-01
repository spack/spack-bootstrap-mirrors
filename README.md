# Spack Bootstrap Mirrors

[Spack](https://github.com/spack/spack) needs a few tools that are often missing on
the machines where it runs. It
[bootstraps](https://spack.readthedocs.io/en/latest/bootstrapping.html) them from the
binaries built in this repository:

1. `clingo`: needed to concretize specs
2. `GnuPG`: needed to sign and verify binaries
3. `patchelf`: needed to relocate binaries on `linux`

## Supported platforms

Platform | Compatibility | Compiler | Architecture | Python
---------|---------------|----------|--------------|-------
`linux`  | `glibc 2.28` or later | `GCC 14` | `x86_64`, `aarch64` | 3.6-3.15
`darwin` | `macOS 11` or later | `Apple Clang` | `x86_64`, `aarch64` | 3.8-3.15

`clingo` is a Python extension, so it is built once per Python version. It links
`libstdc++` statically. `GnuPG` and `patchelf` are built once per platform and
architecture.

## How the binaries are built

[`.github/workflows/build.yml`](.github/workflows/build.yml) builds everything from
source with Spack, on GitHub-hosted runners of the target architecture. Spack,
spack-packages and the Linux image are pinned by commit and digest at the top of the
workflow.

### Linux

[`linux/build.sh`](linux/build.sh) runs in the
[`ghcr.io/spack/linux-gnu`](https://github.com/spack/gitlab-runners) image and
installs the environment [`linux/spack.yaml`](linux/spack.yaml). The image is the
runtime of AlmaLinux 8 (bash, coreutils and glibc 2.28) with GCC 14 and the tools
Spack needs, all built from source by Spack. On top of that the build depends on:

- the source tarballs of CPython listed in [`linux/python.sha256`](linux/python.sha256).
  The interpreters are built without optional modules and are used only to compile
  `clingo`. Spack replaces them with the Python of the host when it bootstraps.
- the sources Spack fetches for the packages it builds, verified by the checksums
  in spack-packages.

Nothing else is downloaded: no distribution packages, no pre-built Python, and Spack
itself does not have to bootstrap, since the image already has `clingo`.

### macOS

The binaries are built on the runners, with the Python interpreters of
`actions/setup-python` and a few build tools from Homebrew.
[`macos/gnupg.patch`](macos/gnupg.patch) disables internationalization in `GnuPG`,
so that it does not link to `libintl` of the runner.

## Build cache and metadata

The `metadata` job merges the binaries into one build cache, and
[`metadata.py`](metadata.py) writes the metadata of a bootstrapping source for it.
`metadata.yaml` lists the sha256 sum of every binary by DAG hash, which is what Spack
verifies before it installs one. `clingo.json`, `gnupg.json` and `patchelf.json` have
the same sums for versions of Spack that do not read them from `metadata.yaml`.

The `test` job then runs [`test.sh`](test.sh), which bootstraps Spack from these
binaries alone. To try the `bootstrap` artifact of a workflow run yourself:

```console
$ spack bootstrap add --trust test <artifact>/metadata
```

## Releases

Pushing a `v*` tag runs the same workflow, and in addition:

1. the build jobs push their binaries to
   `oci://ghcr.io/spack/bootstrap-buildcache-<tag>` with [`push.sh`](push.sh),
2. the `release` job indexes that build cache and drafts a GitHub release with
   `metadata.yaml`, the json files and `bootstrap-buildcache.tar.gz` (the same build
   cache, for `spack bootstrap mirror`), all with a
   [build provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations).

Publish the draft, and copy `metadata.yaml` to a directory of
[`share/spack/bootstrap`](https://github.com/spack/spack/tree/develop/share/spack/bootstrap)
in Spack. Reviewers can check where it comes from with:

```console
$ gh attestation verify metadata.yaml --repo spack/spack-bootstrap-mirrors
```

The Spack commit of the workflow should not be newer than the oldest Spack that is
going to use the binaries, as it has to be able to read the build cache.
