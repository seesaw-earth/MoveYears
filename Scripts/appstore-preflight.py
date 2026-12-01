#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Before an upload to App Store Connect: the mistakes that come back by e-mail after the upload, looked for on this
Mac first. Run it on the Mac that builds the app.

    python3 Scripts/appstore-preflight.py source            # before building, once per unzipped copy of this tree
    python3 Scripts/appstore-preflight.py archive           # after Product > Archive: the newest archive
    python3 Scripts/appstore-preflight.py archive PATH      # ... or this .xcarchive or .app

`source` changes one thing: it removes the download quarantine (com.apple.quarantine) from this tree and from the
InstantHMR model folder. A tree unzipped from a browser download carries it on every file, a build copies it into
the app, and App Store Connect refuses a macOS app that contains it (ITMS-91109). Build clean afterwards (Product >
Clean Build Folder): a copy made by an earlier build keeps the attribute. It also looks at what the folders Xcode
bundles whole would put in the app, and at the iPhone app's icon.

`archive` changes nothing. It reads the app inside the archive, which is what is uploaded:
  1. no file with com.apple.quarantine (ITMS-91109), nothing left by the Finder, a zip or the source tree;
  2. Info.plist: the identifier and version the project names, a device build made with a current SDK
     (ITMS-90725), a purpose text for each protected kind of data the code refers to (ITMS-90683), the
     background tasks named, an icon and a launch screen;
  3. the privacy manifest, with a reason for each kind of "required reason" API the code refers to (ITMS-91053);
  4. on the iPhone app: the Core ML models an archive must contain, and none it must not;
  5. where the tools exist (a Mac with Xcode): arm64 only on the iPhone app, a signature that verifies, the sandbox
     on the Mac app.
It is a list of known mistakes, not Apple's validation: use Organizer > Validate App before Distribute App as well.

Exit status 0: nothing found. 1: something to correct (each line says what). 2: it could not look.
"""
import os
import plistlib
import re
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QUARANTINE = 'com.apple.quarantine'
MAC = sys.platform == 'darwin'
#: Since 2026-04-28 an upload must be built with the iOS 26 SDK or later (Xcode 26 or later).
MINIMUM_IOS_SDK = 26

found = []


def ok(text): print(f'  ok    {text}')
def note(text): print(f'  note  {text}')


def fail(text):
    found.append(text)
    print(f'  FAIL  {text}')


def ok_since(count, text):
    """ok, if nothing was found since `count` things had been."""
    if len(found) == count: ok(text)


def some(paths, root, limit=8):
    """A few of the paths, relative to root, for a message."""
    shown = [str(p.relative_to(root)) if p != root else '.' for p in paths[:limit]]
    return ', '.join(shown) + (f' … and {len(paths) - limit} more' if len(paths) > limit else '')


# --- the download quarantine -------------------------------------------------------------------------------------

def quarantined(root: Path) -> list:
    """Everything in root (root included) that carries the download quarantine."""
    if MAC:
        # The same two commands as Scripts/strip-quarantine.sh, the iPhone app's last build phase.
        run = subprocess.run(['/usr/bin/find', str(root), '-xattrname', QUARANTINE, '-print'],
                             capture_output=True, text=True)
        if run.returncode != 0 and not run.stdout:
            print(f'could not look for {QUARANTINE} in {root}: {run.stderr.strip()}', file=sys.stderr)
            sys.exit(2)
        return [Path(line) for line in run.stdout.splitlines() if line]
    # Not a Mac (this script's own checks): the attribute read directly, under the name Linux lets a user set.
    names = {QUARANTINE, 'user.' + QUARANTINE}
    marked = []
    for folder, folders, files in os.walk(root):
        for path in [Path(folder)] + [Path(folder) / f for f in files]:
            try:
                if names & set(os.listxattr(path, follow_symlinks=False)): marked.append(path)
            except OSError:
                pass
    return marked


def strip_quarantine(root: Path):
    if MAC:
        # Says "No such xattr" for every file without it, and exits 1: what counts is what is left afterwards.
        subprocess.run(['/usr/bin/xattr', '-r', '-d', QUARANTINE, str(root)], capture_output=True)
        return
    for path in quarantined(root):
        for name in (QUARANTINE, 'user.' + QUARANTINE):
            try: os.removexattr(path, name, follow_symlinks=False)
            except OSError: pass


# --- what does not belong in an app ------------------------------------------------------------------------------

def stray(root: Path, built: bool) -> list:
    """Files the Finder, a zip, a merge or the source tree leave behind. In a built app, sources too."""
    names = {'.DS_Store', '__MACOSX', '.git', '.gitignore', '.gitattributes', 'Thumbs.db', '__pycache__'}
    endings = ('.orig', '.rej', '.pyc') + (('.swift', '.xcstrings', '.mlpackage', '.mlmodel', '.py', '.sh', '.md',
                                            '.xcconfig', '.entitlements', '.pbxproj') if built else ())
    out = []
    for folder, folders, files in os.walk(root):
        for name in list(folders) + files:
            if name in names or name.startswith('._') or name.endswith(endings):
                out.append(Path(folder) / name)
                if name in folders: folders.remove(name)          # one line for a folder, not one per file in it
    return sorted(out)


# --- reading the project -----------------------------------------------------------------------------------------

def project_settings(name: str) -> dict:
    """The values a target's build settings give a name, in every configuration (so one value means they agree)."""
    path = ROOT / name / 'project.pbxproj'
    if not path.exists(): return {}
    text = path.read_text(errors='replace')
    out = {}
    for key in ('PRODUCT_BUNDLE_IDENTIFIER', 'MARKETING_VERSION', 'CURRENT_PROJECT_VERSION'):
        out[key] = sorted({m.strip().strip('"') for m in re.findall(rf'\b{key} = ([^;]+);', text)})
    return out


