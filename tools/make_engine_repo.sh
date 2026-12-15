#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 || -z "$1" ]]; then
    echo "Usage: $0 <dest>" >&2
    exit 2
fi

# Resolve relative destinations against the caller's working directory.
dest=$1
[[ "$dest" = /* ]] || dest="$PWD/$dest"
cd "$(dirname "$0")/.."
python3 -B - "$dest" <<'PY'
import re
import shutil
import sys
from pathlib import Path

from tools import theme_pack

target = Path(sys.argv[1]).resolve()
root = theme_pack.ROOT
for directory in ("core", "data", "game", "tools", "tests", "themes", "docs"):
    if root / directory in target.parents:
        sys.exit("Destination would be copied recursively.")
if target.exists() and (not target.is_dir() or any(target.iterdir())):
    sys.exit(f"Destination must be empty: {target}")
pack, _ = theme_pack.selected(["--theme=demo"])
if theme_pack.fallback(pack) != pack:
    sys.exit("The demo must be standalone.")

target.mkdir(parents=True, exist_ok=True)
theme_pack.stage_export(pack, target)
for name in ("tools", "tests"):
    shutil.copytree(root / name, target / name, ignore=shutil.ignore_patterns("__pycache__", "*.pyc", ".DS_Store"))
for name in (".gitignore", "LICENSE"):
    shutil.copyfile(root / name, target / name)
docs = target / "docs"
docs.mkdir()
shutil.copytree(root / "docs/screenshots", docs / "screenshots", ignore=shutil.ignore_patterns(".DS_Store", "*.import"))
for name in ("RULES.md", "THEME_PACK.md", "CAMPAIGN.md", "BATTLE_API.md", "REPLAY.md"):
    shutil.copyfile(root / "docs" / name, docs / name)
guide = (root / "docs/ENGINE.md").read_text(encoding="utf-8")
(docs / "ENGINE.md").write_text(guide.partition("## 搬移前盤點")[0].rstrip()+"\n", encoding="utf-8")
readme = root / "docs/ENGINE_README.md"
shutil.copyfile(readme if readme.exists() else root / "README.md", target / "README.md")

project = target / "project.godot"
settings = re.sub(r'^config/name=.*$', 'config/name="Hexpact Engine"', project.read_text(), flags=re.M)
project.write_text(settings)
presets = target / "export_presets.cfg"
text = re.sub(r'^application/bundle_identifier=.*$', 'application/bundle_identifier="org.hexpact.engine"',
              presets.read_text(), flags=re.M)
text = re.sub(r'^(export_path="build/[^/]+/)[^/"]+\.(exe|app|x86_64)"$', r'\1HexpactEngine.\2"', text, flags=re.M)
presets.write_text(text)
print(f"Hexpact Engine → {target}")
PY
