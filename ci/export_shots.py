"""xcresult attachments are authoritative; simulator test runner cannot always write host SHOTS_DIR."""
import argparse
import json
import pathlib
import re
import shutil
import subprocess
import sys


LANGUAGES = ("zh-Hans", "en", "zh-Hant", "ja")
STORE_SHOTS = {
    "iphone": ("01-ink-landscape", "02-paper-menu", "03-oat-portrait", "04-focus", "05-picker",
               "06-share", "07-settings", "08-milestone", "09-nixie-portrait"),
    "ipad": ("01-ink-landscape", "03-ink-portrait", "07-settings", "09-nixie-portrait", "10-nixie-landscape", "11-paywall"),
}


def expected_store_names(device):
    suffix = "-ipad" if device == "ipad" else ""
    return {f"store-{language}{suffix}-{shot}.png" for language in LANGUAGES for shot in STORE_SHOTS[device]}


def copy_store_screenshots(folder, *, require=None):
    manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
    languages = "|".join(LANGUAGES)
    store_name = re.compile(rf"(store-(?:{languages})(?:-ipad)?-\d{{2}}-[a-z0-9-]+)(?:_\d+_[\da-fA-F-]+)?(?:\.png)?")
    names = set()
    for test in manifest:
        for attachment in test["attachments"]:
            match = store_name.fullmatch(attachment["suggestedHumanReadableName"])
            source = folder / attachment["exportedFileName"]
            if not match or source.suffix.lower() != ".png":
                continue
            target = folder / (match[1] + ".png")
            if source != target:
                shutil.copy2(source, target)
            names.add(target.name)
    if require:
        missing = expected_store_names(require) - names
        if missing:
            raise SystemExit("缺少本次测试商店截图：" + ", ".join(sorted(missing)))
    return len(names)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("result")
    parser.add_argument("output", type=pathlib.Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--require", choices=STORE_SHOTS)
    mode.add_argument("--require-store", action="store_const", const="iphone", dest="require",
                      help="require the iPhone set when invoked by the shared release workflow")
    args = parser.parse_args()
    folder = args.output
    folder.mkdir(parents=True, exist_ok=True)
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", args.result,
                    "--output-path", str(folder)], check=True)
    pngs = sorted(folder.glob("**/*.png"))
    if not pngs:
        sys.exit("界面测试没有导出 PNG 截图")
    for index, path in enumerate(pngs, 1):
        if path.parent != folder:
            shutil.copy2(path, folder / f"{index:03d}-{path.name}")
    store_count = copy_store_screenshots(folder, require=args.require)
    print(f"已导出 {len(pngs)} 张界面测试截图到 {folder}，其中商店截图按语言命名 {store_count} 张")


if __name__ == "__main__":
    main()