def png_header(path: Path):
    """(width, height, has an alpha channel) of a PNG."""
    data = path.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR': raise ValueError('not a PNG')
    width, height, _, colour = struct.unpack('>IIBB', data[16:26])
    return width, height, colour in (4, 6) or (colour == 3 and b'tRNS' in data)


# --- source ------------------------------------------------------------------------------------------------------

def source():
    print(f'Before building: {ROOT}')
    models = Path(os.environ.get('INSTANTHMR_MODELS_DIR') or Path.home() / 'Downloads' / 'coreml')
    for root in [ROOT] + ([models] if models.is_dir() else []):
        before = quarantined(root)
        if before: strip_quarantine(root)
        left = quarantined(root) if before else []
        if left:
            fail(f'{QUARANTINE} could not be removed from {len(left)} item(s) in {root}: {some(left, root)}')
        elif before:
            ok(f'{QUARANTINE} removed from {len(before)} item(s) in {root}')
        else:
            ok(f'no {QUARANTINE} in {root}')
    if not models.is_dir():
        note(f'no InstantHMR model folder at {models}: an archive of the iPhone app stops without it (INSTANTHMR.md)')

    # Folders Xcode bundles whole: everything in them that is not source goes into the app.
    for folder in ('MoveWell', 'MoveWellMac'):
        if not (ROOT / folder).is_dir(): continue
        junk = stray(ROOT / folder, built=False)
        if junk: fail(f'{folder}/ is copied into the app as it is, and holds: {some(junk, ROOT)} — delete them')
        else: ok(f'{folder}/ holds nothing the Finder, a zip or a merge left behind')

    icons = sorted((ROOT / 'MoveWell').glob('**/AppIcon.appiconset/*.png'))
    if not icons: fail('MoveWell: no PNG in AppIcon.appiconset')
    for icon in icons:
        try:
            width, height, alpha = png_header(icon)
        except (ValueError, struct.error, OSError) as error:
            fail(f'{icon.relative_to(ROOT)}: {error}'); continue
        if alpha: fail(f'{icon.name} has an alpha channel: the iPhone app\'s icon must be opaque (ITMS-90717)')
        elif (width, height) != (1024, 1024): fail(f'{icon.name} is {width}×{height}, not 1024×1024')
        else: ok(f'{icon.name}: 1024×1024, opaque')

    for project in ('MoveWell.xcodeproj', 'MoveWellMac.xcodeproj'):
        settings = project_settings(project)
        if not settings: continue
        if any(len(v) != 1 for v in settings.values()):
            fail(f'{project}: Debug and Release do not agree on {settings}')
        else:
            ids, version, build = (settings[k][0] for k in ('PRODUCT_BUNDLE_IDENTIFIER', 'MARKETING_VERSION',
                                                              'CURRENT_PROJECT_VERSION'))
            ok(f'{project}: {ids} {version} ({build})')
            note(f'  an upload needs a build number App Store Connect has not seen for {version}: '
                 f'raise CURRENT_PROJECT_VERSION for every new upload')
    note('now Product > Clean Build Folder, then Product > Archive, then: appstore-preflight.py archive')


