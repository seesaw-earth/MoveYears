#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks Scripts/appstore-preflight.py, and through it the iPhone project's own settings.

    python3 Checks/appstore-preflight-check.py

It builds a stand-in for the iPhone app — NOT a built app — from what this tree says the app is: the Info.plist
keys the project sets (INFOPLIST_KEY_… and MoveWell/Info.plist), the privacy manifest as it is, and an "executable"
that holds the names the app's Swift sources use (AVCaptureDevice, UserDefaults as NSUserDefaults, …). The preflight
must find nothing in it: so each protected kind of data the sources use has its purpose text, and each kind of
"required reason" API has its reason. Then it damages a copy, one way at a time, and the preflight must refuse each
for that reason. The same for a stand-in Mac app, and for the `source` step in a copy of the tree's few files it reads.

Extended attributes are real ones: com.apple.quarantine on a Mac (set with xattr), user.com.apple.quarantine elsewhere.
"""
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'Scripts/appstore-preflight.py'
MAC = sys.platform == 'darwin'
ATTR = 'com.apple.quarantine' if MAC else 'user.com.apple.quarantine'
passed = 0


def check(condition, what):
    global passed
    if not condition:
        print(f'FAILED: {what}', file=sys.stderr)
        sys.exit(1)
    passed += 1


def mark(path: Path):
    if MAC: subprocess.run(['/usr/bin/xattr', '-w', ATTR, '0083;68507bc1;Safari;', str(path)], check=True)
    else: os.setxattr(path, ATTR, b'0083;68507bc1;Safari;')


def marked(path: Path) -> bool:
    if MAC: return subprocess.run(['/usr/bin/xattr', '-p', ATTR, str(path)], capture_output=True).returncode == 0
    return ATTR in os.listxattr(path)


def run(script: Path, *arguments, env=None):
    done = subprocess.run([sys.executable, str(script), *arguments], capture_output=True, text=True,
                          env={**os.environ, **(env or {})})
    return judged(done.returncode, done.stdout + done.stderr), done.stdout + done.stderr


def judged(status: int, said: str) -> int:
    """The stand-in apps are not signed, and on a Mac the script says so (codesign is there to ask). That one finding
    is theirs, not the script's: it is set aside, and the status is what the other lines make it."""
    if status != 1: return status
    others = [l for l in said.splitlines() if l.startswith('  FAIL') and 'the signature does not verify' not in l]
    return 1 if others else 0


def png(path: Path, size: int, alpha: bool):
    def chunk(kind, data): return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    row = b'\0' + (b'\x20\x40\x60\xff' if alpha else b'\x20\x40\x60') * size
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6 if alpha else 2, 0, 0, 0))
                     + chunk(b'IDAT', zlib.compress(row * size, 1)) + chunk(b'IEND', b''))


# --- the iPhone app, as this tree describes it -----------------------------------------------------------------------

project = (ROOT / 'MoveWell.xcodeproj/project.pbxproj').read_text()
setting = lambda key: re.search(rf'\b{key} = ("(?:[^"\\]|\\.)*"|[^;]+);', project).group(1).strip('"')
sources = '\n'.join(p.read_text(errors='replace') for p in sorted((ROOT / 'MoveWell').rglob('*.swift')))

#: How a name in Swift source appears in a built app's code.
IN_CODE = {'UserDefaults': 'NSUserDefaults', '@AppStorage': 'NSUserDefaults', 'creationDateKey': 'NSURLCreationDateKey',
           'contentModificationDateKey': 'NSURLContentModificationDateKey',
           'volumeAvailableCapacityForImportantUsageKey': 'NSURLVolumeAvailableCapacityForImportantUsageKey',
           'volumeAvailableCapacityKey': 'NSURLVolumeAvailableCapacityKey', 'systemFreeSize': 'NSFileSystemFreeSize'}
AS_WRITTEN = ['AVCaptureDevice', 'AVAudioRecorder', 'AVAudioEngine', 'SNAudioStreamAnalyzer', 'PHPhotoLibrary',
              'CMMotionManager', 'CMMotionActivityManager', 'CMPedometer', 'CMAltimeter', 'CMHeadphoneMotionManager',
              'CMSensorRecorder', 'CLLocationManager', 'SFSpeechRecognizer', 'HKHealthStore', 'CBCentralManager',
              'CBPeripheralManager', 'NWBrowser', 'NWListener', 'MCSession', 'CNContactStore', 'EKEventStore',
              'LAContext', 'ATTrackingManager', 'systemUptime', 'mach_absolute_time', 'activeInputModes']
