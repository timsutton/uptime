"""Package the Linux-built simulator executable and the app's Info.plist."""

import plistlib
import sys
import zipfile
from pathlib import Path


def main():
    executable, plist, bundle_id, minimum_os, output = sys.argv[1:]
    info = plistlib.loads(Path(plist).read_bytes())
    info.update(
        CFBundleExecutable="Uptime",
        CFBundleIdentifier=bundle_id,
        CFBundleName="Uptime",
        CFBundlePackageType="APPL",
        CFBundleSupportedPlatforms=["iPhoneSimulator"],
        MinimumOSVersion=minimum_os,
        UIDeviceFamily=[1],
    )
    with zipfile.ZipFile(output, "w") as archive:
        for name, content, mode in [
            ("Uptime", Path(executable).read_bytes(), 0o100755),
            ("Info.plist", plistlib.dumps(info, fmt=plistlib.FMT_BINARY), 0o100644),
        ]:
            entry = zipfile.ZipInfo(f"Uptime.app/{name}")
            entry.external_attr = mode << 16
            archive.writestr(entry, content)


if __name__ == "__main__":
    main()
