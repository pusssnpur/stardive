#!/usr/bin/env python3
"""Assemble the combined LiveContainer + SideStore + Stardive bundle.

This does not merge any source code. It packages four already-built IPAs into one
SideStore/AltStore source (a folder with `apps.json`) arranged around the free
developer account's limit of 3 installed apps:

  slot 1  LiveContainer+SideStore   standalone app (signs/refreshes, hosts guests)
  slot 2  iCTRL runner              standalone app (second process Stardive needs)
  slot 3  music app                 standalone app (needs real iOS processes/extensions),
                                    only when --music-ipa is given
  guest   Stardive                  imported into LiveContainer (uses no app slot)

LiveContainer discovers guest apps in its Documents/Applications folder after an
import, not inside its own bundle, so Stardive is delivered through the source for
LiveContainer to import as a guest; the runner and music app are installed by the
SideStore half of the combined build as ordinary standalone apps, which is what
registers their processes and extensions with iOS.

Examples (run on a Mac):
  # Download the official LiveContainer+SideStore build, reuse built IPAs:
  python3 tools/make_combined_bundle.py \
      --download-lc \
      --stardive-ipa dist/Stardive.ipa \
      --runner-ipa vendor/iCTRL/iCTRLUITests-Runner.ipa \
      --music-ipa /path/to/Music.ipa \
      --base-url https://github.com/pusssnpur/stardive/releases/download/combined-1

  # Validate a set of IPAs and print the slot plan without writing anything:
  python3 tools/make_combined_bundle.py --check \
      --lc-ipa LiveContainer+SideStore.ipa --stardive-ipa Stardive.ipa \
      --runner-ipa iCTRLUITests-Runner.ipa --music-ipa Music.ipa
"""

import argparse
import hashlib
import json
import plistlib
import shutil
import sys
import urllib.parse
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path

LC_DOWNLOAD_URL = "https://github.com/LiveContainer/LiveContainer/releases/latest/download/LiveContainer+SideStore.ipa"
MAX_STANDALONE_APPS = 3  # free developer account installed-app limit


def ipa_info(path):
    """Bundle id, display name, version and extension count from an IPA's Info.plist."""
    try:
        with zipfile.ZipFile(path) as ipa:
            candidates = sorted(
                name for name in ipa.namelist()
                if name.startswith("Payload/")
                and name.endswith(".app/Info.plist")
                and name.count("/") == 2
            )
            if not candidates:
                raise ValueError("no Payload/*.app/Info.plist found")
            plist = plistlib.loads(ipa.read(candidates[0]))
            app_prefix = candidates[0].removesuffix("Info.plist")
            extensions = sum(
                1 for name in ipa.namelist()
                if name.startswith(app_prefix + "PlugIns/")
                and name.endswith(".appex/Info.plist")
            )
    except (zipfile.BadZipFile, KeyError, ValueError) as error:
        raise SystemExit(f"error: {path}: not a readable IPA ({error})") from error
    bundle_id = plist.get("CFBundleIdentifier", "")
    if not bundle_id:
        raise SystemExit(f"error: {path}: Info.plist has no CFBundleIdentifier")
    return {
        "name": plist.get("CFBundleDisplayName") or plist.get("CFBundleName") or path.stem,
        "bundleIdentifier": bundle_id,
        "version": plist.get("CFBundleShortVersionString") or plist.get("CFBundleVersion") or "1.0",
        "extensions": extensions,
    }


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url, dest):
    print(f"downloading {url}\n          -> {dest}")
    with urllib.request.urlopen(url) as response, open(dest, "wb") as out:
        shutil.copyfileobj(response, out)


def source_entry(item, base_url):
    info = item["info"]
    return {
        "beta": False,
        "name": info["name"],
        "bundleIdentifier": info["bundleIdentifier"],
        "developerName": item["developer"],
        "subtitle": item["subtitle"],
        "version": info["version"],
        "versionDate": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "versionDescription": item["description"],
        "downloadURL": base_url + "/" + urllib.parse.quote(item["dest_name"]),
        "localizedDescription": item["description"],
        "size": item["path"].stat().st_size,
    }


