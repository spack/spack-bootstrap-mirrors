#!/usr/bin/env spack-python
"""Write the metadata of a bootstrapping source for the binaries of a build cache.

Usage: spack python metadata.py [--url URL] [--tarball URL] MIRROR DIRECTORY

``metadata.yaml`` lists the sha256 sum of each binary by DAG hash. ``clingo.json``, ``gnupg.json``
and ``patchelf.json`` are for versions of Spack that do not read the sums from ``metadata.yaml``.
"""

import argparse
import glob
import gzip
import json
import os
from typing import Dict, List

import spack.deptypes as dt
import spack.spec

METADATA = """\
type: buildcache
description: |
  Buildcache generated from a public workflow using GitHub Actions hosted on GitHub Packages.
  The sha256 checksum of binaries is checked before installation.
info:
  url: {url}
  homepage: https://github.com/spack/spack-bootstrap-mirrors
  releases: https://github.com/spack/spack-bootstrap-mirrors/releases
{tarball}# sha256 sum of the binary of each node, by DAG hash
sha256:
{sha256}
"""

#: Name of the json file of each root spec
JSON_FILES = {"clingo-bootstrap": "clingo", "gnupg": "gnupg", "patchelf": "patchelf"}


def read_mirror(mirror: str) -> Dict[spack.spec.Spec, str]:
    """Return the sha256 sum of the binary of each spec in the build cache."""
    result = {}
    for path in glob.glob(os.path.join(mirror, "v3", "manifests", "spec", "*", "*.json")):
        with open(path, encoding="utf-8") as f:
            # The media types are application/vnd.spack.<kind>.v<version>+<format>
            checksum = {x["mediaType"].split(".")[2]: x["checksum"] for x in json.load(f)["data"]}
        blob = os.path.join(mirror, "blobs", "sha256", checksum["spec"][:2], checksum["spec"])
        with gzip.open(blob, mode="rt", encoding="utf-8") as f:
            spec = spack.spec.Spec.from_dict(json.load(f))
        result[spec] = checksum["install"]
    return result


def json_entry(root: spack.spec.Spec, sha256: Dict[str, str]) -> dict:
    """Return the entry of a root spec in a json file: a spec that selects it, and the binaries
    to install for it."""
    spec_str = root.format("{name}{@version} platform={platform} target={target}")
    if root.name == "clingo-bootstrap":
        # libstdc++ is linked statically, and the interpreter of the host loads the module
        spec_str += f" +python ^python@{root['python'].version.up_to(2)}"
        nodes: List[spack.spec.Spec] = [root]
    else:
        nodes = list(root.traverse(order="post", deptype=dt.LINK | dt.RUN))
    binaries = [(s.name, s.dag_hash(), sha256[s.dag_hash()]) for s in nodes if not s.external]
    return {"spec": spec_str, "binaries": binaries}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.partition("\n")[0])
    parser.add_argument("--url", help="URL of the build cache [default: its relative path]")
    parser.add_argument("--tarball", help="URL of a tarball of the build cache")
    parser.add_argument("mirror", help="directory of the build cache")
    parser.add_argument("directory", help="directory to write the metadata to")
    args = parser.parse_args()

    specs = read_mirror(args.mirror)
    sha256 = {spec.dag_hash(): checksum for spec, checksum in specs.items()}
    os.makedirs(args.directory, exist_ok=True)

    with open(os.path.join(args.directory, "metadata.yaml"), "w", encoding="utf-8") as f:
        f.write(
            METADATA.format(
                url=args.url or os.path.relpath(args.mirror, args.directory),
                tarball=f"  tarball: {args.tarball}\n" if args.tarball else "",
                sha256="\n".join(f"  {k}: {v}" for k, v in sorted(sha256.items())),
            )
        )

    for name, filename in JSON_FILES.items():
        entries = [json_entry(s, sha256) for s in specs if s.name == name]
        if not entries:
            raise SystemExit(f"no {name} in {args.mirror}")
        entries.sort(key=lambda entry: entry["spec"])
        with open(os.path.join(args.directory, f"{filename}.json"), "w", encoding="utf-8") as f:
            json.dump({"verified": entries}, f, indent=2)
            f.write("\n")


if __name__ == "__main__":
    main()
