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
    args = parser.parse_args()
    candidates = []
    for runtime, devices in json.load(sys.stdin)["devices"].items():
        if "iOS-" not in runtime:
            continue
        version = tuple(int(part) for part in runtime.rsplit("iOS-", 1)[-1].split("-"))
        for device in devices:
            name = device["name"]
            if not device.get("isAvailable"):
                continue
            if args.ipad:
                if not (name.startswith("iPad") and re.search(r"\b13[ -]inch\b", name, re.IGNORECASE)):
                    continue
                chip = re.search(r"\bM(\d+)\b", name)
                preference = ("Pro" in name, int(chip[1]) if chip else 0)
            else:
                if not name.startswith("iPhone"):
                    continue
                preference = (args.promax and "Pro Max" in name,)
            candidates.append(((version, preference), device))
    if not candidates:
        sys.exit("没有可用的 13 英寸 iPad 模拟器" if args.ipad else "没有可用的 iPhone 模拟器")
    _, selected = max(candidates, key=lambda candidate: candidate[0])
    print(selected["udid"])
    print("选用：", selected["name"], file=sys.stderr)


if __name__ == "__main__":
    main()
