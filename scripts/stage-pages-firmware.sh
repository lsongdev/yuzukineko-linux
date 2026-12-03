#!/bin/sh
# Copy the two public release assets into the site deployment artifact.
set -eu
output=$1
repository=${GH_REPO:-lsongdev/yuzukineko-linux}
image=YuzukiNeko-F101S3-RV32-USB.img
tag=$(gh release view --repo "$repository" --json tagName --jq .tagName)
case "$tag" in v[0-9]*) ;; *) echo 'Unexpected release tag' >&2; exit 1 ;; esac
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
gh release download "$tag" --repo "$repository" --dir "$stage" --pattern "$image" --pattern SHA256SUMS
python3 - "$tag" "$stage" "$output" "$image" <<'PYTHON'
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

tag, source, output, image = sys.argv[1:]
source, output = Path(source), Path(output)
if not re.fullmatch(r"v[0-9]+(?:\.[0-9]+){2}(?:[-.][a-z0-9.]+)?", tag, re.I):
    raise SystemExit("Unexpected release tag")
payload = source / image
checksums = source / "SHA256SUMS"
if payload.stat().st_size != 16 * 1024 * 1024 or checksums.stat().st_size > 65536:
    raise SystemExit("Unexpected release asset size")
pattern = re.compile(r"([0-9a-f]{64})[ \t]+\*?" + re.escape(image), re.I)
matches = [match for line in checksums.read_text().splitlines() if (match := pattern.fullmatch(line))]
if len(matches) != 1 or matches[0][1].lower() != hashlib.file_digest(payload.open("rb"), "sha256").hexdigest():
    raise SystemExit("Release image SHA-256 does not match")
destination = output / tag
destination.mkdir(parents=True, exist_ok=True)
for asset in (payload, checksums):
    shutil.copyfile(asset, destination / asset.name)
(output / "latest.json").write_text(json.dumps({"tag": tag}) + "\n")
print(f"Staged and verified {tag}")
PYTHON