names = sorted({code for swift, code in IN_CODE.items() if swift in sources} | {n for n in AS_WRITTEN if re.search(rf'\b{n}\b', sources)})
check({'AVCaptureDevice', 'PHPhotoLibrary', 'NSUserDefaults', 'systemUptime'} <= set(names),
      f'the sources were read: they use the camera, the photo library, UserDefaults and the uptime clock ({names})')


PLIST_KEYS = re.findall(r'INFOPLIST_KEY_(\w+) = ("(?:[^"\\]|\\.)*"|[^;]+);', project)
check(PLIST_KEYS and all(PLIST_KEYS.count(k) == 2 for k in PLIST_KEYS), 'Debug and Release set the same Info.plist keys to the same values')


def info_plist() -> dict:
    info = plistlib.loads((ROOT / 'MoveWell/Info.plist').read_bytes())
    for key, raw in dict(PLIST_KEYS).items():
        value = raw.strip('"').replace('\\"', '"')
        if key == 'UILaunchScreen_Generation': info['UILaunchScreen'] = {}
        elif key.endswith('_Generation'): continue
        elif key.startswith('UISupportedInterfaceOrientations'):
            info[key.replace('_iPad', '~ipad')] = value.split()
        else: info[key] = {'YES': True, 'NO': False}.get(value, value)
    info.update(CFBundleIdentifier=setting('PRODUCT_BUNDLE_IDENTIFIER'), CFBundleExecutable=setting('PRODUCT_NAME'),
                CFBundleShortVersionString=setting('MARKETING_VERSION'), CFBundleVersion=setting('CURRENT_PROJECT_VERSION'),
                CFBundleIcons={'CFBundlePrimaryIcon': {'CFBundleIconName': setting('ASSETCATALOG_COMPILER_APPICON_NAME')}},
                UIDeviceFamily=[int(n) for n in setting('TARGETED_DEVICE_FAMILY').split(',')],
                DTPlatformName='iphoneos', DTPlatformVersion='27.2', DTXcodeBuild='27B52')
    return info


def iphone_app(base: Path) -> Path:
    app = base / 'Sample.xcarchive/Products/Applications/MoveWell.app'
    app.mkdir(parents=True)
    (app / 'Info.plist').write_bytes(plistlib.dumps(info_plist(), fmt=plistlib.FMT_BINARY))
    (app / 'MoveWell').write_bytes(b'\xcf\xfa\xed\xfe' + b'\0'.join(b'_OBJC_CLASS_$_' + n.encode() for n in names) + b'\0')
    shutil.copy(ROOT / 'MoveWell/PrivacyInfo.xcprivacy', app / 'PrivacyInfo.xcprivacy')
    (app / 'Assets.car').write_bytes(b'car')
    (app / 'standards.json').write_text('{}')
    for model in ['InstantHMRMediumNet', 'InstantHMRFit2', 'InstantHMRFit1', 'MHRBodyKeypoints', 'yolo26l-pose', 'yolo26n-pose']:
        (app / f'{model}.mlmodelc/weights').mkdir(parents=True)
        (app / f'{model}.mlmodelc/weights/weight.bin').write_bytes(b'w')
    return app


def edit_info(app: Path, change, path='Info.plist'):
    info = plistlib.loads((app / path).read_bytes())
    change(info)
    (app / path).write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))


def without_reason(app: Path, kind: str, path='PrivacyInfo.xcprivacy', keep_entry=False):
    privacy = plistlib.loads((app / path).read_bytes())
    if keep_entry:                                             # the kind is named, with no reason given
        for d in privacy['NSPrivacyAccessedAPITypes']:
            if d['NSPrivacyAccessedAPIType'] == kind: d['NSPrivacyAccessedAPITypeReasons'] = []
    else:
        privacy['NSPrivacyAccessedAPITypes'] = [d for d in privacy['NSPrivacyAccessedAPITypes'] if d['NSPrivacyAccessedAPIType'] != kind]
    (app / path).write_bytes(plistlib.dumps(privacy))


