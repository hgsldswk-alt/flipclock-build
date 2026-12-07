"""Select an installed iPhone or 13-inch iPad simulator, preferring the latest iOS."""
import argparse
import json
import re
import sys


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--promax", action="store_true")
    mode.add_argument("--ipad", action="store_true")
    mode.add_argument("--duo", action="store_true", help="iPhone Duo (foldable); exits 2 when none is installed")
    args = parser.parse_args()
    candidates = []
    for runtime, devices in json.load(sys.stdin)["devices"].items():
        if "iOS-" not in runtime:
            continue
        version = tuple(int(x) for x in runtime.rsplit("iOS-", 1)[-1].split("-") if x.isdigit())
        for device in devices:
            name = device["name"]
            if not device.get("isAvailable"):
                continue
            if args.ipad:
                if not (name.startswith("iPad") and re.search(r"\b13[ -]inch\b", name, re.IGNORECASE)):
                    continue
                chip = re.search(r"\bM(\d+)\b", name)
                preference = ("Pro" in name, int(chip[1]) if chip else 0)
            elif args.duo:
                if not (name.startswith("iPhone") and "Duo" in name):
                    continue
                preference = (True,)
            else:
                # Store screenshots stay on regular iPhones; the foldable is tested separately.
                if not name.startswith("iPhone") or "Duo" in name:
                    continue
                preference = (args.promax and "Pro Max" in name,)
            candidates.append(((version, preference), device))
    if not candidates and args.duo:
        print("没有 iPhone Duo 模拟器", file=sys.stderr)
        sys.exit(2)
    if not candidates:
        sys.exit("没有可用的 13 英寸 iPad 模拟器" if args.ipad else "没有可用的 iPhone 模拟器")
    _, selected = max(candidates, key=lambda candidate: candidate[0])
    print(selected["udid"])
    print("选用：", selected["name"], file=sys.stderr)


if __name__ == "__main__":
    main()
