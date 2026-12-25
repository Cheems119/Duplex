"""Collect notices from the locked Cargo sources after cargo fetch and flutter pub get."""
import json
import subprocess
import tomllib
from pathlib import Path
from urllib.request import url2pathname

root = Path(__file__).resolve().parents[1]
assets = root / "app/assets/licenses"
packages = json.loads((root / "app/.dart_tool/package_config.json").read_text("utf-8"))
frb = next(p for p in packages["packages"] if p["name"] == "flutter_rust_bridge")
frb_root = Path(url2pathname(frb["rootUri"].removeprefix("file://")))
metadata = json.loads(subprocess.check_output(
    ["cargo", "metadata", "--locked", "--offline", "--format-version", "1"],
    cwd=root / "rust",
))
notices = {}
for p in sorted(metadata["packages"], key=lambda x: (x["name"], x["version"])):
    if p["id"] in metadata["workspace_members"]:
        continue
    crate = Path(p["manifest_path"]).parent
    name = p["name"]
    version = p["version"]
    if name in ("flutter_rust_bridge", "flutter_rust_bridge_macros"):
        # The matching Dart distribution ships the project license.
        if (f"version: {version}" not in (frb_root / "pubspec.yaml").read_text("utf-8")
                or p["license"] != "MIT"):
            raise ValueError("Check the bridge version and license")
        paths = [frb_root / "LICENSE"]
    elif name == "dart-sys" and version == "4.1.5":
        # Apache-2.0 option for the crate, plus the vendored SDK notice.
        paths = [assets / "material-symbols.txt", crate / "dart-sdk/LICENSE"]
    elif name == "allo-isolate" and version == "0.1.27":
        paths = [crate / "LICENSE"]
    else:
        allowed = {"MIT", "MIT OR Apache-2.0", "Apache-2.0 OR MIT", "MIT/Apache-2.0",
                   "Apache-2.0/MIT", "Unlicense OR MIT", "MIT OR Zlib OR Apache-2.0",
                   "Zlib OR Apache-2.0 OR MIT", "0BSD OR MIT OR Apache-2.0",
                   "(MIT OR Apache-2.0) AND Unicode-3.0"}
        if p["license"] not in allowed:
            raise ValueError(f"Review {name}: {p['license']}")
        files = {f.name.upper(): f for f in crate.iterdir()}
        paths = [next(files[key] for key in ("LICENSE-MIT", "LICENSE-MIT.MD", "LICENSE")
                      if key in files)]
        if "Unicode-3.0" in p["license"]:
            paths.append(crate / "LICENSE-UNICODE")
    paths.extend(f for f in crate.iterdir() if f.name.upper().startswith("NOTICE"))
    for path in paths:
        text = "\n".join(line.rstrip() for line in path.read_text("utf-8-sig").splitlines()).strip()
        notices.setdefault(text, []).append(f"{name} {version}")

lock = tomllib.loads((root / "rust/Cargo.lock").read_text("utf-8"))
if len(metadata["packages"]) != len(lock["package"]):
    raise ValueError("Check the package list against Cargo.lock")
header = "Rust dependency notices (including build and platform-specific dependencies)"
blocks = ["\n".join(names) + "\n\n" + text for text, names in notices.items()]
(assets / "rust.txt").write_text(header + "\n\n" + "\n\n-----\n\n".join(blocks) + "\n",
                                 encoding="utf-8", newline="\n")
print(f"{len(metadata['packages']) - len(metadata['workspace_members'])} dependencies, "
      f"{len(blocks)} notice groups")