def refers_to(app: Path, name: bytes, executable='MoveWell'):
    with open(app / executable, 'ab') as f: f.write(b'_OBJC_CLASS_$_' + name + b'\0')


IPHONE_DAMAGE = [
    ('the quarantine on a model\'s weights', lambda a: mark(a / 'InstantHMRMediumNet.mlmodelc/weights/weight.bin'), 'weight.bin'),
    ('the quarantine on a resource', lambda a: mark(a / 'standards.json'), '(ITMS-91109): standards.json'),
    ('the quarantine on the app folder itself', lambda a: mark(a), 'ITMS-91109'),
    ('a .DS_Store', lambda a: (a / '.DS_Store').write_bytes(b'x'), 'not part of an app: .DS_Store'),
    ('an AppleDouble file from a zip', lambda a: (a / '._standards.json').write_bytes(b'x'), 'not part of an app: ._standards.json'),
    ('a model that was copied, not compiled', lambda a: (a / 'Extra.mlpackage').mkdir(), 'Extra.mlpackage'),
    ('a string catalog copied as it is', lambda a: (a / 'Localizable.xcstrings').write_text('{}'), 'Localizable.xcstrings'),
    ('no purpose text for the camera', lambda a: edit_info(a, lambda i: i.pop('NSCameraUsageDescription')), 'AVCaptureDevice; Info.plist has no NSCameraUsageDescription'),
    ('an empty purpose text for the microphone', lambda a: edit_info(a, lambda i: i.update(NSMicrophoneUsageDescription='  ')), 'NSMicrophoneUsageDescription is empty'),
    ('no purpose text for the photo library', lambda a: edit_info(a, lambda i: i.pop('NSPhotoLibraryAddUsageDescription')), 'PHPhotoLibrary; Info.plist has no NSPhotoLibraryAddUsageDescription'),
    ('code that counts steps, no purpose text', lambda a: refers_to(a, b'CMPedometer'), 'NSMotionUsageDescription'),
    ('code that listens on the local network, no purpose text', lambda a: refers_to(a, b'NWListener'), 'NSLocalNetworkUsageDescription'),
    ('code that asks where the phone is, no purpose text', lambda a: refers_to(a, b'CLLocationManager'), 'NSLocationWhenInUseUsageDescription'),
    ('no reason for reading file dates', lambda a: without_reason(a, 'NSPrivacyAccessedAPICategoryFileTimestamp'), 'FileTimestamp (ITMS-91053)'),
    ('no reason for UserDefaults', lambda a: without_reason(a, 'NSPrivacyAccessedAPICategoryUserDefaults'), 'NSUserDefaults; the privacy manifest gives no reason'),
    ('no reason for the uptime clock', lambda a: without_reason(a, 'NSPrivacyAccessedAPICategorySystemBootTime'), 'SystemBootTime (ITMS-91053)'),
    ('file dates named in the manifest, with no reason given', lambda a: without_reason(a, 'NSPrivacyAccessedAPICategoryFileTimestamp', keep_entry=True), 'FileTimestamp (ITMS-91053)'),
    ('no reason for free space', lambda a: without_reason(a, 'NSPrivacyAccessedAPICategoryDiskSpace'), 'DiskSpace (ITMS-91053)'),
    ('code that lists the keyboards, no reason', lambda a: refers_to(a, b'activeInputModes'), 'ActiveKeyboards'),
    ('no privacy manifest', lambda a: (a / 'PrivacyInfo.xcprivacy').unlink(), 'no PrivacyInfo.xcprivacy'),
    ('a privacy manifest that is not a property list', lambda a: (a / 'PrivacyInfo.xcprivacy').write_text('{'), 'PrivacyInfo.xcprivacy cannot be read'),
    ('built with last year\'s SDK', lambda a: edit_info(a, lambda i: i.update(DTPlatformVersion='18.5')), 'ITMS-90725'),
    ('built for the simulator', lambda a: edit_info(a, lambda i: i.update(DTPlatformName='iphonesimulator')), 'built for the simulator'),
    ('another bundle identifier', lambda a: edit_info(a, lambda i: i.update(CFBundleIdentifier='com.example.other')), 'the project in this tree names'),
    ('a build number that is not numbers', lambda a: edit_info(a, lambda i: i.update(CFBundleVersion='1.0b3')), "CFBundleVersion is '1.0b3'"),
    ('a version with four parts', lambda a: edit_info(a, lambda i: i.update(CFBundleShortVersionString='1.0.0.1')), 'CFBundleShortVersionString'),
    ('background processing without its task names', lambda a: edit_info(a, lambda i: i.pop('BGTaskSchedulerPermittedIdentifiers')), 'without BGTaskSchedulerPermittedIdentifiers'),
    ('no compiled asset catalog', lambda a: (a / 'Assets.car').unlink(), 'no app icon'),
    ('no icon named', lambda a: edit_info(a, lambda i: i.pop('CFBundleIcons')), 'no app icon'),
    ('no launch screen', lambda a: edit_info(a, lambda i: i.pop('UILaunchScreen')), 'no launch screen'),
    ('an iPad app in portrait only', lambda a: edit_info(a, lambda i: i.update(UIDeviceFamily=[1, 2], **{'UISupportedInterfaceOrientations~ipad': ['UIInterfaceOrientationPortrait']})), 'ITMS-90474'),
    ('InstantHMR left out', lambda a: shutil.rmtree(a / 'InstantHMRFit2.mlmodelc'), 'not in the app: InstantHMRFit2'),
    ('the large YOLO model left out', lambda a: shutil.rmtree(a / 'yolo26l-pose.mlmodelc'), 'not in the app: yolo26l-pose'),
    ('a model size that is not shipped', lambda a: (a / 'InstantHMRSmallNet.mlmodelc').mkdir(), 'not shipped: InstantHMRSmallNet'),
    ('no executable', lambda a: (a / 'MoveWell').unlink(), 'is not in the app'),
    ('an Info.plist that is not a property list', lambda a: (a / 'Info.plist').write_bytes(b'not a plist'), 'Info.plist cannot be read'),
    ('no bundle identifier', lambda a: edit_info(a, lambda i: i.pop('CFBundleIdentifier')), 'no CFBundleIdentifier'),
]


