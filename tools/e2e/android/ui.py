#!/usr/bin/env python3
"""Minimal UI driver for tests/android-headless.sh (runs in the e2e-android container).

    ui.py find  [--id RES_ID] [--text REGEX] [--timeout S]   print "x y text" of the first match
    ui.py tap   [--id RES_ID] [--text REGEX] [--timeout S]   tap the centre of the first match
    ui.py texts                                              print every non-empty text (debugging)

Matches come from `uiautomator dump` (polled until --timeout, default 20 s). RES_ID may omit the
package ("manuallyAddPc" matches "com.limelight.debug:id/manuallyAddPc"). Exit 1 if nothing matched.
"""
import argparse
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ADB = "/sdk/platform-tools/adb"


def dump():
    try:
        out = subprocess.run([ADB, "exec-out", "uiautomator", "dump", "/dev/tty"],
                             capture_output=True, timeout=20).stdout.decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        return []
    start, end = out.find("<?xml"), out.rfind("</hierarchy>")
    if start < 0 or end < 0:
        return []
    try:
        root = ET.fromstring(out[start:end + len("</hierarchy>")])
    except ET.ParseError:
        return []
    return list(root.iter("node"))


def matches(node, rid, text):
    if rid:
        r = node.get("resource-id", "")
        if r != rid and not r.endswith(":id/" + rid):
            return False
    if text and not re.search(text, node.get("text", "") or node.get("content-desc", ""), re.S):
        return False
    return True


def centre(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "[0,0][0,0]")))
    return (x1 + x2) // 2, (y1 + y2) // 2


def close_bluetooth_error(nodes):
    # API 35 sometimes leaves this system dialog above Moonlight after boot.
    # Never dismiss a crash in the app under test.
    if not any(n.get("resource-id") == "android:id/alertTitle" and
               n.get("text") in ("Bluetooth keeps stopping", "Bluetooth has stopped")
               for n in nodes):
        return False
    for n in nodes:
        if n.get("resource-id") == "android:id/aerr_close":
            print("Closing emulator Bluetooth error dialog", file=sys.stderr)
            x, y = centre(n)
            subprocess.run([ADB, "shell", "input", "tap", str(x), str(y)], check=True)
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["find", "tap", "texts"])
    ap.add_argument("--id")
    ap.add_argument("--text")
    ap.add_argument("--timeout", type=float, default=20)
    a = ap.parse_args()
    if a.cmd == "texts":
        for n in dump():
            t = n.get("text") or n.get("content-desc")
            if t:
                print(f"{n.get('resource-id', '')}: {t}")
        return 0
    deadline = time.time() + a.timeout
    while True:
        nodes = dump()
        if a.cmd == "tap" and a.id == "manuallyAddPc" and close_bluetooth_error(nodes):
            nodes = []
        for n in nodes:
            if matches(n, a.id, a.text):
                x, y = centre(n)
                if a.cmd == "tap":
                    subprocess.run([ADB, "shell", "input", "tap", str(x), str(y)], check=True)
                print(x, y, (n.get("text") or "").replace("\n", " "))
                return 0
        if time.time() >= deadline:
            return 1
        time.sleep(0.5)


if __name__ == "__main__":
    sys.exit(main())
