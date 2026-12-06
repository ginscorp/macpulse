import argparse
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VERSION = "0.1.10"
BUILD = "52"
parser = argparse.ArgumentParser(description="Build MacPulse locally for Apple silicon")
parser.add_argument("output", type=Path, help="a new folder for the build")
ARTIFACTS = parser.parse_args().output.expanduser().resolve()
ARTIFACTS.mkdir(parents=True, exist_ok=False)
CACHES = ARTIFACTS / "cache"
CACHES.mkdir()
APP = ARTIFACTS / "MacPulse.app"
binary = APP / "Contents" / "MacOS" / "MacPulse"
binary.parent.mkdir(parents=True)

obj=ARTIFACTS/f'HID-{BUILD}.o'
subprocess.run(['clang','-target','arm64-apple-macos14.0','-O2','-fobjc-arc','-c',str(ROOT/'Sources/HID.m'),'-o',str(obj)],check=True)
freq=ARTIFACTS/f'Frequency-{BUILD}.o'
subprocess.run(['clang','-target','arm64-apple-macos14.0','-O2','-c',str(ROOT/'Sources/Frequency.c'),'-o',str(freq)],check=True)
subprocess.run(['swiftc','-j2','-target','arm64-apple-macos14.0','-swift-version','5','-O','-module-cache-path',str(CACHES / 'swift-modules'),'-import-objc-header',str(ROOT/'Sources/Native.h'),'-parse-as-library',*map(str,sorted((ROOT/'Sources').glob('*.swift'))),str(obj),str(freq),'-o',str(binary),'-framework','AppKit','-framework','SwiftUI','-framework','IOKit','-framework','SystemConfiguration','-framework','ServiceManagement','-framework','CoreWLAN','-framework','CoreLocation'],check=True)
info={'CFBundleIdentifier':'org.macpulse.public','CFBundleName':'MacPulse','CFBundleDisplayName':'MacPulse','CFBundleExecutable':'MacPulse','CFBundlePackageType':'APPL','CFBundleShortVersionString':VERSION,'CFBundleVersion':BUILD,'LSUIElement':True,'LSMinimumSystemVersion':'14.0','NSLocationUsageDescription':'MacPulse использует разрешение только для отображения имени сети Wi-Fi и BSSID. Приложение не запрашивает и не сохраняет координаты.','NSLocationWhenInUseUsageDescription':'MacPulse использует разрешение только для отображения имени сети Wi-Fi и BSSID. Приложение не запрашивает и не сохраняет координаты.','NSHighResolutionCapable':True,'CFBundleDevelopmentRegion':'ru','CFBundleLocalizations':['ru','en']}
(APP/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
notice=(ROOT/'References/Stats-MIT.txt').read_bytes();dest=APP/'Contents/Resources/Stats-MIT.txt';dest.parent.mkdir();dest.write_bytes(notice);assert dest.read_bytes()==notice
subprocess.run(['codesign','--force','--sign','-',str(APP)],check=True)
subprocess.run(['codesign','--verify','--strict',str(APP)],check=True)
print(APP)