def mac_app(base: Path) -> Path:
    app = base / 'Sample.xcarchive/Products/Applications/MoveYears.app'
    (app / 'Contents/MacOS').mkdir(parents=True)
    (app / 'Contents/Resources').mkdir()
    info = dict(CFBundleIdentifier='com.ziqingshi.moveyears.mac', CFBundleExecutable='MoveYears', CFBundleShortVersionString='1.0.0',
                CFBundleVersion='1', CFBundleDisplayName='MoveYears', DTPlatformName='macosx', DTPlatformVersion='27.2',
                LSApplicationCategoryType='public.app-category.healthcare-fitness', LSMinimumSystemVersion='14.0',
                ITSAppUsesNonExemptEncryption=False)
    (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))
    (app / 'Contents/MacOS/MoveYears').write_bytes(b'\xcf\xfa\xed\xfe_OBJC_CLASS_$_NSUserDefaults\0_NSURLVolumeAvailableCapacityForImportantUsageKey\0systemUptime\0')
    privacy = dict(NSPrivacyTracking=False, NSPrivacyCollectedDataTypes=[], NSPrivacyAccessedAPITypes=[
        dict(NSPrivacyAccessedAPIType='NSPrivacyAccessedAPICategoryUserDefaults', NSPrivacyAccessedAPITypeReasons=['CA92.1']),
        dict(NSPrivacyAccessedAPIType='NSPrivacyAccessedAPICategoryDiskSpace', NSPrivacyAccessedAPITypeReasons=['E174.1'])])
    (app / 'Contents/Resources/PrivacyInfo.xcprivacy').write_bytes(plistlib.dumps(privacy))
    (app / 'Contents/Resources/standards.json').write_text('{}')
    return app


