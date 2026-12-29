#!/usr/bin/env python3
"""Install the local demo build. The optional key is passed only at install time."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time

BUNDLE = "online.nandt.konspekt.demo"
ROOT = Path(__file__).resolve().parents[1] / ".build/demo"


def run(*args):
    return subprocess.check_output(["xcrun", *args], text=True).strip()


def install_simulator(device, app, key):
    run("simctl", "bootstatus", device, "-b")
    run("simctl", "install", device, app)
    container = Path(run("simctl", "get_app_container", device, BUNDLE, "data"))
    setup = container / "tmp/konspekt-setup"
    if key:
        setup.parent.mkdir(exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=setup.parent, delete=False) as f:
            f.write(key.encode())
        os.replace(f.name, setup)
    try:
        run("simctl", "launch", "--terminate-running-process", device, BUNDLE)
        if key:
            for _ in range(40):
                if not setup.exists():
                    break
                time.sleep(0.5)
            else:
                raise SystemExit("Key import timed out")
    finally:
        if key:
            setup.unlink(missing_ok=True)
    udid = container.parents[4].name
    hub = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip()).parent
    if (hub / "Applications/DeviceHub.app").exists():
        subprocess.run(["open", f"devices://device/open?id={udid}"], check=True)
    else:
        subprocess.run(["open", "-a", "Simulator"], check=True)


def install_phone(device, app, key):
    run("devicectl", "device", "install", "app", "--device", device, app)
    if key:
        with tempfile.NamedTemporaryFile() as f:
            f.write(key.encode())
            f.flush()
            run("devicectl", "device", "copy", "to", "--device", device,
                "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE,
                "--source", f.name, "--destination", "tmp/konspekt-setup")
    run("devicectl", "device", "process", "launch", "--device", device,
        "--terminate-existing", BUNDLE)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=["sim", "phone"])
    parser.add_argument("device", nargs="?", help="Device UDID or booted simulator")
    args = parser.parse_args()
    phone = args.target == "phone"
    if phone and not args.device:
        parser.error("Provide the iPhone UDID")
    key = os.environ.pop("OPENROUTER_API_KEY", "").strip()
    if key and (not key.startswith("sk-or-") or len(key) <= 20 or len(key.split()) != 1):
        parser.error("Invalid OPENROUTER_API_KEY")
    archive = ROOT / args.target / ("Konspekt-Demo.ipa" if phone else "Konspekt-Simulator.zip")
    with tempfile.TemporaryDirectory() as work:
        subprocess.run(["ditto", "-x", "-k", archive, work], check=True)
        app = Path(work) / ("Payload/Konspekt.app" if phone else "Konspekt.app")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        install = install_phone if phone else install_simulator
        install(args.device or "booted", app, key)


if __name__ == "__main__":
    main()