# --- archive -----------------------------------------------------------------------------------------------------

#: A name in the app's code -> the Info.plist purpose texts, one of which must be there (ITMS-90683).
PROTECTED = [
    ((b'AVCaptureDevice',), ('NSCameraUsageDescription',)),
    ((b'AVAudioRecorder', b'AVAudioEngine', b'SNAudioStreamAnalyzer'), ('NSMicrophoneUsageDescription',)),
    ((b'PHPhotoLibrary',), ('NSPhotoLibraryAddUsageDescription', 'NSPhotoLibraryUsageDescription')),
    ((b'CMMotionActivityManager', b'CMPedometer', b'CMAltimeter', b'CMHeadphoneMotionManager', b'CMSensorRecorder'),
     ('NSMotionUsageDescription',)),
    ((b'CLLocationManager',), ('NSLocationWhenInUseUsageDescription', 'NSLocationAlwaysAndWhenInUseUsageDescription')),
    ((b'SFSpeechRecognizer',), ('NSSpeechRecognitionUsageDescription',)),
    ((b'HKHealthStore',), ('NSHealthShareUsageDescription', 'NSHealthUpdateUsageDescription')),
    ((b'CBCentralManager', b'CBPeripheralManager'), ('NSBluetoothAlwaysUsageDescription',)),
    ((b'NWBrowser', b'NWListener', b'MCSession', b'NSNetService'), ('NSLocalNetworkUsageDescription',)),
    ((b'CNContactStore',), ('NSContactsUsageDescription',)),
    ((b'EKEventStore',), ('NSCalendarsFullAccessUsageDescription', 'NSCalendarsWriteOnlyAccessUsageDescription',
                         'NSRemindersFullAccessUsageDescription', 'NSCalendarsUsageDescription')),
    ((b'LAContext',), ('NSFaceIDUsageDescription',)),
    ((b'ATTrackingManager',), ('NSUserTrackingUsageDescription',)),
]
#: A name in the app's code -> the kind of "required reason" API the privacy manifest must give a reason for.
REASONED = [
    ((b'NSUserDefaults',), 'NSPrivacyAccessedAPICategoryUserDefaults'),
    ((b'NSURLCreationDateKey', b'NSURLContentModificationDateKey', b'NSFileCreationDate', b'NSFileModificationDate'),
     'NSPrivacyAccessedAPICategoryFileTimestamp'),
    ((b'NSURLVolumeAvailableCapacity', b'NSURLVolumeTotalCapacityKey', b'NSFileSystemFreeSize', b'NSFileSystemSize'),
     'NSPrivacyAccessedAPICategoryDiskSpace'),
    ((b'systemUptime', b'mach_absolute_time'), 'NSPrivacyAccessedAPICategorySystemBootTime'),
    ((b'activeInputModes',), 'NSPrivacyAccessedAPICategoryActiveKeyboards'),
]
#: Scripts/bundle-instanthmr.sh and bundle-yolo-pose.sh: what an archive of the iPhone app holds, and what it must not.
MODELS_REQUIRED = ['InstantHMRMediumNet', 'InstantHMRFit2', 'MHRBodyKeypoints', 'yolo26l-pose']
MODELS_NOT_SHIPPED = ['InstantHMRSmallNet', 'InstantHMRTinyNet', 'InstantHMRNanoNet']