MAC_DAMAGE = [
    ('the quarantine on a resource (what App Store Connect wrote about)', lambda a: mark(a / 'Contents/Resources/standards.json'), '(ITMS-91109): Contents/Resources/standards.json'),
    ('no category', lambda a: edit_info(a, lambda i: i.pop('LSApplicationCategoryType'), 'Contents/Info.plist'), 'ITMS-90242'),
    ('no minimum system', lambda a: edit_info(a, lambda i: i.pop('LSMinimumSystemVersion'), 'Contents/Info.plist'), 'no LSMinimumSystemVersion'),
    ('a .DS_Store in the resources', lambda a: (a / 'Contents/Resources/.DS_Store').write_bytes(b'x'), 'not part of an app: Contents/Resources/.DS_Store'),
    ('code that opens the camera, no purpose text', lambda a: refers_to(a, b'AVCaptureDevice', 'Contents/MacOS/MoveYears'), 'NSCameraUsageDescription'),
    ('no privacy manifest', lambda a: (a / 'Contents/Resources/PrivacyInfo.xcprivacy').unlink(), 'no PrivacyInfo.xcprivacy'),
]


def damaged(build, damage, kind):
    for what, harm, expected in damage:
        with tempfile.TemporaryDirectory() as tmp:
            app = build(Path(tmp))
            harm(app)
            status, said = run(SCRIPT, 'archive', str(app.parents[2]))
            check(status == 1 and expected in said, f'{kind}, {what}: refused, saying "{expected}" (status {status}):\n{said}')


with tempfile.TemporaryDirectory() as tmp:
    app = iphone_app(Path(tmp))
    status, said = run(SCRIPT, 'archive', str(app.parents[2]))
    check(status == 0, f'the iPhone app as this tree describes it: nothing found\n{said}')
    for line in ['NSCameraUsageDescription, NSMicrophoneUsageDescription, NSPhotoLibraryAddUsageDescription',
                 'privacy manifest: DiskSpace, FileTimestamp, SystemBootTime, UserDefaults', 'iOS 27.2 SDK',
                 f'{setting("PRODUCT_BUNDLE_IDENTIFIER")}', "shown as 'MoveYears'"]:
        check(line in said, f'the iPhone app: the report says "{line}"\n{said}')
    status, said = run(SCRIPT, 'archive', str(app))
    check(status == 0, f'the .app itself can be given instead of the archive\n{said}')
damaged(iphone_app, IPHONE_DAMAGE, 'iPhone app')

with tempfile.TemporaryDirectory() as tmp:
    app = mac_app(Path(tmp))
    status, said = run(SCRIPT, 'archive', str(app.parents[2]))
    check(status == 0 and 'the Mac app' in said and 'not required of a Mac app' in said,
          f'a Mac app: nothing found, and a missing reason is a note there, not a refusal\n{said}')
damaged(mac_app, MAC_DAMAGE, 'Mac app')

with tempfile.TemporaryDirectory() as tmp:
    status, said = run(SCRIPT, 'archive', str(Path(tmp) / 'Nothing.xcarchive'))
    check(status == 2, f'no archive there: it says it could not look (status {status})')
status, said = run(SCRIPT)
check(status == 2 and 'appstore-preflight.py source' in said, 'without a word: how to use it')


# --- source: a copy of the few files it reads ------------------------------------------------------------------------

def tree(base: Path) -> Path:
    root = base / 'MoveWell'
    (root / 'Scripts').mkdir(parents=True)
    shutil.copy(SCRIPT, root / 'Scripts')
    shutil.copytree(ROOT / 'MoveWell.xcodeproj', root / 'MoveWell.xcodeproj')
    icons = root / 'MoveWell/Assets.xcassets/AppIcon.appiconset'
    icons.mkdir(parents=True)
    for icon in (ROOT / 'MoveWell').glob('**/AppIcon.appiconset/*.png'): shutil.copy(icon, icons)
    (root / 'MoveWell/Resources').mkdir()
    (root / 'MoveWell/Resources/standards.json').write_text('{}')
    (base / 'coreml/InstantHMRMediumNet.mlpackage/Data/weights').mkdir(parents=True)
    (base / 'coreml/InstantHMRMediumNet.mlpackage/Data/weights/weight.bin').write_bytes(b'w')
    return root


def source(root: Path):
    return run(root / 'Scripts/appstore-preflight.py', 'source', env={'INSTANTHMR_MODELS_DIR': str(root.parent / 'coreml')})