def slot_plan(items):
    standalone = [item for item in items if item["standalone"]]
    app_ids = sum(1 + item["info"]["extensions"] for item in standalone)
    lines = [
        "Combined bundle slot plan (free account: 3 installed apps):",
        "",
    ]
    for index, item in enumerate(standalone, 1):
        lines.append(f"  slot {index}: {item['info']['name']} ({item['info']['bundleIdentifier']})"
                     f" -- standalone install via SideStore")
    for item in items:
        if not item["standalone"]:
            lines.append(f"  guest : {item['info']['name']} ({item['info']['bundleIdentifier']})"
                         f" -- imported into LiveContainer, no app slot used")
    lines += [
        "",
        f"Standalone apps: {len(standalone)} of {MAX_STANDALONE_APPS} slots.",
        f"Estimated provisioning App IDs (app + each extension): {app_ids} "
        f"(free accounts register up to 10 per 7 days).",
    ]
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--lc-ipa", type=Path, help="LiveContainer+SideStore.ipa (official combined build)")
    parser.add_argument("--download-lc", action="store_true", help="download the official LiveContainer+SideStore.ipa")
    parser.add_argument("--stardive-ipa", type=Path, required=True, help="Stardive.ipa (becomes the LiveContainer guest)")
    parser.add_argument("--runner-ipa", type=Path, required=True, help="iCTRLUITests-Runner.ipa (standalone app)")
    parser.add_argument("--music-ipa", type=Path, help="optional music app IPA (standalone app, slot 3)")
    parser.add_argument("--out", type=Path, default=Path("dist/combined"), help="output directory (default: dist/combined)")
    parser.add_argument("--base-url", default="http://127.0.0.1:8000",
                        help="URL serving the output folder, e.g. a GitHub release URL (default: local http.server)")
    parser.add_argument("--check", action="store_true", help="validate the IPAs and print the slot plan, writing nothing")
    args = parser.parse_args()

    if args.lc_ipa and args.download_lc:
        parser.error("--lc-ipa and --download-lc are mutually exclusive")

    specs = []
    if args.download_lc:
        specs.append(("lc", None, True, "LiveContainer Team",
                      "LiveContainer with built-in SideStore",
                      "Runs guest apps in LiveContainer and signs/refreshes installs with the built-in SideStore."))
    elif args.lc_ipa:
        specs.append(("lc", args.lc_ipa, True, "LiveContainer Team",
                      "LiveContainer with built-in SideStore",
                      "Runs guest apps in LiveContainer and signs/refreshes installs with the built-in SideStore."))
    else:
        parser.error("give --lc-ipa or --download-lc")
    specs.append(("stardive", args.stardive_ipa, False, "Stardive",
                  "Guest app for LiveContainer",
                  "Stardive voice agent. Import into LiveContainer (no app slot); "
                  "the runner below is installed standalone."))
    specs.append(("runner", args.runner_ipa, True, "iCTRL",
                  "Stardive automation runner",
                  "Performs taps, typing and swipes for Stardive. Install standalone via SideStore "
                  "and open it once after each reboot."))
    if args.music_ipa:
        specs.append(("music", args.music_ipa, True, "Music app",
                      "Music app (standalone)",
                      "Installed standalone via SideStore so its processes and extensions register with iOS."))

    standalone_count = sum(1 for _, _, standalone, *_ in specs if standalone)
    if standalone_count > MAX_STANDALONE_APPS:
        parser.error(f"{standalone_count} standalone apps exceed the free account limit of {MAX_STANDALONE_APPS}")

    base_url = args.base_url.rstrip("/")
    items = []
    out = args.out
    for key, path, standalone, developer, subtitle, description in specs:
        if key == "lc" and path is None:  # --download-lc
            path = out / "LiveContainer+SideStore.ipa"
            if not args.check:
                out.mkdir(parents=True, exist_ok=True)
                download(LC_DOWNLOAD_URL, path)
        if not path.is_file():
            parser.error(f"{key} IPA not found: {path}")
        dest_name = "Stardive.ipa" if key == "stardive" else path.name
        items.append({
            "key": key, "path": path, "standalone": standalone, "developer": developer,
            "subtitle": subtitle, "description": description, "dest_name": dest_name,
            "info": ipa_info(path),
        })

    print("\n".join(slot_plan(items)))
    if args.check:
        print("\ncheck only: nothing written")
        return

    out.mkdir(parents=True, exist_ok=True)
    for item in items:
        dest = out / item["dest_name"]
        if item["path"].resolve() != dest.resolve():
            shutil.copyfile(item["path"], dest)
        item["path"] = dest

    source = {
        "name": "Stardive combined bundle",
        "identifier": "com.github.pusssnpur.stardive.combined",
        "website": "https://github.com/pusssnpur/stardive",
        "subtitle": "LiveContainer+SideStore, Stardive guest, runner and music app in the free-account 3-app layout.",
        "description": ("One SideStore source for the combined setup: install LiveContainer+SideStore, "
                        "the runner and the music app as standalone apps; import Stardive into "
                        "LiveContainer as a guest (uses no app slot)."),
        "tintColor": "#0784FC",
        "apps": [source_entry(item, base_url) for item in items],
    }
    (out / "apps.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")

    checksums = "".join(f"{sha256(item['path'])}  {item['dest_name']}\n" for item in items)
    (out / "SHA256SUMS").write_text(checksums, encoding="utf-8")

    (out / "SLOT-PLAN.txt").write_text(
        "\n".join(slot_plan(items)) + "\n\n"
        "Install order:\n"
        "  1. Install LiveContainer+SideStore.ipa (slot 1) and open it once.\n"
        "  2. From its built-in SideStore, install the runner IPA and the music IPA\n"
        "     as standalone apps (slots 2 and 3), keeping their extensions.\n"
        "  3. In LiveContainer, import Stardive.ipa as a guest app (no app slot).\n"
        "  4. Enable JIT for LiveContainer if your iOS version needs it. After every\n"
        "     reboot, remount the Developer Disk Image first (Xcode, StikDebug or the\n"
        "     iCTRL app; see vendor/iCTRL/README.md Step 2), then open the runner app\n"
        "     once and start Stardive. The runner has no interface of its own: approve\n"
        "     pairing and stop it from its long-press notifications.\n\n"
        "Note: as a LiveContainer guest, Stardive loses its Live Activity extension\n"
        "and locked-phone background reliability; the standalone apps are unaffected.\n",
        encoding="utf-8")

    print(f"\nwrote {out}/apps.json, SHA256SUMS and SLOT-PLAN.txt")
    print("serve the folder so the phone can reach it, e.g.:")
    print(f"  python3 -m http.server 8000 --directory {out}")
    print(f"then add {base_url}/apps.json as a source in SideStore,\nor upload the folder to a release and re-run with that URL as --base-url.")


if __name__ == "__main__":
    main()