def newest_archive() -> Path:
    archives = sorted((Path.home() / 'Library/Developer/Xcode/Archives').glob('*/*.xcarchive'),
                      key=lambda p: p.stat().st_mtime, reverse=True)
    if not archives:
        print('no archive in ~/Library/Developer/Xcode/Archives: Product > Archive first, or give a path', file=sys.stderr)
        sys.exit(2)
    return archives[0]


def apps_in(path: Path) -> list:
    if path.suffix == '.app' and path.is_dir(): return [path]
    if path.suffix == '.xcarchive' and path.is_dir():
        apps = sorted((path / 'Products/Applications').glob('*.app'))
        if apps: return apps
    print(f'{path}: not an .xcarchive with an app in Products/Applications, nor an .app', file=sys.stderr)
    sys.exit(2)


def tool(*command):
    """A command's (exit status, output), or None where the tool does not exist (not a Mac with Xcode)."""
    try:
        run = subprocess.run(command, capture_output=True)
    except OSError:
        return None
    return run.returncode, (run.stdout + run.stderr).decode(errors='replace')


def check_app(app: Path):
    mac = (app / 'Contents/Info.plist').exists()
    resources = app / 'Contents/Resources' if mac else app
    info_path = app / 'Contents/Info.plist' if mac else app / 'Info.plist'
    print(f'{app}\n  the {"Mac" if mac else "iPhone"} app')
    try:
        info = plistlib.loads(info_path.read_bytes())
    except Exception as error:                                   # missing, unreadable, or not a property list
        fail(f'Info.plist cannot be read: {error}'); return
    executable = (app / 'Contents/MacOS' if mac else app) / str(info.get('CFBundleExecutable', ''))
    code = executable.read_bytes() if executable.is_file() else b''
    if not code: fail(f'the executable Info.plist names ({info.get("CFBundleExecutable")}) is not in the app')
    for framework in sorted((app / ('Contents/Frameworks' if mac else 'Frameworks')).glob('*.framework')):
        binary = framework / ('Versions/A/' if mac else '') / framework.stem
        if binary.is_file(): code += binary.read_bytes()

    # 1. the quarantine, and what does not belong
    marked = quarantined(app)
    if marked: fail(f'{QUARANTINE} on {len(marked)} item(s) (ITMS-91109): {some(marked, app)}')
    else: ok(f'no {QUARANTINE} on any file')
    junk = stray(app, built=True)
    if junk: fail(f'not part of an app: {some(junk, app)}')
    else: ok('nothing left by the Finder, a zip or the source tree')

    # 2. Info.plist
    before = len(found)
    project = project_settings('MoveWellMac.xcodeproj' if mac else 'MoveWell.xcodeproj')
    identifier, version, build = (info.get(k) for k in ('CFBundleIdentifier', 'CFBundleShortVersionString', 'CFBundleVersion'))
    named = project.get('PRODUCT_BUNDLE_IDENTIFIER')
    if not identifier: fail('Info.plist has no CFBundleIdentifier')
    elif named and identifier not in named: fail(f'the app is {identifier}; the project in this tree names {named}')
    else: ok(f'{identifier}')
    for key, value in (('CFBundleShortVersionString', version), ('CFBundleVersion', build)):
        if not re.fullmatch(r'\d+(\.\d+){0,2}', str(value or '')):
            fail(f'{key} is {value!r}: one to three whole numbers with full stops between them')
    ok_since(before, f'version {version} ({build}); shown as {info.get("CFBundleDisplayName") or info.get("CFBundleName")!r}')
    platform, sdk = info.get('DTPlatformName'), str(info.get('DTPlatformVersion') or '')
    if platform and 'simulator' in platform:
        fail(f'built for the simulator ({platform}): archive for Any iOS Device')
    if not mac:
        major = re.match(r'\d+', sdk)
        if not major: note('Info.plist does not say which SDK built it (DTPlatformVersion)')
        elif int(major.group()) < MINIMUM_IOS_SDK:
            fail(f'built with the iOS {sdk} SDK: an upload needs the iOS {MINIMUM_IOS_SDK} SDK or later (ITMS-90725)')
        else: ok(f'built with the iOS {sdk} SDK, Xcode build {info.get("DTXcodeBuild")}')
        note('  a beta of Xcode cannot upload: use a released Xcode, or its release candidate')
    if 'ITSAppUsesNonExemptEncryption' in info: ok(f'export compliance answered in the app: {info["ITSAppUsesNonExemptEncryption"]}')
    else: note('no ITSAppUsesNonExemptEncryption: App Store Connect will ask about encryption for every build')

    before = len(found)
    for key, value in sorted(info.items()):
        if key.endswith('UsageDescription') and not str(value).strip(): fail(f'{key} is empty (ITMS-90683)')
    for names, keys in PROTECTED:
        used = [n.decode() for n in names if n in code]
        if used and not any(str(info.get(k) or '').strip() for k in keys):
            fail(f'the code refers to {", ".join(used)}; Info.plist has no {" or ".join(keys)} (ITMS-90683)')
    ok_since(before, 'purpose texts: ' + (', '.join(k for k in sorted(info) if k.endswith('UsageDescription')) or 'none, and the code refers to nothing that needs one'))

    before = len(found)
    if mac:
        if not info.get('LSApplicationCategoryType'): fail('no LSApplicationCategoryType: a Mac app needs its category (ITMS-90242)')
        if not info.get('LSMinimumSystemVersion'): fail('no LSMinimumSystemVersion')
        ok_since(before, f'category {info.get("LSApplicationCategoryType")}, macOS {info.get("LSMinimumSystemVersion")} or later')
    else:
        modes = info.get('UIBackgroundModes') or []
        if ('processing' in modes or 'fetch' in modes) and not info.get('BGTaskSchedulerPermittedIdentifiers'):
            fail(f'UIBackgroundModes {modes} without BGTaskSchedulerPermittedIdentifiers')
        if not (info.get('CFBundleIcons') or info.get('CFBundleIconName')) or not (app / 'Assets.car').exists():
            fail('no app icon in the bundle (CFBundleIcons and Assets.car)')
        if not (info.get('UILaunchScreen') is not None or info.get('UILaunchStoryboardName')):
            fail('no launch screen (UILaunchScreen)')
        family = info.get('UIDeviceFamily') or []
        if 2 in family and not info.get('UIRequiresFullScreen'):
            every = {'UIInterfaceOrientationPortrait', 'UIInterfaceOrientationPortraitUpsideDown',
                     'UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight'}
            pad = set(info.get('UISupportedInterfaceOrientations~ipad') or info.get('UISupportedInterfaceOrientations') or [])
            if pad != every: fail('an iPad app that shares the screen must support all four orientations (ITMS-90474)')
        ok_since(before, f'background tasks, icon, launch screen; device family {family}')

    # 3. the privacy manifest
    before = len(found)
    manifest = resources / 'PrivacyInfo.xcprivacy'
    declared = set()
    if not manifest.exists():
        fail('no PrivacyInfo.xcprivacy in the app')
    else:
        try:
            privacy = plistlib.loads(manifest.read_bytes())
            declared = {d.get('NSPrivacyAccessedAPIType') for d in privacy.get('NSPrivacyAccessedAPITypes', [])
                        if d.get('NSPrivacyAccessedAPITypeReasons')}
        except Exception as error:
            fail(f'PrivacyInfo.xcprivacy cannot be read: {error}')
    for names, kind in REASONED:
        used = [n.decode() for n in names if n in code]
        if used and kind not in declared:
            text = f'the code refers to {", ".join(used)}; the privacy manifest gives no reason for {kind}'
            # Reasons are required of iOS, iPadOS, tvOS, visionOS and watchOS apps.
            note(text + ' (not required of a Mac app)') if mac else fail(text + ' (ITMS-91053)')
    ok_since(before, 'privacy manifest: ' + (', '.join(sorted(k.replace('NSPrivacyAccessedAPICategory', '') for k in declared)) or 'no reasons'))

    # 4. the models
    if not mac and (ROOT / 'Scripts/bundle-instanthmr.sh').exists():
        compiled = {p.stem for p in app.glob('*.mlmodelc')}
        missing = [m for m in MODELS_REQUIRED if m not in compiled]
        extra = [m for m in MODELS_NOT_SHIPPED if m in compiled]
        if missing: fail(f'model(s) not in the app: {", ".join(missing)} (INSTANTHMR.md; a YOLO-only release leaves InstantHMR out on purpose)')
        if extra: fail(f'model(s) that are not shipped: {", ".join(extra)}')
        if not missing and not extra: ok(f'models: {", ".join(sorted(compiled))}')

    # 5. what only a Mac with Xcode can say
    if code:
        archs = tool('/usr/bin/lipo', '-archs', str(executable))
        if archs is None or archs[0] != 0: note('architectures not read (lipo)')
        elif not mac and archs[1].split() != ['arm64']: fail(f'the iPhone app is built for {archs[1].split()}, not arm64 alone')
        else: ok(f'architectures: {" ".join(archs[1].split())}')
    signed = tool('/usr/bin/codesign', '--verify', '--deep', '--strict', str(app))
    if signed is None: note('signature not verified (codesign)')
    elif signed[0] != 0: fail(f'the signature does not verify: {signed[1].strip()[:300]}')
    else: ok('the signature verifies (the archive is signed for development; Distribute App signs it for the store)')
    if mac:
        granted = tool('/usr/bin/codesign', '-d', '--entitlements', '-', '--xml', str(app))
        if granted is None or b'<plist' not in granted[1].encode(): note('entitlements not read (codesign)')
        else:
            text = granted[1]
            try:
                rights = plistlib.loads(text[text.index('<?xml') if '<?xml' in text else text.index('<plist'):
                                             text.rindex('</plist>') + 8].encode())
            except Exception:
                rights = None
            if rights is None: note('entitlements not read (codesign)')
            elif rights.get('com.apple.security.app-sandbox') is not True: fail('the Mac app is not sandboxed (ITMS-90296)')
            else: ok('sandboxed')

    size = sum(p.stat().st_size for p in app.rglob('*') if p.is_file() and not p.is_symlink())
    note(f'{size / 1e6:.0f} MB in the app')


def archive(path):
    target = Path(path).expanduser() if path else newest_archive()
    print(f'The archive: {target}')
    for app in apps_in(target): check_app(app)
    note('next: Organizer > Validate App, then Distribute App')


def main(arguments):
    if arguments[:1] == ['source'] and len(arguments) == 1: source()
    elif arguments[:1] == ['archive'] and len(arguments) <= 2: archive(arguments[1] if len(arguments) == 2 else None)
    else:
        print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
        return 2
    if found:
        print(f'\n{len(found)} thing(s) to correct before uploading.')
        return 1
    print('\nNothing found.')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