with tempfile.TemporaryDirectory() as tmp:
    root = tree(Path(tmp))
    weights = root.parent / 'coreml/InstantHMRMediumNet.mlpackage/Data/weights/weight.bin'
    carriers = [root / 'MoveWell/Resources/standards.json', root / 'MoveWell/Resources', root / 'Scripts/appstore-preflight.py', weights]
    for path in carriers: mark(path)
    check(all(marked(p) for p in carriers), 'the attribute can be set here')
    status, said = source(root)
    check(status == 0 and 'removed from 3 item(s)' in said and 'removed from 1 item(s)' in said,
          f'a tree and a model folder from a download: the quarantine is removed from both\n{said}')
    check(not any(marked(p) for p in carriers), 'and it is gone, looked at without the script')
    status, said = source(root)
    check(status == 0 and said.count('ok    no com.apple.quarantine') == 2, f'a second time: nothing to remove\n{said}')
    check('MoveWell-AppIcon-1024.png: 1024×1024, opaque' in said, f'the icon in this tree is opaque and 1024 across\n{said}')

# A locked file (the Finder's "Locked"; here chflags uchg, or chattr +i where there is no Finder) keeps its attribute:
# the script must say so, not report a removal it did not see.
def lock(path: Path, on: bool) -> bool:
    command = ['/usr/bin/chflags', 'uchg' if on else 'nouchg'] if MAC else ['chattr', '+i' if on else '-i']
    try: return subprocess.run(command + [str(path)], capture_output=True).returncode == 0
    except OSError: return False


with tempfile.TemporaryDirectory() as tmp:
    root = tree(Path(tmp))
    locked = root / 'MoveWell/Resources/standards.json'
    mark(locked)
    if lock(locked, True):
        try:
            status, said = source(root)
            check(status == 1 and 'could not be removed from 1 item(s)' in said and 'standards.json' in said,
                  f'a locked file keeps the quarantine: the script says which, and that it is still there\n{said}')
            check(marked(locked), 'and it is still there')
        finally:
            lock(locked, False)
    else:
        print('note: a file cannot be locked here (not root?): the "could not be removed" report was not exercised')

SOURCE_DAMAGE = [
    ('an icon with an alpha channel', lambda r: png(next((r / 'MoveWell').glob('**/*.png')), 1024, True), 'ITMS-90717'),
    ('an icon of another size', lambda r: png(next((r / 'MoveWell').glob('**/*.png')), 512, False), '512×512, not 1024×1024'),
    ('no icon', lambda r: next((r / 'MoveWell').glob('**/*.png')).unlink(), 'no PNG in AppIcon.appiconset'),
    ('a .DS_Store in the app\'s folder', lambda r: (r / 'MoveWell/Resources/.DS_Store').write_bytes(b'x'), 'MoveWell/Resources/.DS_Store'),
    ('a merge\'s leftover in the app\'s folder', lambda r: (r / 'MoveWell/RootView.swift.orig').write_text('x'), 'RootView.swift.orig'),
    ('a version changed in one configuration only',
     lambda r: (r / 'MoveWell.xcodeproj/project.pbxproj').write_text((r / 'MoveWell.xcodeproj/project.pbxproj').read_text().replace('MARKETING_VERSION = 1.0;', 'MARKETING_VERSION = 1.1;', 1)),
     'Debug and Release do not agree'),
]
for what, harm, expected in SOURCE_DAMAGE:
    with tempfile.TemporaryDirectory() as tmp:
        root = tree(Path(tmp))
        harm(root)
        status, said = source(root)
        check(status == 1 and expected in said, f'source, {what}: refused, saying "{expected}" (status {status}):\n{said}')
with tempfile.TemporaryDirectory() as tmp:
    root = tree(Path(tmp))
    png(next((root / 'MoveWell').glob('**/*.png')), 1024, False)
    status, said = source(root)
    check(status == 0, f'the PNG this check writes is read as it was written (opaque, 1024): {said}')

print(f'PASS: {passed} checks — the iPhone app as this tree describes it has a purpose text and a reason for everything its '
      f'sources use ({", ".join(names)}); {len(IPHONE_DAMAGE)} damaged iPhone apps, {len(MAC_DAMAGE)} damaged Mac apps and '
      f'{len(SOURCE_DAMAGE)} damaged trees refused, each for its reason; the download quarantine removed from a tree and a model folder.')
