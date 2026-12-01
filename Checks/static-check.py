#!/usr/bin/env python3
"""Portable structure checks; not a substitute for an Xcode/iOS build."""
from pathlib import Path
import json, plistlib, re, subprocess, shutil, sys, xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
files = list((root / 'MoveWell').rglob('*.swift'))

swiftc = shutil.which('swiftc')
if swiftc:
    for f in files:
        subprocess.run([swiftc, '-frontend', '-parse', str(f)], check=True, stdout=subprocess.DEVNULL)

for f in root.rglob('*.json'):
    if '.build' in f.parts: continue
    json.loads(f.read_text())
for f in root.rglob('*.xcscheme'):
    ET.parse(f)

privacy = plistlib.loads((root/'MoveWell/PrivacyInfo.xcprivacy').read_bytes())
assert privacy['NSPrivacyTracking'] is False
assert privacy['NSPrivacyCollectedDataTypes'] == []

source = '\n'.join(p.read_text() for p in files)
assert len(re.findall(r'@main\b', source)) == 1
for forbidden in ['UploadService', 'SageMaker', 'demoScore', 'AWS', 'S3Object']:
    assert forbidden not in source, forbidden

project = (root/'MoveWell.xcodeproj/project.pbxproj').read_text()
assert 'PBXFileSystemSynchronizedRootGroup' in project
assert 'https://github.com/ultralytics/yolo-ios-app.git' in project
assert 'productName = UltralyticsYOLO;' in project
assert 'version = 8.9.15;' in project
assert project.count('MARKETING_VERSION = 1.0;') == 2
# The build number rises with every upload: the two configurations have to agree on it, whatever it is.
builds = re.findall(r'CURRENT_PROJECT_VERSION = (\d+);', project)
assert len(builds) == 2 and len(set(builds)) == 1 and int(builds[0]) >= 1, f'one build number in both configurations ({builds})'
# The product is MoveYears · 常动 (2026-11-29); the target, the module and the bundle identifier keep the working name.
assert project.count('INFOPLIST_KEY_CFBundleDisplayName = MoveYears;') == 2 and 'CFBundleDisplayName = MoveWell' not in project
assert 'modelName = "yolo26l-pose"' in source
assert 'ultralytics-yolo26l-pose-coreml-bundled' in source
assert 'YOLOLargestPersonSelector' in source
assert 'YOLOSubjectTracker' not in source
assert 'largest-person-box-per-frame' in source
assert 'poses.raw.json' in source
assert 'path = MoveWell;' in project
BUNDLE_ID = 'com.ziqingshi.moveyears'            # the app's identity to the phone and to App Store Connect; fixed by the first upload
assert project.count(f'PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};') == 2 and project.count('PRODUCT_BUNDLE_IDENTIFIER') == 2
assert 'ziqingshi.movewell' not in project, 'the working name is not in an identifier'
assert 'IPHONEOS_DEPLOYMENT_TARGET = 17.0;' in project
assert 'UIFileSharingEnabled = YES' not in project
assert project.count('INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription') == 2
assert '"zh-Hans",' in project and '\t\t\t\tes,' in project, 'knownRegions must list zh-Hans and es'
assert subprocess.run(['python3', '-I', str(root/'Checks/l10n-check.py')]).returncode == 0, 'localization check failed'
assert 'isExcludedFromBackup = true' in source
assert 'CODE_SIGNING_ALLOWED=NO' in (root/'Checks/check-on-mac.sh').read_text()
assert (root/'LICENSE').exists()
assert 'GNU AFFERO GENERAL PUBLIC LICENSE' in (root/'LICENSE').read_text(errors='ignore')
assert (root/'THIRD_PARTY_NOTICES.md').exists()
assert (root/'PRIVACY_POLICY.md').exists()
script=(root/'Scripts/bundle-yolo-pose.sh').read_text()
assert '4e576806e5ce6cfba83ae456c7814336c0161e92b9cff59e873bf0c8b1efe777' in script
assert 'coremlcompiler compile' in script
assert 'PBXShellScriptBuildPhase' in project and 'Bundle YOLO Pose Model' in project
assert 'MoveWell-AppIcon-1024.png' in (root/'MoveWell/Assets.xcassets/AppIcon.appiconset/Contents.json').read_text()
assert all('SPDX-License-Identifier: AGPL-3.0-only' in f.read_text() for f in files)
info = plistlib.loads((root/'MoveWell/Info.plist').read_bytes())
# The background tasks are named under the bundle identifier (a continued task's name has to be), in Info.plist and in the code alike.
assert sorted(info['BGTaskSchedulerPermittedIdentifiers']) == [f'{BUNDLE_ID}.analysis', f'{BUNDLE_ID}.continued.*']
assert 'processing' in info['UIBackgroundModes']
background_work = (root/'MoveWell/Services/BackgroundWork.swift').read_text()
assert f'static let processingIdentifier = "{BUNDLE_ID}.analysis"' in background_work and \
    f'static let continuedPrefix = "{BUNDLE_ID}.continued"' in background_work, 'the code names the tasks Info.plist permits'
assert not any('ziqingshi.movewell' in f.read_text() for f in files), 'no source file names the old identifier'
# InstantHMR: Medium only, quarantine stripped, licences bundled.
hmr_script = (root/'Scripts/bundle-instanthmr.sh').read_text()
models_line = next(l for l in hmr_script.splitlines() if l.startswith('MODELS='))
assert all(n not in models_line for n in ['SmallNet', 'TinyNet', 'NanoNet']), 'only the Medium network is bundled'
assert 'NOT_SHIPPED=' in hmr_script and 'xattr -r -d com.apple.quarantine' in hmr_script
for size in ['Small', 'Tiny', 'Nano']:
    assert f'InstantHMR{size}Net' not in source, f'{size} model referenced in app code'
    assert not list((root/'MoveWell').rglob(f'InstantHMR{size}Net.*')), f'{size} model inside the project'
assert 'netName = "InstantHMRMediumNet"' in source
assert 'Strip Quarantine Attributes' in project and 'strip-quarantine.sh' in project
assert 'xattr -r -d com.apple.quarantine' in (root/'Scripts/strip-quarantine.sh').read_text()
assert (root/'MoveWell/Licenses/SAM-License.txt').read_text().startswith('SAM License')
assert 'Apache License' in (root/'MoveWell/Licenses/Apache-2.0.txt').read_text()
assert '"SAM-License"' in source and '"Apache-2.0"' in source
# Required-reason APIs used by the app are declared.
declared = {d['NSPrivacyAccessedAPIType']: d['NSPrivacyAccessedAPITypeReasons'] for d in privacy['NSPrivacyAccessedAPITypes']}
for api, category in [('systemUptime', 'SystemBootTime'), ('UserDefaults', 'UserDefaults'),
                      ('volumeAvailableCapacity', 'DiskSpace'), ('creationDateKey', 'FileTimestamp')]:
    if api in source:
        assert f'NSPrivacyAccessedAPICategory{category}' in declared, f'{api} used but {category} not declared'
rules = json.loads((root/'MoveWell/Motor/Resources/rules.json').read_text())
sources = json.loads((root/'MoveWell/Motor/Resources/sources.json').read_text())['sources']
assert all(s in sources for r in rules['rules'] for s in r['sources']), 'rule cites an unknown source'
assert 'MGPS' in source and '.mgpose' in source
assert len(list((root/'Tests/MotorKitTests/Fixtures').glob('*.mgpose'))) >= 10

# The movement checks run silently in the public build (MoveWell/App/DisplayPolicy.swift): their
# results are stored and exportable, but nothing of them is drawn. Keep it that way.
policy = (root/'MoveWell/App/DisplayPolicy.swift').read_text()
assert re.search(r'#else\s+static let showsMovementChecks = false', policy), 'the public build must not show movement checks'
assert 'MOVEWELL_RESEARCH' not in project, 'the shared project must not define MOVEWELL_RESEARCH'
def swift(path): return (root/'MoveWell'/path).read_text()
review = swift('Features/Results/MemoryDetailView.swift')
assert 'report?.shown' not in review.replace('visibleReport?.shown', ''), 'review screen reads check results without DisplayPolicy'
assert 'if DisplayPolicy.showsMovementChecks {' in review, 'observations must be shown only where checks are shown'
assert review.count('visibleReport') >= 5
assert 'if DisplayPolicy.showsMovementChecks { MotorTrendsSection() }' in swift('Features/Checks/ProgressTab.swift')
assert swift('Features/Growth/GrowthExport.swift').count('DisplayPolicy.showsMovementChecks') == 2
assert 'ruleBook: MotorRuleBook? = DisplayPolicy.showsMovementChecks ? MotorRuleBook.bundled : nil' in swift('Services/LocalStore.swift'), \
    'the infant rule book must not run in the public build'
assert 'concern = true' in review and 'GetHelpView(memoryID' in review and 'GetHelpView()' in swift('Features/Dashboard/RootView.swift')
assert 'CheckResultsExport' in review, 'check results must stay exportable for research'
assert 'CMMotionManager' in swift('Services/CameraController.swift') and 'steadiness' in swift('Models/Memory.swift')
for gone in ['Features/Story', 'Features/Concern', 'Services/ReelExporter.swift', 'Services/MilestoneClassifier.swift']:
    assert not (root/'MoveWell'/gone).exists(), f'{gone} belongs to MoveGrow (the infant app MoveWell is built on) and was removed'
for word in ['struct Baby ', 'album.baby', 'setBaby(', 'StoryView(', 'ConcernView(', 'ReelExporter']:
    assert word not in source, f'infant code left behind: {word}'
# Help pages never depend on the analysis.
helppage = swift('Features/Checks/GetHelpView.swift')
for word in ['MotorReport', 'MotorFinding', 'motorTrends', 'motorReport', '.motor', 'VideoEstimates', 'CheckSummary']:
    assert word not in helppage, f'GetHelpView must not depend on results ({word})'
assert 'NSPhotoLibraryUsageDescription' not in project and 'NSPhotoLibraryUsageDescription' not in (root/'MoveWell/InfoPlist.xcstrings').read_text(), \
    'MoveWell must not ask to read the photo library (only to add to it: NSPhotoLibraryAddUsageDescription)'
for path in sorted((root/'MoveWell').rglob('*.swift')):
    code = path.read_text()
    assert 'PHAsset.fetchAssets' not in code and 'requestAuthorization(for: .readWrite)' not in code and 'PHAssetResourceManager' not in code, \
        f'{path.name} reads the photo library; videos come only from the system picker'

# MoveWell is a new app, not an update of MoveGrow: nothing may still point at MoveGrow's identity.
assert (root/'MoveWell.xcodeproj/xcshareddata/xcschemes/MoveWell.xcscheme').exists() and not (root/'MoveGrow.xcodeproj').exists()
assert 'name = MoveWell;' in project and 'PRODUCT_NAME = MoveWell;' in project and 'MoveGrow' not in project
assert '@main struct MoveWellApp' in source
for text in [source, project, (root/'MoveWell/Info.plist').read_text(), (root/'MoveWell/InfoPlist.xcstrings').read_text(),
             *[p.read_text() for p in (root/'docs').glob('*.html')]]:
    for old in ['com.ziqingshi.movegrow', 'seesaw-earth/MoveGrow', 'github.io/MoveGrow', 'MOVEGROW_']:
        assert old not in text, f'MoveGrow identity left: {old}'
assert 'appendingPathComponent("MoveWell", isDirectory: true)' in swift('Services/LocalFiles.swift')
# The repository and its pages are seesaw-earth/MoveYears: what the app's Settings open, what the pages link to and
# what the publishing script creates are the same address, and nothing a person opens names the working one.
REPOSITORY, SITE = 'https://github.com/seesaw-earth/MoveYears', 'https://seesaw-earth.github.io/MoveYears'
settings_links = swift('Features/Dashboard/RootView.swift')
for link in [f'{SITE}/privacy.html', f'{SITE}/support.html', REPOSITORY]:
    assert f'URL(string:"{link}")' in settings_links, f'Settings opens {link}'
for page in ['privacy.html', 'support.html', 'index.html']:
    assert (root/'docs'/page).exists(), f'docs/{page} is the page the app or the store links to'
publish = (root/'Scripts/publish-github.sh').read_text()
assert 'REPO="seesaw-earth/MoveYears"' in publish and f'SITE="{SITE}"' in publish
for name, text in [('the app', source), ('the publishing script', publish), ('PRIVACY_POLICY.md', (root/'PRIVACY_POLICY.md').read_text()),
                   ('APP_STORE_METADATA.md', (root/'APP_STORE_METADATA.md').read_text()), ('PUBLISH_GITHUB.md', (root/'PUBLISH_GITHUB.md').read_text()),
                   *[(f'docs/{p.name}', p.read_text()) for p in (root/'docs').glob('*.html')]]:
    for old in ['seesaw-earth/MoveWell', 'github.io/MoveWell']:
        assert old not in text, f'{name} still names {old}'

# MoveWell: the standard method decides; video estimates never score in the public build.
assert re.search(r'#else\s+static let showsMovementChecks = false\s+static let videoEstimatesScore = false', policy), \
    'the public build must not score video estimates'
summary = swift('Features/Checks/CheckSummary.swift')
assert 'guard DisplayPolicy.videoEstimatesScore, let v = r.video' in summary, 'video estimates may score only in research builds'
for f in (root/'MoveWell/Features/Checks').glob('*.swift'):
    code = f.read_text()
    if f.name != 'CheckSummary.swift':
        assert 'Scoring.fallRisk(' not in code and 'Scoring.sppb(' not in code and 'Scoring.sarcopenia(' not in code, \
            f'{f.name}: combined results come only from CheckSummary (which applies the standard-method rule)'
# The standards file: every cut-off cites a known source, and the Swift and Python readers agree on it.
std = json.loads((root/'MoveWell/Assessment/Resources/standards.json').read_text())
known = set(std['sources'])
def cited(node):
    if isinstance(node, dict):
        for k, v in node.items():
            if k in ('source', 'sources'):
                for s in ([v] if isinstance(v, str) else v):
                    assert s in known, f'standards.json cites an unknown source: {s}'
            else:
                cited(v)
    elif isinstance(node, list):
        for v in node: cited(v)
cited({k: v for k, v in std.items() if k != 'sources'})
assert all(std['sources'][s].get('url') or std['sources'][s].get('doi') or std['sources'][s].get('citation') for s in known), \
    'every standard source needs a citation, DOI or URL'
for fx in ['chair5_3d', 'chair5_2d', 'chair30_3d', 'chair5_tilted_3d', 'tug_3d', 'tug_turn6_3d', 'balance_3d', 'walk_3d',
           'walk_2d', 'tremor_3d', 'armcurl_3d', 'armcurl_partial_halfway_3d', 'armcurl_2d', 'armcurl_left_onset_swing_3d',
           'step_3d', 'step_tilted_3d', 'step_2d_front', 'step_onset_pause_3d', 'sitreach_3d', 'sitreach_knee_bent_3d',
           'sitreach_left_tilted_3d', 'sitreach_2d', 'sitreach_practice_3d', 'balance_oneleg_3d', 'turn_3d',
           'turn_nocue_tilted_3d', 'turn_2d', 'scratch_3d', 'scratch_left_practice_tilted_3d', 'scratch_2d', 'scoring',
           'neuro_arm_exam_3d', 'neuro_arm_exam_left_2d', 'neuro_foot_3d', 'neuro_foot_2d', 'neuro_tandem_3d',
           'neuro_heel_toe_3d', 'neuro_hands_vision', 'touch_taps', 'touch_spiral', 'touch_spiral_clean',
           'live_stands_front', 'live_stands_arms', 'live_stands_30s', 'live_tug', 'live_walk', 'live_balance',
           'live_knees', 'live_curls', 'live_fall', 'live_fall_gone', 'live_no_fall']:
    assert (root/f'Tests/AssessmentKitTests/Fixtures/{fx}.json').exists(), f'parity fixture {fx} missing'
for t in ['test_scoring.py', 'test_measures.py', 'test_neuro.py', 'test_live.py']:
    r = subprocess.run(['python3', '-I', '-B', str(root/'Research/elder-assessment/tests'/t)], capture_output=True, text=True)
    assert r.returncode == 0, f'Python reference test {t} failed:\n{r.stdout[-2000:]}{r.stderr[-2000:]}'
# Safety: every timed test passes the safety questions; the TUG and walk run with the helper's timer by default.
run = swift('Features/Checks/TestRunView.swift')
assert '@State private var phase: Phase = .safety' in run, 'tests start with the safety questions'
assert 'discardOnFinish' in run, 'a cancelled test must not leave its recording behind'
# Conservative additions (2026-11-25): harder versions only after easier ones, record-only tests stay unscored.
assert 'Tester.allCases.filter { !kind.needsHelper || $0 != .selfAlone }' in run, 'dual-task TUG and turn need a helper'
assert 'kind == .tugDual, singleTaskTUG == nil' in run, 'the dual-task TUG needs an ordinary TUG today first'
assert 'static let dualTaskTUGLimit = 15.0' in swift('Features/Checks/CheckSummary.swift'), 'dual-task TUG gate: ordinary TUG <= 15 s'
assert 'alone ? [.sideBySide, .semiTandem, .tandem]' in swift('Features/Checks/CheckCatalog.swift'), 'no one-leg stance alone'
assert '!completed && !alone && !s.onOneFoot' in run, 'one-leg stances only after heel-to-toe was held'
unscored = {'tug_dual_s', 'tug_dual_cost_pct', 'tug_dual_animals', 'turn180_right_steps', 'turn180_left_steps', 'turn180_right_s', 'turn180_left_s'}
assert not [c for c in std['cutoffs'] if c['measure'] in unscored], 'dual-task TUG and turn are recorded, never scored'
assert not (unscored & set(std['change'])), 'no change rule for record-only measures'
# The neurological movement tests (opt-in, 2026-11-25): never scored, never compared with a cut-off; a new one-sided
# weakness, numbness, trouble speaking or change in vision stops each of them before it starts; the walking ones need
# a helper and follow the balance test; the module is off unless turned on.
neuro_kinds = ['armDrift', 'handMoves', 'footMoves', 'tandemWalk', 'heelToeWalk', 'screenTap', 'spiral']
summary = swift('Features/Checks/CheckSummary.swift')
assert '.armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk, .screenTap, .spiral: return nil' in summary, 'neurological tests are never scored'
neuro_codes = {'tandem_walk_correct_steps', 'toe_walk_steps', 'heel_walk_steps', 'screen_taps_right_30s', 'screen_taps_left_30s'}
assert not [c for c in std['cutoffs'] if c['measure'] in neuro_codes] and not (neuro_codes & set(std['change'])), \
    'neurological measures have no cut-off or change rule'
parts = swift('Features/Checks/NeuroParts.swift')
safety = parts[parts.index('static func safetyQuestions'):parts.index('static func gate(')]
for k in neuro_kinds:
    case = re.search(r'case [^:]*\.' + k + r'\b[^:]*:\s*\n\s*return ([^\n]*)', safety)
    assert case and 'strokeQuestion' in case.group(1), f'{k}: the sudden one-sided symptoms question comes first'
assert 'case .tandemWalk:' in parts and 'need: Stance = kind == .tandemWalk ? .tandem : .semiTandem' in parts, 'neurological walks follow the balance test'
assert 'var needsHelper: Bool { [.tugDual, .turn180, .tandemWalk, .heelToeWalk].contains(self) }' in swift('Models/Checks.swift')
assert 'CheckCatalog.gate(kind) != nil, !CheckCatalog.gateOpen(kind, store.checks(of: .balance))' in run
assert 'strokeAnswer' in run and 'strokeAnswer' in swift('Features/Checks/TouchTestView.swift'), 'a yes to the stroke question leads to help'
assert '@State private var phase: Phase = .safety' in swift('Features/Checks/TouchTestView.swift'), 'touchscreen tests start with safety'
assert 'person?.neuroTests == true ? videoTests + neuroTests : videoTests' in swift('Features/Checks/CheckCatalog.swift') and \
    'if store.album.person?.neuroTests == true {' in swift('Features/Checks/ChecksHomeView.swift'), 'the module is opt-in'
neuro_files = ''.join(swift(f) for f in ['Assessment/NeuroMeasures.swift', 'Assessment/TouchMeasures.swift', 'Features/Checks/NeuroResultViews.swift'])
assert not re.search(r'UPDRS score|SARA score|TETRAS score|Parkinson’s disease likely|stroke likely', neuro_files), 'no rating-scale scores or labels'
# Stage 4c: AWGS 2025 is opt-in (AWGS 2019 / WS/T 888 stay the default); power needs a measured seat height.
assert 'sarcopeniaStandard == .awgs2025 ? "AWGS2025" : "AWGS"' in swift('Models/Person.swift'), 'AWGS 2025 must be opt-in'
assert 'let chair = r.conditions?.chairHeightCm else { return nil }' in swift('Features/Checks/CheckSummary.swift'), \
    'sit-to-stand power only with a measured seat height'
assert all(c['framework'] != 'AWGS 2025' or 'AWGS2025' in c['sources'] for c in std['cutoffs']), 'AWGS 2025 lines cite it'
for phrase in ['120 in mainland China, 911 in the US, 112 in Europe.', 'Tell your doctor about every fall, even without injury.']:
    assert phrase in helppage, f'help page lost: {phrase}'

# The 3D test guide ships in the app: one page, offline, a guide for every video test, in the app's three languages.
guide = (root/'MoveWell/Features/Checks/Guide/test-guide.html').read_text()
assert '<meta http-equiv="Content-Security-Policy" content="default-src \'none\';' in guide, 'the guide page must allow no network loads'
assert not re.search(r'(src|href)\s*=\s*["\']?(https?:)?//', guide), 'the guide page must not load anything'
catalog = swift('Features/Checks/CheckCatalog.swift')
video_tests = set(re.findall(r'\.(\w+)', re.search(r'static let videoTests: \[CheckKind\] = \[([^\]]*)\]', catalog).group(1)))
video_tests |= set(re.findall(r'\.(\w+)', re.search(r'static let neuroTests: \[CheckKind\] = \[([^\]]*)\]', catalog).group(1)))
assert set(re.findall(r"^    id: '(\w+)',", guide, re.M)) == video_tests, 'the guide must have exactly the app\'s tests (CheckKind raw values)'
assert 'T2(' not in guide and re.search(r'^  es: \{', guide, re.M), 'the guide needs Spanish as well as Chinese and English'
guide_view = swift('Features/Checks/TestGuideView.swift')
assert '.nonPersistent()' in guide_view and 'return isPage ? .allow : .cancel' in guide_view, 'the guide view stores nothing and opens only its page'
assert 'TestGuideView(kind: kind)' in swift('Features/Checks/TestHubView.swift') and 'TestGuideView(kind: kind, tab: tab' in run

# The exercise library (2026-11-26): its own tab, apart from the checks. One copy of the motion data (motions.json),
# given to the page by the app; the page loads nothing; the module reads no results and its own code touches no camera
# and no pose model (Follow Along's live picture is Features/ExerciseMirror, which only shows; filming is the recorded
# exercise); the web view is made only when an exercise is opened, draws nothing off screen and is let go when unused;
# the animations say they are teaching prototypes and nothing chooses them from results; Desk Break's MIT notice
# travels with the app; the development scripts stay out of the app bundle.
assert subprocess.run(['python3', '-I', str(root/'Research/exercise-library/tools/check_library.py')]).returncode == 0, 'exercise library check failed'
ex_dir = root/'MoveWell/Features/Exercise'
ex_code = re.sub(r'//.*', '', '\n'.join(p.read_text() for p in sorted(ex_dir.glob('*.swift'))))
for word in ['LocalStore', 'CheckSummary', 'CheckRecord', 'CheckKind', 'PoseEngine', 'InstantHMR', 'HMR', 'YOLO', 'LivePose', 'LivePipeline',
             'CameraController', 'AVCapture', 'MLModel', 'VideoAnalyzer', 'import CoreML', 'import Vision', 'import AVFoundation']:
    assert word not in ex_code, f'the exercise library must not touch {word}'
for f in (root/'MoveWell/Features/Checks').rglob('*.swift'):
    assert not re.search(r'\bExercise(Tab|Library|Notes|Viewer|DetailView|Routines?)\b|\bFollowAlong|\bRoutineStep\b', f.read_text()), \
        f'{f.name}: no exercise chosen from the checks'
viewer = swift('Features/Exercise/ExerciseViewer.swift')
assert '.nonPersistent()' in viewer and 'allowingReadAccessTo: page' in viewer and "? .allow : .cancel" in viewer, 'the viewer stores nothing and opens only its page'
assert 'window.__MW_LIBRARY__ = \\(data);' in viewer and 'ExerciseLibrary.dataURL' in viewer, 'the page gets motions.json itself, not a copy'
assert 'window.__mw.setActive(\\(on));' in viewer and 'let on = slot != nil && appActive' in viewer, 'nothing drawn off screen'
assert 'didReceiveMemoryWarningNotification' in viewer and 'releaseIfUnused' in viewer, 'the web view is let go when unused'
assert 'ExerciseViewer' not in swift('App/MoveWellApp.swift') + swift('Features/Dashboard/RootView.swift'), 'no web view at launch'
views = swift('Features/Exercise/ExerciseViews.swift')
assert 'tr("Teaching animation · not a prescription")' in views and 'ExerciseAboutSheet()' in views and 'aboutSeen' in views, 'the animations say what they are'
root_view = swift('Features/Dashboard/RootView.swift')
assert 'ExerciseTab(workspace: exerciseWorkspace, openSettings:' in root_view and '.tag("exercise")' in root_view, 'the Exercise tab'
assert 'resource: "MIT-DeskBreak"' in root_view and 'Shlomy Reshef' in (root/'THIRD_PARTY_NOTICES.md').read_text(), 'Desk Break MIT notice'
assert (root/'MoveWell/Licenses/MIT-DeskBreak.txt').read_text() == (root/'Research/exercise-library/LICENSE-DESK-BREAK.txt').read_text()
assert not list((root/'MoveWell').rglob('*.py')), 'no development script in the app bundle'
assert 'Research/exercise-library/preview/' in (root/'.gitignore').read_text(), 'the preview (a copy of the data) is not committed'

# Follow Along and My routines (2026-11-26, MoveYears interaction PRD, P0). Camera-free; one timeline; the animation's
# loops are demonstrations, never the person's repetitions; every movement starts with the person's tap; a rest ends
# in Get ready; pause/skip/end at any time; interruptions pause and silence; nothing is marked done except by the
# person in the summary; routines store IDs only, on this device, apart from the album; no profile needed.
# A continuous session (2026-11-27; the person's choice in the setup, for several exercises in a row) is the one
# exception to "a rest ends in Get ready": the first exercise still waits for Start, and each later one begins by itself
# only at the end of a rest of at least five seconds. The engine is not continuous unless asked.
fa = swift('Features/Exercise/FollowAlong.swift')
assert fa.count('state = .playing(') == 2 and 'mutating func start(now:' in fa and 'mutating func resume(now:' in fa, \
    'the demonstrations begin in one place (play) and go on in one (resume)'
assert re.findall(r'return play\((.*?), now: now\)', fa) == ['i', 'i + 1'], 'movement starts from Start, or — continuous only — at the end of a rest'
assert 'guard case .preparing(let i) = state else { return [] }\n        return play(i, now: now)' in fa, 'Start begins the exercise that is ready'
end_rest = fa[fa.index('private mutating func endRest('):]
assert 'if continuous { return play(i + 1, now: now) }\n        state = .preparing(i + 1)' in end_rest and \
    'if now >= restEnds { return endRest(after: i, now: now) }' in fa, \
    'a rest ends in Get ready, not in movement — unless the person chose a continuous session'
assert 'init(items: [FollowAlongItem], pace: FollowAlongPace = .normal, continuous: Bool = false, coaching: Bool = false)' in fa and \
    'continuous ? max(item.restSeconds, FollowAlong.minLead) : item.restSeconds' in fa and 'static let minLead = 5' in fa, \
    'not continuous unless asked; then at least five seconds before the next exercise starts by itself'
assert 'case .paused(let i, let resting) = state' in fa and 'return []' in fa[fa.index('mutating func resume('):fa.index('/// Leave the current exercise')], \
    'nothing resumes by itself'
plan_src = swift('Features/Exercise/FollowAlongPlan.swift')
assert 'var playsContinuously: Bool { continuous && exercises.count > 1 }' in plan_src and \
    'continuous: plan.playsContinuously, coaching: ExerciseCoach.enabled)' in swift('Features/Exercise/FollowAlongViews.swift') and \
    'Toggle(isOn: Binding(get: { plan.continuous }' in swift('Features/Exercise/FollowAlongViews.swift'), \
    'continuous only for several exercises, and the person can turn it off in the setup'
follow_code = '\n'.join(swift(f) for f in ['Features/Exercise/FollowAlong.swift', 'Features/Exercise/FollowAlongSession.swift', 'Features/Exercise/FollowAlongPlan.swift',
                                          'Features/Exercise/FollowAlongViews.swift', 'Features/Exercise/RoutineViews.swift'])
assert not re.search(r'tr\("[^"]*\b(rep|reps|repetition|repetitions)\b', follow_code, re.I), 'no repetition is claimed: demonstrations only'
ex_all = '\n'.join(p.read_text() for p in sorted(ex_dir.glob('*.swift')))
assert ex_all.count('notes.markDone(') == 1 and 'notes.markDone(did.sorted()' in swift('Features/Exercise/FollowAlongViews.swift'), \
    'only the person marks what they did, in the summary'
assert 'did = State(initialValue: Set(session.engine.outcomes.indices.filter { session.engine.outcomes[$0].finished }))' in follow_code, \
    'skipped or stopped exercises are not marked unless the person turns them on'
sess_fa = swift('Features/Exercise/FollowAlongSession.swift')
assert 'if needed, ticker == nil {' in sess_fa and 'ticker?.cancel()' in sess_fa, 'one ticker at most'
assert 'UIApplication.willResignActiveNotification' in sess_fa and 'AVAudioSession.interruptionNotification' in sess_fa and \
    '.onChange(of: tv.connected) { _, _ in session.interrupt() }' in follow_code, 'interruptions pause Follow Along'
assert 'UIAccessibility.isVoiceOverRunning' in sess_fa and 'caption = text' in sess_fa, 'every cue as text; VoiceOver gets it instead of a second voice'
assert 'isIdleTimerDisabled = true' in sess_fa and 'isIdleTimerDisabled = false' in sess_fa, 'the screen stays awake during a session only'
routines = swift('Features/Exercise/ExerciseRoutines.swift')
assert 'static let key = "exercise.routines"' in routines and 'unreadableKey' in routines and 'keyframes' not in routines, \
    'routines: IDs only, on this device, an unreadable list kept aside'
assert 'let figure = c.mode == "follow" ? playback : nil' in viewer and 'stack.last(where: { $0.slot?.window != nil })' in viewer, \
    'the viewer plays only in Follow Along and returns to the screen below'
page = (root/'MoveWell/Features/Exercise/Library/exercise-library.html').read_text()
assert 'select, play, pause, seek, setRate, setMode, playback, position,' in page and 'html.follow .panel' in page, 'the page bridge'
root_view = swift('Features/Dashboard/RootView.swift')
assert root_view.index('if store.recoveryRequired') < root_view.index('store.album.person == nil && !exerciseFirst'), \
    'an album that cannot be opened is never treated as no profile'
assert root_view.count('ProfileNeededView(kind:') == 2 and 'enum Kind { case checks, records }' in root_view, \
    'checks and records ask for the profile; exercise does not'

# The unattended mode (2026-11-26): alone, one iPhone on a stand, a TV as the screen. Only tests safe alone; the walks
# only for the green tier; timed tests have no standard value until a person checks them frame by frame; the live
# picture is hidden while a test runs; the remote is off during a test; a possible fall stops everything; the
# microphone only listens for the start beep and the movie file stays silent.
plan = swift('Features/Unattended/UnattendedPlan.swift')
assert 'static let never: [CheckKind] = [.tugDual, .turn180, .tandemWalk]' in plan, 'no dual-task TUG, turn or heel-to-toe walk alone'
assert 'static let greenOnly: [CheckKind] = [.walk4m, .tug, .step2min, .backScratch, .heelToeWalk]' in plan, 'the walks only for the green tier'
# Gate A, R-03: green only when every condition is known to be met; an unanswered question or no recent FRAIL result
# is not evidence of low risk (it was once taken as 0 points).
elig = swift('Features/Unattended/UnattendedEligibility.swift')
assert 'UnattendedCondition.allCases.allSatisfy { states[$0] == .satisfied } ? .green : .yellow' in elig, 'green only when all is known and met'
assert 'answer.map { $0 ? .notSatisfied : .satisfied } ?? .unknown' in elig and 'frailValidFor' in elig, 'unknown stays unknown'
assert '?? 0' not in plan + elig and '?? true' not in swift('Features/Unattended/UnattendedViews.swift'), 'no default answers for the tier'
sess = swift('Features/Unattended/UnattendedSession.swift')
assert 'var reviewed: Bool { [.chair5, .walk4m, .tug].contains(kind) }' in plan
assert 'c.proposed = VideoTimingProposal(' in sess and 'timed.seconds' not in sess, 'unattended timed tests wait for a person\'s check'
assert 'case .placing, .calibrating, .waiting: return true' in sess, 'no live mirror while a test runs'
assert 'remote.isEnabled = false' in sess[sess.index('private func startRecording()'):sess.index('/// "Ready…", the beep')], 'no pointing during a test'
assert 'raiseAlarm()' in sess and 'LiveFall(ref: ref)' in sess, 'a possible fall stops the session'
assert 'if step.kind == .heelToeWalk { c.inPlace = true }' in sess and 'heelToeGateOpen()' in sess, 'toes and heels only standing in place, after the half step'
assert 'Stance.sequence(alone: true)' in sess, 'no one-leg stance in the unattended mode'
# P0 (MoveYears PRD): after a result the person chooses Continue, Repeat or Finish (nothing advances by itself);
# interruptions pause, stop a test being measured as stopped, and wait for Resume; the fall alarm is never paused.
show_result = sess[sess.index('private func showResult('):sess.index('func finishNow()')]
assert 'self.next()' not in show_result and 'after(10)' not in show_result, 'no automatic advance after a result'
views_u = swift('Features/Unattended/UnattendedViews.swift')
assert 'PosePad(id: "next", title: tr("Continue")' in views_u and 'session.finishNow()' in views_u and 'Button { session.next() }' in views_u, \
    'Continue / Repeat / Finish, by pointing and by touch'
interrupt = sess[sess.index('func interrupt(_ reason: PauseReason)'):sess.index('func tvChanged(')]
assert 'case .alert, .finished, .paused:\n            // The fall alarm keeps going' in interrupt and 'stopped = true' in interrupt, \
    'interruptions never pause the alarm; a measured test stops as stopped'
assert 'UIApplication.didEnterBackgroundNotification' in sess and 'AVAudioSession.interruptionNotification' in sess and \
    'session.tvChanged(connected: connected)' in views_u, 'background, audio and TV interruptions'
assert 'guard !alerting, self.phase != .alert, !paused else { return }' in sess, 'a late save never covers the alarm or a pause'
# Launch: the app delegate gives SwiftUI a new scene configuration for the app's window. Handing back the session's
# own one (it names SwiftUI's AppSceneDelegate) made SwiftUI forward responds(to:) to itself until the main thread's
# stack overflowed: a black screen at launch (first Xcode build, 2026-11-26).
tv_src = swift('Live/TVDisplay.swift')
assert 'return connectingSceneSession.configuration' not in tv_src and \
    'return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)' in tv_src, 'a new scene configuration, never the session\u2019s own'
cam = swift('Services/CameraController.swift')
assert 'movie.connection(with: .audio)?.isEnabled = false' in cam, 'the movie file stays silent'
beep = swift('Live/StartBeep.swift')
assert 'append' not in beep[beep.index('private func analyse'):], 'the beep listener keeps no sound'
review = swift('Features/Checks/TimingReviewView.swift')
assert 'Text(CheckCatalog.reviewerTitle(.family)).tag(Tester.family)' in review and '.selfAlone' not in review, 'a family member or a professional checks the timing'
assert 'INFOPLIST_KEY_NSMicrophoneUsageDescription' in (root/'MoveWell.xcodeproj/project.pbxproj').read_text(), 'microphone permission text'
assert not (root/'MoveWell/Live/Models/yolo26n-pose.mlpackage').exists() or (root/'MoveWell/Live/Models/yolo26n-pose.mlpackage/Manifest.json').exists(), 'the live model, when present, is a complete package (optional: without it the app uses Apple Vision)'

# Background analysis the person steers: a pause holds the whole queue and asks iOS for no time; notifications are
# opt-in and never carry a result (a lock screen is not private).
queue = swift('Services/LocalStore+Analysis.swift')
start_next = queue[queue.index('func startNextAnalysis()'):queue.index('private func jobDidFinish')]
assert 'if analysisHeld' in start_next, 'a paused queue must not start the next video'
assert '!LocalStore.shared.analysisPausedByUser' in swift('Services/BackgroundWork.swift'), 'no background task while paused'
notifier = swift('Services/AnalysisNotifier.swift')
assert 'guard enabled' in notifier and 'requestAuthorization' in notifier, 'notifications only after the person asked for them'
assert not re.search(r'CheckCatalog\.(value|videoValue)|scored\(|\.video\b|timed\b', notifier), 'a notification must never show a result'
# Several videos of a test on one day: the day's result follows the summaries' own rules (faster 4 m walk, else last).
sessions = swift('Features/Checks/TestSessions.swift')
assert 'last.kind == .walk4m' in sessions and 's.scored($0) != nil' in sessions, 'the counted trial follows CheckSummary'
# Gate A, R-04: one formal gate for every value; interrupted trials are missing, never 0 and never a value; formal
# choices stay inside one session (records from before sessions are grouped by day, as a retrospective summary).
summary_src = swift('Features/Checks/CheckSummary.swift')
scored_src = summary_src[summary_src.index('func scored(_ r: CheckRecord) -> Double? {'):summary_src.index('func counts(')]
assert scored_src.index('guard eligible(r) else { return nil }') < scored_src.index('switch r.kind'), 'the result gate comes first'
assert 'r.interrupted != true && !(r.stopped == true && r.timed?.unable != true)' in summary_src, 'what an eligible trial is'
assert '$0.conditions?.sessionID == id' in summary_src and 'func sppb(session: UUID? = nil)' in summary_src, 'formal choices within a session'
assert 'stopNow(reason: "interrupted")' in run and 'interrupted: interrupted ? true : nil' in run, 'leaving the app interrupts a test'
assert 'interrupted: stopped ? true : nil' in sess, 'an unattended test stopped while it ran is an interruption'
assert 'conditions.singleTaskRecordID = prior.id' in run, 'the dual-task TUG keeps its identified prerequisite'
# Gate A, R-05: the tapping attempt's late callbacks are guarded by its ID; the touches and the result are saved together.
touch_src = swift('Features/Checks/TouchTestView.swift')
tap_src = swift('Features/Checks/TapAttempt.swift')
assert 'guard taps.go(id, at:' in touch_src and 'taps.deadline(id) else { return }' in touch_src, 'Go and Stop for this attempt only'
assert 'guard attempt?.go(attempt: id, at: t) == true' in tap_src and 'guard attempt?.deadlineReached(attempt: id) == true' in tap_src, \
    'the session passes each callback its attempt\'s ID'
assert 'TouchEvidence.commit(' in touch_src and 'catch { store.error = error.localizedDescription }' not in touch_src, \
    'a result is not saved as complete without its touches'

# Release reliability (2026-11-26, Phase 0 of the product, performance, reliability and data review).
# Album writes: a failed snapshot is kept and retried, never dropped.
files_src = swift('Services/LocalFiles.swift')
assert 'if latest == nil { latest = next }' in files_src and 'func flushNow() -> Bool' in files_src, 'a failed album write is kept and retried'
# Deletion: a recording's files are erased only once the album without it is on disk.
store_src = swift('Services/LocalStore.swift')
delete_src = store_src[store_src.index('func deleteMemory('):store_src.index('// MARK: recovery')]
assert delete_src.index('guard writer.flushNow() else { return }') < delete_src.index('removeItem(at: file)'), \
    'files are erased only after the index is durable'
assert '".hands", ".jpg"]' in store_src and 'name.hasPrefix("moment-")' in store_src, 'launch cleanup covers hand tracks and moment pictures'
assert store_src.index('recoverKeptAnalyses()') < store_src.index('observePowerState()'), 'interrupted re-analyses are recovered before any analysis'
# Re-analysis never deletes the earlier analysis before the new one is saved.
analysis_src = swift('Services/LocalStore+Analysis.swift')
assert analysis_src.count('for name in PoseFiles.all(id) { LocalFiles.remove(name) }') == 1 and \
    '} else {\n            for name in PoseFiles.all(id) { LocalFiles.remove(name) }    // no results' in analysis_src, \
    'pose files are deleted only for a video without results'
reanalyze_src = analysis_src[analysis_src.index('func reanalyze(_ id: UUID) {'):analysis_src.index('// MARK: keeping the earlier analysis')]
assert 'guard keepEarlierAnalysis(id) else' in reanalyze_src and 'LocalFiles.remove' not in reanalyze_src, 'reanalyze sets aside, never deletes'
quick_src = analysis_src[analysis_src.index('private func quickPass('):analysis_src.index('private func detailPass(')]
assert 'guard keepEarlierAnalysis(id) else' in quick_src and quick_src.index('try update(cur)') < quick_src.index('dropEarlierAnalysis(id)'), \
    'an engine update sets aside too; the earlier analysis goes only after the new one is saved'
assert 'restoreEarlierAnalysis(id, failed: true)' in analysis_src and 'm.reanalysisFailedAt == nil' in analysis_src, \
    'a failed re-analysis puts the earlier one back and is not retried by itself'
safe_src = swift('Services/AnalysisSafekeeping.swift')
assert 'guard !fs.fileExists(dir) else { throw SafekeepingError.folderExists }' in safe_src and 'name.contains("/")' in safe_src, \
    'kept analyses: fresh folders only, plain file names only'
# Gate A, R-02: a rollback that fails keeps everything; nothing kept goes before it is verifiably back or superseded.
set_aside = safe_src[safe_src.index('static func setAside('):safe_src.index('static func mark(')]
assert 'try?' not in set_aside and 'throw SafekeepingError.rollbackIncomplete' in set_aside, 'a failed reverse move is an error, not cleaned up'
assert 'guard missing.isEmpty else' in safe_src and 'func problem(_ j: Journal' in safe_src, 'journals and kept files checked before anything moves'
assert analysis_src.count('AnalysisSafekeeping.verifyRestored(id, root: root) { AnalysisSafekeeping.discard(id, root: root) }') == 2, \
    'a restored analysis is discarded only once verified and the album is on disk'
assert 'try? AnalysisSafekeeping.putBack' not in analysis_src and 'keptAnalysisProblems.insert(id)' in analysis_src, \
    'a failed put-back leaves the kept files and says so'
assert 'cur.analysisGeneration = UUID()' in quick_src, 'a committed analysis has a new generation'
# Signposts: local, fixed names, nothing personal.
perf_src = swift('Services/Perf.swift')
assert 'OSSignposter' in perf_src and not re.search(r'\b(Logger|print\(|NSLog|URLSession)', perf_src), 'signposts only, nothing logged or sent'
for f in files:
    for m in re.finditer(r'Perf\.(?:measure|timed|begin|event)\(\s*"([^"]*)"', f.read_text()):
        assert '\\(' not in m.group(1), f'{f.name}: a signpost name is a fixed string'
# The research export says what it is in MoveWell; stored formats keep their identifiers.
exports_src = swift('Services/Exports.swift')
assert 'format = "movewell.check-results/2"' in exports_src and 'validated on infants' not in exports_src, 'the research export notice is MoveWell\'s'
assert 'var format = "movegrow.hmr3d"' in swift('InstantHMR/HMRTrack.swift') and 'var format = "movegrow.pose.binary"' in swift('Motor/MotorPose.swift'), \
    'stored formats the app reads back keep their identifiers'

# --- Gate B: ProtocolKit (MoveWell/Protocol, ProtocolLibrary) -------------------------------------------------------
# The compiled protocols are exactly what their sources compile to (drift fails), and the runtime stays pure.
compile_check = subprocess.run([sys.executable, '-I', '-W', 'ignore', str(root / 'ProtocolLibrary' / 'compile.py'), '--check'],
                               capture_output=True, text=True)
assert compile_check.returncode == 0, 'ProtocolLibrary/compile.py --check failed (needs pyyaml and jsonschema>=4.18):\n' + compile_check.stderr
protocol_files = sorted((root / 'MoveWell' / 'Protocol').glob('*.swift'))
for f in protocol_files:
    text = f.read_text()
    imports = set(re.findall(r'^import (\w+)', text, re.M))
    assert imports <= {'Foundation'}, f'{f.name}: ProtocolKit is Foundation only ({imports})'
    assert not re.search(r'\b(AssessmentKit|MotorKit|LocalStore|CheckSummary|TapAttempt)\b', text), f'{f.name}: ProtocolKit knows no app code'
runtime_src = (root / 'MoveWell' / 'Protocol' / 'ProtocolRuntime.swift').read_text()
reduce_src = runtime_src[runtime_src.index('public static func reduce('):]
assert not re.search(r'\bDate\(\)|\bUUID\(\)|systemUptime|FileManager|random|DispatchQueue|Task \{|print\(', reduce_src), \
    'the reducer has no clock, no random IDs, no files, no tasks'
assert 'case .stopRequested(let reason), .safetyInterruption(let reason):' in runtime_src and 's.invalidated = true' in runtime_src, \
    'the platform stop path invalidates the attempt'
journal_src = (root / 'MoveWell' / 'Protocol' / 'ProtocolJournal.swift').read_text()
submit_src = journal_src[journal_src.index('public func submit('):journal_src.index('public static func hash(')]
assert submit_src.index('try store.append(') < submit_src.index('state = r.state'), 'an event is journaled before the state advances'
package = (root / 'Package.swift').read_text()
assert '.target(name: "ProtocolKit", path: "MoveWell/Protocol", exclude: ["Resources"])' in package and 'name: "ProtocolKitTests"' in package, \
    'ProtocolKit is a package target with its tests'
# --- Gate C: the screenTap pilot in shadow -----------------------------------------------------------------------------
pilot_src = swift('Features/Checks/ScreenTapPilot.swift')
enabled_src = pilot_src[pilot_src.index('static var isEnabled: Bool {'):pilot_src.index('/// The compiled protocol bundled')]
assert '#if DEBUG || MOVEWELL_RESEARCH' in enabled_src and '#else\n        return false' in enabled_src, 'the shadow exists only in Debug and research builds'
assert not re.search(r'^import (?!Foundation)', pilot_src, re.M) and 'say(' not in pilot_src, 'the shadow does nothing physical'
assert 'for effect in r.effects { pending[effect.kind] = effect.id }' in pilot_src, 'the shadow only remembers the effects it is asked for'
assert 'ScreenTapShadow.isEnabled, let compiled = ScreenTapShadow.bundled()' in touch_src, 'the shadow runs only when turned on'
# TV screens (TV, Casting and Remote Interaction plan, phase A; 2026-11-27). Only the TV-aware screens give the TV a
# screen of MoveWell's own; the app's root never does (it once showed a still page on the TV in every part of the app,
# never the phone's camera or figure). The iOS 26 path puts a window on the TV's scene only while one is wanted; built
# with the iOS 27 SDK and on iOS 27, the scene accessories alone, and the app delegate keeps no role logic.
uncommented = lambda t: re.sub(r'//.*', '', t)
assert '.tvAccessory(' not in uncommented(swift('App/MoveWellApp.swift')), 'the app root offers no TV screen: elsewhere the TV mirrors the phone'
tv_users = sorted(str(f.relative_to(root/'MoveWell')) for f in (root/'MoveWell').rglob('*.swift') if '.tvAccessory(' in uncommented(f.read_text()))
assert tv_users == ['Features/Exercise/FollowAlongViews.swift', 'Features/Unattended/UnattendedViews.swift'], f'TV-aware screens only: {tv_users}'
assert 'let want = TVDisplay.shared.wanted' in tv_src and 'removeWindow()' in tv_src and 'if #available(iOS 27.0, *) { return false }' in tv_src, \
    'the iOS 26 path shows the TV screen only while wanted; none of it on iOS 27 with the iOS 27 SDK'
assert 'var wanted: Bool { !offers.isEmpty && !onPhone && Self.isEnabled }' in tv_src, 'a TV screen only while a TV-aware screen is up'
# Follow Along on the TV (phase B): the TV reads the same session — no clock, timer or voice of its own — and every
# button of the phone and the remote carries the state it was shown for.
fa_tv = swift('Features/Exercise/FollowAlongTV.swift')
assert not re.search(r'\b(Timer|Task\.sleep|VoiceGuide|AVSpeech)', fa_tv), 'the TV has no clock or voice of its own'
stage_views = swift('Features/Exercise/ExerciseStageViews.swift')
assert 'session.dispatch($0)' in fa_tv and 'session.dispatch($0)' in swift('Features/Exercise/FollowAlongViews.swift') and \
    'command(c, shown: shown, revision: revision)' in stage_views and not re.search(r'\b(Timer|Task\.sleep|VoiceGuide|AVSpeech)', stage_views), \
    'buttons carry the state and the revision they were shown for; the shared stage views have no clock or voice of their own'
assert 'guard state == shown else { return nil }' in fa, 'an out-of-date button does nothing (except Pause and End)'
# Choosing with the body (MoveWell/Interaction): Foundation only, on the frames' own times, never a measurement.
inter = swift('Interaction/PoseInteraction.swift')
assert 'import Foundation' in inter and not re.search(r'import (SwiftUI|UIKit|AVFoundation|CoreML|Vision)|Date\(\)|CACurrentMediaTime|systemUptime', inter), \
    'the interaction core is pure and uses the acquisition time it is given'
# The recorded exercise (Pose Control and 3D Exercise plan; experimental): offered only when turned on in Settings and
# chosen each time; apart from the camera-free library; silent movie files; no navigation while an exercise plays; the
# start cue only after the camera confirmed recording; no analysis during the session; each video registered once,
# with its analysis pinned to InstantHMR and held — never run with another engine — when that cannot run.
rec = swift('Features/RecordedExercise/RecordedExerciseSession.swift')
assert '@AppStorage("exercise.recorded.experimental") private var recordedExercise = false' in swift('Features/Dashboard/RootView.swift') and \
    '@AppStorage("exercise.recorded.experimental") private var recordedOffered = false' in swift('Features/Exercise/FollowAlongViews.swift') and \
    '    var recorded = false\n' in swift('Features/Exercise/FollowAlongPlan.swift'), 'filmed only when offered in Settings and chosen'
assert 'camera.listensForBeep = false' in rec and 'AVCaptureAudio' not in rec, 'the exercise videos are silent'
assert 'case .idle, .playing:\n                return [:]' in rec, 'no choices (the window closed) while an exercise plays'
arming = rec[rec.index('private func armingStep('):rec.index('private func recordingConfirmed(')]
confirmed_guard = 'guard left <= 0, let segment = armedSegment, recorder.current == segment, recorder.isRecording,\n              let since = recordingSince, now - since >= Self.leadIn else { return }'
assert rec.count('follow.command(command, shown: shown)') == 1 and 'case .recording(let id):' in rec and 'recordingConfirmed(id)' in rec and \
    confirmed_guard in arming and arming.index(confirmed_guard) < arming.index('follow.command(command, shown: shown)'), \
    'the movement starts only after the camera confirmed recording'
# From "I'm ready" to the first movement (2026-11-27): the file is asked for at once and a countdown is on the screen;
# no waiting for hands seen lowered, no fixed sleep. A continuous session: the next file before the rest ends, the rest
# held until the camera has confirmed it, and the exercise begun only in that file. A file in which no exercise began is
# removed. Nobody in view during a continuous rest pauses. Upper-body framing: an unseen hand counts as lowered.
assert 'releaseWait' not in rec and 'handsLowered' not in rec and 'Task.sleep(nanoseconds: UInt64(Self.leadIn' not in rec and \
    'countdown = armCounts' in rec and 'armingStep(now: LivePipeline.hostNow)' in rec, \
    'Ready starts the file and a visible countdown at once; nothing is waited for unseen'
pre = rec[rec.index('private func preRollStep('):rec.index('private func preRollFailed(')]
assert 'guard follow.engine.continuous, stage == .follow' in pre and 'follow.holdRest(atLeast: 0.75)' in pre and \
    'if let segment = preRolled, recorder.current == segment {\n                    playingSegment = segment' in rec, \
    'a continuous session: the rest waits for the camera, and the next exercise begins only in a confirmed file'
assert 'if let (a, k) = record.segment(id), record.attempts[a].segments[k].movement.isEmpty {\n            try? FileManager.default.removeItem(at: url)\n            apply(recorder.discard(id))\n            return' in rec and \
    "guard segments[id]?.stage == .validating else { return [] }\n        segments[id]?.stage = .discarded" in swift('Features/RecordedExercise/ExerciseRecorder.swift'), \
    'a finished file that holds no exercise is removed, not saved'
assert 'case .resting: watched = follow.engine.continuous && stage == .follow' in rec, \
    'nobody in the picture during a continuous rest: the session pauses, the routine never runs on in an empty room'
assert 'if framing == .upperBody {' in rec and 'seated.unseenLowered = Self.unseenLowered' in rec and \
    'var unseenLowered: Double? = nil' in inter, 'an unseen hand counts as lowered only with upper-body framing'
assert 'window.cycleSeconds = item?.cycleSeconds' in rec and 'window.position = position' in rec, \
    'each movement window carries how its demonstrations were timed (the labels of the video)'
# Found by running the session against a simulated camera (Checks/linux/session-sim.sh, 2026-11-27): the camera is not
# free for the next file inside its own "finished" callback, so one place asks it and waits when it is busy; a file
# that ended before its movement began is said, never waited for; the rest ran out before the camera confirmed → the
# file is the exercise's all the same. The UI checks run the compiler as far as SIL (definite initialisation).
assert rec.count('camera.beginRecording(') == 1 and 'if camera.recording || camera.preparing {\n            pendingFile = id\n            return' in rec and \
    rec.count('beginPendingFile()') == 3, 'a file is asked for in one place, only when the camera is free, else at the next tick or frame'
assert 'if let segment = armedSegment, recorder.current != segment {' in arming and 'if let pre = preRolled, recorder.current != pre {' in pre and \
    "(recorder.isRecording || recorder.segments[id]?.stage == .starting)" in rec, \
    'a file that ended before its movement began is said (Try again / Go on without filming), not waited for'
for name in ['ui-typecheck.sh', 'exercise-ui-typecheck.sh', 'touch-ui-typecheck.sh', 'recorded-ui-typecheck.sh']:
    script = (root/'Checks/linux'/name).read_text()
    assert 'swiftc -emit-sil -wmo -Onone -o /dev/null' in script and 'swiftc -typecheck' not in script, f'{name}: compiled as far as SIL, not only type-checked'
sim = (root/'Checks/linux/session-sim.sh').read_text()
for name in ['RecordedExerciseSession.swift', 'FollowAlongSession.swift', 'FollowAlong.swift', 'ExerciseRecorder.swift', 'PoseInteraction.swift']:
    assert name in sim, f'the session simulation runs the app\'s own {name}'
sim_camera = (root/'Checks/linux/sim/session_standins.swift').read_text()
def comes_before(text, first, then):
    return first in text and then in text and text.index(first) < text.index(then)
assert comes_before(sim_camera, 'self.onFile?(.started(url, host: now, exact: true))', 'self.preparing = false\n            self.recording = true') and \
    comes_before(sim_camera, 'onFile?(.finished(url, success: true, reachedMax: reachedMax))\n        recording = false\n        preparing = false\n    }', '/// Services/LocalStore.swift') and \
    'guard movieRecording, let i = current' in sim_camera, 'the simulated camera keeps the real one\'s order: the callback, then its flags; a stop only once started'
camera_src = swift('Services/CameraController.swift')
assert comes_before(camera_src, 'self.onFile?(.started(fileURL, host: host, exact: exact))', 'self.preparing = false; self.recording = true') and \
    comes_before(camera_src, 'self.onFile?(.finished(outputFileURL, success: success, reachedMax: reachedMax))', 'self.recording = false;self.preparing = false') and \
    'guard running,!recording,!preparing else { return false }' in camera_src and 'func stopRecording() { if movie.isRecording { movie.stopRecording() } }' in camera_src, \
    'the camera\'s order of callback and flags is the one the simulation copies (change both together)'
assert 'store?.setCaptureActive(true)' in rec and 'store?.setCaptureActive(false)' in rec, 'no analysis while the session keeps the camera'
assert 'InteractionSample(t: now' in rec and 'let now = r.hostTime' in rec, 'the hand control runs on the frames’ own times'
store_src = swift('Services/LocalStore.swift')
assert 'if memory(id) != nil { return id }' in store_src and 'memory.analysisPin = Self.exercisePin()' in store_src, 'registered once, analysis pinned'
assert 'if let pin = m.analysisPin, pin.blocked != nil, !Self.canRun(pin) { return nil }' in queue and \
    'result.estimator != pin.estimatorID' in queue and 'guard m.analysisPin == nil else { return false }' in queue, \
    'a pinned analysis never runs or is kept with another engine'
recd = swift('Features/RecordedExercise/ExerciseRecorder.swift')
assert 'import Foundation' in recd and not re.search(r'import (SwiftUI|UIKit|AVFoundation)', recd), 'the recorder is pure'

# Readable colour pairs, and colour by function (2026-11-29). Checks/contrast-check.py measures the roles — contrast,
# and how far apart the three functions' pigments and the far view's phases stay under simulated protanopia,
# deuteranopia and tritanopia; here, the source must not bring back what fails:
#  - the old palette (one sage accent, blush, gold): gone from every file;
#  - a raw system colour carrying a meaning (red beside green is the pair a red-green colour-blind person cannot tell
#    apart): the roles uxCautionText / uxCautionMark / uxAlertText / the phases say it instead;
#  - text in a function's pigment on that function's soft fill (below 4.5:1 in dark mode): it uses uxOn…Soft;
#  - the system's prominent style on a pigment or on ink, and a white label on a pigment (both about 3:1 in dark
#    mode, where the pigments are light): the fill's own label colour, uxOnAccent.
AREAS = ('Exercise', 'Checks', 'Records')
OLD_PALETTE = re.compile(r'\b(mgSage|mgSageSoft|mgBlush|mgBlushSoft|mgGold|uxAccentText|uxAccentFill|uxAccentFillPressed|uxSoftAccent|uxOnSoftAccent)\b')
RAW_COLOUR = re.compile(r'Color\.(red|orange|green|yellow|pink|purple)\b|(?:foregroundStyle|fill|tint|stroke|background)\(\.(red|orange|green|yellow|pink|purple)\b'
                        r'|(?:return|\?|:) \.(red|orange)\b')
for f in files:
    t = uncommented(f.read_text())
    assert not OLD_PALETTE.search(t), f'{f.name}: {OLD_PALETTE.search(t).group(0)} is the palette of before; use the function\'s pigment (UXArea) or a semantic role'
    assert not RAW_COLOUR.search(t), f'{f.name}: {RAW_COLOUR.search(t).group(0)!r} — a raw system colour; use a role of App/UX/UXTokens.swift'
    lines = t.split('\n')
    for i, line in enumerate(lines):
        near = '\n'.join(lines[max(0, i - 2):i + 3])
        for a in AREAS:
            if f'ux{a}Soft' in line and re.search(r'foregroundStyle\((?:Color)?\.ux' + a + r'\)', near) and 'Circle()' not in near \
                    and 'Image(systemName' not in near:
                raise AssertionError(f'{f.name}:{i + 1}: text on ux{a}Soft uses uxOn{a}Soft, not ux{a}')
        if re.search(r'\? (?:Color)?\.white\b(?!\.opacity)', line) and re.search(r'\? (?:Color)?\.ux(?:Exercise|Checks|Records) :|\? area\.fill :', near):
            raise AssertionError(f'{f.name}:{i + 1}: a label on a pigment is uxOnAccent, not white (about 3:1 in dark mode)')
    assert not re.search(r'\.borderedProminent\)\s*\.tint\(Color\.(ux(Exercise|Checks|Records)|mgInk)\)', t), \
        f'{f.name}: a pigment or ink filled button uses .uxFilled / .uxFilled(.ink), whose label colour suits the fill'
ux_tokens = swift('App/UX/UXTokens.swift')
assert 'lightHigh:' in ux_tokens and 'accessibilityContrast == .high' in swift('App/Theme.swift'), 'the roles follow Increase Contrast'
assert 'pressedFill' in swift('App/UX/PrimaryActionButton.swift') and '.opacity(pressed' not in swift('App/UX/PrimaryActionButton.swift'), \
    'a pressed filled button deepens its fill rather than dimming its label'
contrast = subprocess.run([sys.executable, str(root / 'Checks/contrast-check.py')], capture_output=True, text=True)
assert contrast.returncode == 0, contrast.stdout + contrast.stderr
# UX roadmap, projects 2 and 3 — continuous navigation and one exercise screen.
root_src = swift('Features/Dashboard/RootView.swift')
root_struct = uncommented(root_src[root_src.index('struct RootView: View {'):root_src.index('struct ProfileNeededView: View {')])
assert 'Task.sleep' not in root_struct and 'nanoseconds' not in root_struct and 'asyncAfter' not in root_struct, \
    'no guessed delay at the root: the import shows the pill, the panel opens on a tap'
assert root_struct.count('.sheet(item:') == 1 and '.sheet(isPresented:' not in root_struct and 'onDismiss: { presentation.sheetDismissed() }' in root_struct, \
    'one root sheet at a time, through the coordinator; the chained Photos waits for the real dismissal'
imp = root_struct[root_struct.index('.onChange(of:selectedVideos)'):root_struct.index('.fullScreenCover(item: $exerciseWorkspace.followAlong)')]
assert 'importer.start(items, store: store)' in imp and 'present(' not in imp, 'after Photos: the import starts, no sheet is put over the picker'
covers = [f.name for f in files if 'FollowAlongCover(plan:' in uncommented(f.read_text())]
assert covers == ['RootView.swift'], f'Follow Along is presented by the scene only, above the language boundary: {covers}'
assert root_struct.index('@StateObject private var exerciseWorkspace') < root_struct.index('.id(language)'), 'the Exercise workspace lives above the language boundary'
coord = swift('App/UX/PresentationCoordinator.swift')
assert 'guard idle else { return false }' in coord and 'if was == .importTips, chained == .photosAfterTips, idle { photos = true }' in coord, \
    'a second request is refused, and the chain runs only after the tips have gone'
landing = swift('Features/Exercise/ExerciseLandingAction.swift')
assert re.search(r'^import Foundation$', landing, re.M) and not re.search(r'import (SwiftUI|UIKit)', landing), 'the landing choice is pure'
views_list = swift('Features/Exercise/ExerciseViews.swift')
library_page = views_list[views_list.index('private var libraryList: some View {'):views_list.index('// MARK: My plans and routines')]
assert 'PlanWeekCard(' not in library_page and 'todayCard' not in library_page and 'PrimaryActionButton(' not in library_page and \
    'libraryList.searchable(text: $workspace.query' in views_list, \
    'no promotion (the plan, a routine) while browsing, searching or filtering: the library promotes nothing'
for name in ['Features/Exercise/ExerciseStagePresentation.swift', 'Features/Exercise/ExerciseStageMapper.swift',
             'Features/Exercise/FollowAlongPlan.swift', 'Features/Exercise/ExerciseWorkspaceState.swift',
             'Features/RecordedExercise/RecordedExerciseHelpers.swift', 'Features/Checks/CheckResultStatus.swift',
             'Features/Exercise/ExerciseStamps.swift', 'Models/CaptureLens.swift', 'Features/Exercise/ExercisePlans.swift',
             'ExerciseAnalysis/ExerciseMeasureCatalog.swift', 'ExerciseAnalysis/ExerciseKinematics.swift',
             'ExerciseAnalysis/ExerciseMovementAnalysis.swift', 'ExerciseAnalysis/ExerciseTrends.swift',
             'Services/ExerciseAnalysisPipeline.swift']:
    assert not re.search(r'import (SwiftUI|UIKit|AVFoundation|WebKit)', swift(name)), f'{name}: Foundation only, checked on Linux'
mapper = swift('Features/Exercise/ExerciseStageMapper.swift')
assert 'guard next != presentation else { return false }' in mapper and 'Timer' not in mapper and 'Task' not in mapper, \
    'the projection is published only when it changes, with no queue or timer of its own'
assert 'p.actions = FollowAlongButton.buttons(for: state, continuous: engine.continuous).map' in mapper and 'token: .follow(b.command, shown: state, revision: engine.stateRevision)' in mapper, \
    'every Follow Along action carries the state and the revision it was shown for'
assert 'default: guard revision == stateRevision else { return nil }' in swift('Features/Exercise/FollowAlong.swift'), \
    'a press from an earlier visit to the same state does nothing; Pause and End always apply'
fa_session = swift('Features/Exercise/FollowAlongSession.swift')
assert fa_session.count('project()') >= 7 and 'screen.update(ExerciseStage.follow(' in fa_session, 'the session projects after each of its updates'
viewer_src = swift('Features/Exercise/ExerciseViewer.swift')
assert 'window.__mw.ack && window.__mw.ack(' in viewer_src and 'gen == generation' in viewer_src and 'exercise == requested' in viewer_src, \
    'the figure is shown as ready only on the page\'s answer to the latest request'
assert 'function answerAck()' in page and 'window.webkit.messageHandlers.mwReady.postMessage({ gen, exercise })' in page, 'the page answers after a drawn frame'
rec_session = swift('Features/RecordedExercise/RecordedExerciseSession.swift')
stall = rec_session[rec_session.index('private func cameraStalled()'):]
stall = stall[:stall.index('\n    }\n') + 6]
assert 'follow.command(.pause' in stall and 'resume' not in stall and 'FreshSampleWatchdog(grace: Self.frameGap' in rec_session, \
    'no frames at all: a moving exercise pauses and says why; nothing resumes by itself'
practice = rec_session[rec_session.index('case "practice.right":'):rec_session.index('case "inplace":')]
assert 'follow.command' not in practice and 'stage =' not in practice and 'arm(' not in practice, 'the practice choices navigate nothing'
assert 'recordingStatus(cameraRunning: cameraRunning, closed: closed, recordingSince: recordingSince' in rec_session, \
    'REC only from the camera-confirmed start; saving, saved, failed from the files'
rec_views = swift('Features/RecordedExercise/RecordedExerciseViews.swift')
assert 'session.recordingSince' not in rec_views and '.trim(from: 0, to: session.interaction.progress)' in rec_views, \
    'the screens show the projection\'s recording state; the ring is the dwell measured on the frames\' times'
assert 'interaction = PoseInteraction(profile: HandControlPreferences.profile())' in rec_session and \
    'record.interaction = InteractionProfileSnapshot(' in rec_session, 'the person\'s hand and hold time, and the profile used kept in the record'
# The far view (2026-11-27): the camera's own frames on a display layer, shown before (and apart from) the pose
# pipeline, only while setting up; the setup's correction shown large and said aloud at a limited rate.
cam_ctl = swift('Services/CameraController.swift')
cap = cam_ctl[cam_ctl.index('func captureOutput('):]
assert 0 <= cap.index('showOnFeeds(sampleBuffer)') < cap.index('live.process'), 'the picture is shown before the pose model sees the frame, never after it'
assert cap.index('if poseBusy {') < cap.index('poseQueue.async') < cap.index('live.process') < cap.index('self.poseBusy = false'), \
    'the pose model runs on its own queue, one frame at a time: the camera queue and the picture never wait for it'
feeds = cam_ctl[cam_ctl.index('private func showOnFeeds('):]
feeds = feeds[:feeds.index('\n    }\n') + 6]
assert 'isReadyForMoreMediaData' in feeds and 'kCMSampleAttachmentKey_DisplayImmediately' in feeds and 'DispatchQueue.main' not in feeds, \
    'a frame the display layer cannot take is dropped on screen only: the recording and the pose decisions still get it'
assert 'var wantsPicture = false' in swift('Live/LivePipeline.swift'), 'no picture made from the pose frames unless a screen asks'
for name in ['Features/Unattended/UnattendedSession.swift', 'Features/RecordedExercise/RecordedExerciseSession.swift']:
    src = swift(name)
    assert 'live.wantsPicture = false' in src and 'r.picture' not in src, f'{name}: the live picture is the camera feed, not the pose frames'
un_views = swift('Features/Unattended/UnattendedViews.swift')
assert un_views.count('LivePictureView(') == 1 and re.search(r'if session\.showsPicture \{\s+LivePictureView\(', un_views), \
    'the unattended picture only while setting up (no mirror while testing)'
assert 'UnattendedAdviceBanner(report: session.setup.report' in un_views, 'the unattended setup advice is a large banner'
un_session = swift('Features/Unattended/UnattendedSession.swift')
assert 'SetupAdviceSpeech(gap: 5, repeatAfter: 15, maxTimes: 3)' in un_session and '!voice.speaking,' in un_session and \
    'adviceSpeech.shouldSay(issue.advice, minor: issue.severity < 2' in un_session and 'adviceSpeech.reset()' in un_session, \
    'unattended setup advice: never over another voice, not again too soon, three times at most per station, a minor one once'
advice = rec_session[rec_session.index('private func updateSetupAdvice('):rec_session.index('private static var stalledText')]
assert 'adviceSpeech.shouldSay(advice, minor: minor, now: now)' in advice and 'follow.announce(' in advice and 'voice.say' not in advice \
    and 'SetupAdviceSpeech(gap: 4, repeatAfter: 12, maxTimes: 3)' in rec_session, \
    'recorded setup advice said through Follow Along\'s one voice (VoiceOver instead when it runs), not to nag'
helpers_src = swift('Features/RecordedExercise/RecordedExerciseHelpers.swift')
assert 'guard said < (minor ? 1 : maxTimes), now - lastAt >= gap else { return false }' in helpers_src, 'a minor correction said once, any at most maxTimes'
# Upper-body exercises (2026-11-27): seated neck and upper-body exercises need only the upper body in the picture; the
# phone may lean and nothing is said about a tilt; the legs and feet are never asked for.
adv = swift('Live/SetupAdvisor.swift')
assert re.search(r'^import Foundation$', adv, re.M) and not re.search(r'import (CoreMotion|QuartzCore|SwiftUI|UIKit|AVFoundation|Vision|CoreML)', adv), \
    'the setup advice is Foundation only (checked on Linux)'
upper = adv[adv.index('} else if i.need == .upperBody {'):adv.index('} else {\n                let muchTooClose')]
assert 'feetCut' not in upper and 'Put the phone lower' not in upper, 'upper body: nothing about the feet'
assert 'if i.need != .upperBody {\n                    if abs(tilt.roll) > 7' in adv, 'upper body: no tilt or lean advice'
assert 'position == .seated && (area == .neck || area == .upperBody) ? .upperBody : .wholeBody' in swift('Features/Exercise/ExerciseLibrary.swift'), \
    'only seated neck and upper-body exercises are upper-body framing'
assert "need: framing == .upperBody ? .upperBody : .wholeBody" in rec_session and 'framing = ExerciseFraming.of(follow.exercises)' in rec_session, \
    'the recorded exercise asks the setup check for what its exercises need'
assert 'p.setup = stage == .setup ? setupAdvice : nil' in mapper, 'the setup advice only in the setup stage'
for name in ['Features/RecordedExercise/RecordedExerciseViews.swift', 'Features/Exercise/FollowAlongTV.swift']:
    assert 'ExerciseFarWords(' in swift(name) and 'ExercisePhaseBand(' in swift(name), f'{name}: the far view (phase band, big words)'
assert 'LivePictureView(camera:' in rec_views and 'ZoneChoicesView(' in rec_views, 'the recorded setup: the full camera picture and the two edge pads'
# The camera's side and lens (2026-11-27): each side's widest picture at the usual size; the front camera only when
# the person films themselves with no TV, chosen once per session; files and frames never mirrored; no Center Stage.
lens_src = swift('Models/CaptureLens.swift')
assert 'selfFilming && !tvConnected ? .front : .back' in lens_src and '$0.width == width && $0.height == height' in lens_src, \
    'the front camera only for filming yourself without a TV; the picture stays 1280 x 720'
assert 'AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera]' in cam_ctl and \
    'CameraLensChooser.choose(described, facing: facing, fps: fps)' in cam_ctl and 'AVCaptureDevice.default(.builtInWideAngleCamera' not in cam_ctl, \
    'every camera takes the widest physical lens on its side (no virtual multi-camera that switches by itself)'
assert 'c.automaticallyAdjustsVideoMirroring = false' in cam_ctl and 'c.isVideoMirrored = false' in cam_ctl and \
    'AVCaptureDevice.isCenterStageEnabled = false' in cam_ctl, 'front-camera files and pose frames as the camera sees; no picture that pans by itself'
for name in ['Features/RecordedExercise/RecordedExerciseSession.swift', 'Features/Unattended/UnattendedSession.swift']:
    src = swift(name)
    assert src.count('camera.facing = ') == 1 and 'camera.facing = CameraLensChooser.facing(selfFilming: true' in src, \
        f'{name}: the side chosen once, when the session starts'
for name in ['Features/Checks/TestRunView.swift', 'Features/Recording/RecordView.swift']:
    assert 'camera.facing' not in swift(name), f'{name}: a helper at the phone: the back camera'
assert 'lens: camera.lens' in swift('Features/Checks/TestRunView.swift') and 'memory.lens = lens' in swift('Services/LocalStore.swift'), \
    'the lens is kept with each recording'
# The exercise records as a stamp card: only the person stamps, from what they ticked; tiles show only what played;
# no streaks or goals; nothing personal on the TV's results board.
stamps = swift('Features/Exercise/ExerciseStamps.swift')
rec_views_ex = swift('Features/Exercise/ExerciseRecordsViews.swift')
assert 'init(_ engine: FollowAlongEngine)' in stamps and 'engine.outcomes.filter(\\.finished).count' in stamps, 'the tiles come from what played'
for name, src in [('ExerciseStamps.swift', stamps), ('ExerciseRecordsViews.swift', rec_views_ex)]:
    assert not re.search(r'(var|let|func) \w*(streak|Streak|consecutive|Consecutive|goal|Goal)', src), f'{name}: no streak or goal is computed'
    assert not re.search(r'tr\("[^"]*\b(streak|reps?|repetitions?)\b', src, re.I), f'{name}: no streak or repetition is claimed'
board = rec_views_ex[rec_views_ex.index('struct ExerciseResultsBoard'):]
assert 'title' not in board.replace('results.title', '') .replace('Title', ''), "the TV's results board: no routine title"
fa_tv_src = swift('Features/Exercise/FollowAlongTV.swift')
tv_part = fa_tv_src[fa_tv_src.index('struct TVFollowAlongView'):fa_tv_src.index('struct FollowAlongRemoteView')]
assert 'session.title' not in tv_part and 'ExerciseResultsBoard(results: ExerciseResults(session.engine), reading: .tv)' in tv_part, \
    'the TV ends on the results board, with nothing personal (the routine title stays on the phone)'
# The control deck and the figure after a move between screens (2026-11-27).
stage_views = swift('Features/Exercise/ExerciseStageViews.swift')
assert 'case .handheld: return min(104, max(68, screenHeight * 0.11))' in stage_views and \
    'ExerciseActionButtons(actions: p.actions, reading: .handheld, height: deck)' in swift('Features/Exercise/FollowAlongViews.swift'), \
    'the phone\'s buttons are sized from the screen (about a tenth of its height for the primary)'
assert "if actions.contains(where: { $0.zone != nil })" in stage_views, 'hand choices keep their left-to-right order'
viewer_page = (root/'MoveWell/Features/Exercise/Library/exercise-library.html').read_text()
assert 'function draw() {\n  resize();' in viewer_page and 'relayout, isDrawing' in viewer_page, \
    'the page never draws into a canvas of another shape than its box (no stretched figure after the TV)'
assert 'override func layoutSubviews()' in viewer_src and 'ExerciseViewer.shared.relayout(self)' in viewer_src, \
    'the app asks the page to measure again when the figure\'s screen changes size'
# Follow Along's live picture (2026-11-27, "Show me", on by default): the front camera beside the figure on the phone's
# own screen, the skeleton from the live pose; nothing recorded, stored, compared or scored; off as the TV's remote and
# at the summary; the privacy texts say so.
mirror_src = swift('Features/ExerciseMirror/ExerciseMirror.swift') + swift('Features/ExerciseMirror/ExerciseMirrorView.swift')
assert not re.search(r'beginRecording|LocalStore|saveRecording|registerRecording|FileManager|\.write\(|UserDefaults|analy[sz]e\(', mirror_src), \
    'the live picture records, stores and analyses nothing'
assert 'camera.facing = .front' in mirror_src and 'live.wantsPicture = false' in mirror_src and 'camera.listensForBeep = false' in mirror_src, \
    'the front camera, no picture copies, no microphone'
fa_views = swift('Features/Exercise/FollowAlongViews.swift')
assert 'private var mirrorWanted: Bool { showMe && !onTV && !screen.presentation.isFinal }' in fa_views and 'mirror.stop()' in fa_views, \
    'the live picture only on the phone\'s own screen during the session'
for doc in [' '.join((root/'PRIVACY_POLICY.md').read_text().split()), ' '.join((root/'docs/privacy.html').read_text().split())]:
    assert 'nothing is recorded, stored, compared, scored or sent' in doc and 'Show me beside the figure' in doc, 'the privacy texts describe the live picture'
    assert 'your weekly plans' in doc and 'from the start countdown before it' in doc and 'A video in which no exercise began is deleted at once' in doc and \
        'experimental video estimates, compared with no norm, not scored and not added to the report for the doctor' in doc, \
        'the privacy texts describe the weekly plans, what the recorded exercise films and what it estimates'
    assert 'The videos of the tests have no sound track' in doc and 'nothing that was said or heard is recorded' in doc and \
        'they are not based on the camera\'s picture' in doc and 'the weekly plan it' in doc, \
        'the privacy texts say the test videos have no sound, what is kept of the cues, that the coach does not watch, and the plan kept with a video'
# Weekly plans (2026-11-27): sample plans are lists of library IDs, the same for everyone; a session counts only when
# the person stamps it; no streak, goal or target; Foundation only; nothing read from the album or the checks (the
# Exercise module's own rule above covers PlanViews and ExercisePlans).
plans_src = swift('Features/Exercise/ExercisePlans.swift')
plan_views = swift('Features/Exercise/PlanViews.swift')
for name, src in [('ExercisePlans.swift', plans_src), ('PlanViews.swift', plan_views)]:
    assert not re.search(r'(var|let|func) \w*(streak|Streak|consecutive|Consecutive|goal|Goal|target|Target)', src), f'{name}: no streak, goal or target'
    assert not re.search(r'tr\("[^"]*\b(streak|reps?|repetitions?|missed|behind)\b', src, re.I), f'{name}: no streak, repetition or missed session is claimed'
assert 'static let key = "exercise.plans"' in plans_src and 'unreadableKey' in plans_src and 'keyframes' not in plans_src, \
    'plans: IDs only, on this device, an unreadable document kept aside'
assert ex_all.count('plans?.markDone(') == 1 and 'if let ref = plan.planSession { plans?.markDone(ref) }' in fa_views and \
    'notes.markDone(did.sorted().map { session.exercises[$0].id })\n                        marked = true\n                        onStamped()' in fa_views, \
    'a plan\'s session counts for its week only when the person stamps the day'
assert 'tr("Put together from the library by body area, the same for everyone: not chosen for you, and not a prescription.' in plan_views and \
    'tr("A sample plan: the same for everyone, not chosen for you and not a prescription.")' in plan_views, 'the sample plans say what they are'
assert 'guard var p = plans.plan(planID), !p.sample else { return }' in plan_views and 'p.sample = false' in plans_src, 'a sample plan is never changed'
assert '.sheet(isPresented: $plansOpen, onDismiss: {' in views and 'follow: { plan in pendingPlan = plan; plansOpen = false }' in views, \
    'a session chosen in the plans opens its setup only after the sheet has gone'
# The exercise measures (2026-11-27): only for the recorded exercise's own videos, from the 3D track and the session's
# labels; Foundation only; experimental and said to be; never scored, compared with a norm or put in the doctor's report.
catalog = swift('ExerciseAnalysis/ExerciseMeasureCatalog.swift')
analysis_src = swift('ExerciseAnalysis/ExerciseMovementAnalysis.swift')
for name in ['ExerciseAnalysis/ExerciseMeasureCatalog.swift', 'ExerciseAnalysis/ExerciseKinematics.swift',
             'ExerciseAnalysis/ExerciseMovementAnalysis.swift', 'ExerciseAnalysis/ExerciseTrends.swift']:
    code = uncommented(swift(name))
    assert not re.search(r'\b(Standards|CheckKind|CheckRecord|Scoring|cutoff|percentile\w*Norm|LocalStore)\b', code), f'{name}: no norm, no score, no album'
library_ids = set(json.loads((root/'MoveWell/Features/Exercise/Library/motions.json').read_text())['exercises'][i]['id']
                  for i in range(len(json.loads((root/'MoveWell/Features/Exercise/Library/motions.json').read_text())['exercises'])))
assert set(re.findall(r'"(deskbreak_[a-z_]+)": \[', catalog)) == library_ids, 'every exercise of the library has its measures, and no other'
assert set(re.findall(r'"(deskbreak_[a-z_]+)"', plans_src)) <= library_ids, 'the sample plans name exercises of the library only'
for name in ['Features/Checks/ClinicianReport.swift', 'Services/Exports.swift', 'Features/Checks/CheckSummary.swift']:
    assert 'exerciseMeasures' not in swift(name) and 'ExerciseMeasure' not in swift(name), f'{name}: the exercise measures are not in the report for the doctor'
store_checks = swift('Services/LocalStore+Checks.swift')
assert 'guard let m = memory(id), let link = m.exercise, m.poseStorage != nil else { return }' in store_checks, \
    'measures only for videos the recorded exercise filmed'
panel = swift('Features/ExerciseReview/ExerciseMovementPanel.swift')
trends_view = swift('Features/ExerciseReview/ExerciseTrendsView.swift')
assert 'not checked against a clinical measurement' in panel and 'not checked against a clinical measurement' in trends_view and \
    'tr("Video estimate")' in panel, 'the measures say they are experimental video estimates'
assert 'if let m = s.summary.measures.first(where: { $0.kind == kind }), m.clear' in swift('ExerciseAnalysis/ExerciseTrends.swift') and \
    'max(kind.floor, clearFactor * (jitter ?? 0))' in analysis_src, 'a movement within the tracking\'s jitter is not drawn as a number'
assert 'if let link = m.exercise {\n                ExerciseMovementPanel(' in swift('Features/Results/MemoryDetailView.swift'), \
    'the review shows a recorded exercise\'s labels and measures'
assert 'openTrends: { presentation.present(.exerciseTrends) }' in root_view and 'if recordedOffered {' in views and \
    'ExerciseTrendsScreen' not in ex_all, 'the trends are the scene\'s screen on the album; the Exercise tab only asks for them'
# The language, one tap away on every tab (2026-11-27): the same choice as Settings › Language.
lang_button = swift('App/UX/LanguageMenuButton.swift')
assert 'AppLanguage.set($0)' in lang_button and '@AppStorage(AppLanguage.storageKey)' in lang_button, 'the globe is the Settings choice'
assert root_view.count('LanguageMenuButton()') >= 3 and 'LanguageMenuButton()' in views and \
    'LanguageMenuButton()' in swift('Features/Dashboard/RecordsTab.swift'), 'the language button on every tab'
# ---- 2026-11-28: the neurological tests report what they measured; what the camera did not see is not reported;
# ---- an exercise video's review; the album's arrangement; the coach.
# A neurological test's headline, panel and list by date say what was measured and never grade it.
neuro_tl = swift('Features/Checks/NeuroTimeline.swift')
neuro_tracks = swift('Assessment/NeuroTracks.swift')
check_panel = swift('Features/CheckReview/CheckMovementPanel.swift')
neuro_view = swift('Features/CheckReview/NeuroTimelineView.swift')
catalog_src = swift('Features/Checks/CheckCatalog.swift')
assert "case .frail, .sarcF, .falls, .tremor, .armDrift, .handMoves, .footMoves: return nil" in catalog_src and \
    catalog_src.index('static func videoValue') < catalog_src.index('case .armDrift:\n            // The touches of each arm') and \
    'return tr("≈ %@", handPair(touches("right"), touches("left")))' in catalog_src, \
    'a neurological test has no standard value; its headline is the video\'s count, marked ≈ (videoValue), never value()'
for name, src in [('NeuroTimeline.swift', neuro_tl), ('CheckMovementPanel.swift', check_panel), ('NeuroTimelineView.swift', neuro_view),
                  ('NeuroTracks.swift', uncommented(neuro_tracks))]:
    words = ' '.join(re.findall(r'tr\("((?:[^"\\]|\\.)*)"', src)).lower()
    for bad in ['abnormal', 'impaired', 'poor', 'excellent', 'better', 'worse', 'improv', 'declin', 'score:', 'grade ', 'ataxi', 'dysmetri', 'tremor grade', 'cut-off met']:
        assert bad not in words, f'{name}: a neurological result is described, not graded ("{bad}")'
    assert not re.search(r'\b(Standards|Scoring|cutoff|percentile\w*Norm|risk)\b', uncommented(src)), f'{name}: no norm, no score'
assert 'no normal values' in check_panel and 'not scored' in check_panel and 'described, not graded' in check_panel and \
    'there are no normal values here' in neuro_view and 'Sudden weakness' in neuro_view, \
    'the test card and the list by date say what they are: estimates, recorded, not scored, with the emergency line'
for name in ['Features/Checks/ClinicianReport.swift', 'Services/Exports.swift']:
    assert 'NeuroExtras' not in swift(name) and '.neuro?' not in swift(name) and 'NeuroTimeline' not in swift(name), \
        f'{name}: the measures added to the review are not in the report or the exports (unreviewed there)'
assert 'if s.is3D {' in neuro_tracks and 'BM.percentile(a, 2)' in neuro_tracks and 'BM.percentile(a, 98)' in neuro_tracks, \
    'the elbow\'s range only from a 3D track, by percentiles'
assert 'out.neuro = NeuroTracks.extras(s, segments: segments)' in swift('Services/AssessmentPipeline.swift') and \
    "for r in checks where r.kind == .armDrift && r.video != nil && r.video?.neuro == nil && !neuroBackfilled.contains(r.id)" in swift('Services/LocalStore+Checks.swift'), \
    'the extra measures are made with the estimate, and for earlier recordings once'
mdv = swift('Features/Results/MemoryDetailView.swift')
assert 'CheckMovementCard(record: check, memory: m' in mdv and 'Text(CheckCatalog.value(r) ?? CheckCatalog.videoValue(r) ?? tr("Result"))' in mdv, \
    'a test\'s video shows what the test measured, not only "Result"'
# The recording has no sound; what was said is kept as times and shown as labels.
camera_src = swift('Services/CameraController.swift')
assert 'movie.connection(with: .audio)?.isEnabled = false' in camera_src, 'recordings have no sound'
run_src = swift('Features/Checks/TestRunView.swift')
assert run_src.count('markCue(') == 4 and 'if !cues.isEmpty { conditions.cues = cues }' in run_src and \
    'conditions.segments = nil; conditions.cues = nil' in run_src and 'self.cues.append(CheckCue(t: s, kind: "go", part: i))' in swift('Features/Unattended/UnattendedSession.swift'), \
    'each instruction, start cue and end of a test\'s parts is kept by its time in the video'
assert 'The recording has no sound' in check_panel, 'the labels say they are what the app said, not something recorded'
# What the camera did not see is not reported; the 3D figure is drawn seated and says so.
coverage_src = swift('Motor/BodyCoverage.swift')
assert 'static let seenShare = 0.25' in coverage_src and 'var legsSeen: Bool { frames == 0 || legs >= BodyCoverage.seenShare }' in coverage_src, \
    'legs count as filmed from a quarter of the frames; unknown hides nothing'
pipeline_src = swift('Services/AnalysisPipeline.swift')
assert 'return d.reporting(seen: hmr.yoloTrack().map(BodyCoverage.of(track:)))' in pipeline_src and \
    'MotorDigestBuilder.make(track: raw, aspect: aspect)?.reporting(seen: BodyCoverage.of(track: raw))' in pipeline_src and \
    'static let currentVersion = 4' in swift('Motor/MotorDigest.swift'), \
    'every review digest says what the camera saw (YOLO\'s keypoints, not the 3D model) and reports nothing about legs it did not see'
param_src = swift('Features/Review/ParameterTimeline.swift')
assert "allCases.filter { (!$0.needs3D || g?.is3D == true) && (!$0.legsOnly || g?.seen?.legsSeen != false) }" in param_src and \
    'case .legs, .knees, .hips, .footLift, .legPattern, .sync: return true' in param_src, 'no track about legs that were not filmed'
assert 'if row == .elbows || row == .knees || row == .hips {\n                    smoothed.values = ParamLayout.smooth(s.values, max(1, Int((0.3 / g.bin).rounded())))' in param_src, \
    'joint angles are not flattened by a one-second mean'
pose3d = swift('InstantHMR/Pose3DModel.swift')
assert 'let unseen = raw.yoloTrack().map { !BodyCoverage.of(track: $0).legsSeen } ?? false' in pose3d and 'raw.seatedForDisplay()' in pose3d and \
    'if model.legsNotSeen {' in swift('Features/Pose/Pose3DPanel.swift') and 'are not measured' in swift('Features/Pose/Pose3DPanel.swift'), \
    'legs that were not filmed: the 3D figure is drawn seated, and says its legs are not the person\'s'
seated_users = [f for f in files if 'seatedForDisplay' in f.read_text() and f.name not in ('HMRSeated.swift', 'Pose3DModel.swift')]
assert not seated_users, f'the seated legs are for drawing only: {[f.name for f in seated_users]}'
# A recorded exercise's video: its own review only.
assert 'if m.exercise == nil { generalPanels(m, analysing: analysing, timelineEvents: timelineEvents) }' in mdv and \
    mdv.count('Picker(tr("View"), selection: $tab)') == 1 and mdv.index('private func generalPanels') < mdv.index('Picker(tr("View"), selection: $tab)'), \
    'no kinematics, 3D or summary under a recorded exercise\'s video'
# The album's arrangement: nothing is dropped; the plan travels with the video.
groups_src = swift('Features/Album/RecordingGroups.swift')
assert 'case date, plan, exercise' in groups_src and 'case .noPlan: return 1' in groups_src and \
    'return ExerciseLink(sessionID: id, attemptID: attempts[a].id, segmentID: segmentID, exerciseID: attempts[a].exerciseID, plan: plan)' in swift('Models/ExerciseRecord.swift') and \
    'record.plan = plan.planSession.map { PlanOrigin(planID: $0.planID, session: $0.session, planName: plan.planName ?? plan.title) }' in rec and \
    'RecordingGroups.arrange(items, by: RecordingArrangement(rawValue: arrangement) ?? .date, byDay: grouping == "Days")' in root_view, \
    'recordings are arranged by date, plan or exercise; a video of a plan\'s session carries the plan'
# The coach: words for every exercise; the same for everyone; never judging, counting or pushing; the person can turn it off.
coach_src = swift('Features/Exercise/ExerciseCoach.swift')
assert set(re.findall(r'"(deskbreak_[a-z_]+)": \.', coach_src)) == library_ids, 'the coach has words for every exercise of the library, and no other'
coach_words = ' '.join(re.findall(r'tr\("((?:[^"\\]|\\.)*)"', coach_src)).lower()
for bad in ['well done', 'good job', 'great', 'perfect', 'wrong', 'harder', 'push through', 'no pain', ' reps', 'repetition', 'faster', 'as far as you can', 'you should feel pain']:
    assert bad not in coach_words, f'the coach never says "{bad}"'
assert 'static var enabled: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }' in coach_src and \
    '@AppStorage(ExerciseCoach.settingKey) private var coach = true' in fa_views and 'the app does not watch or correct your movement' in fa_views, \
    'coaching is a setting the person can turn off, and says it does not watch them'
assert 'static let coachTips = 3' in fa and 'static let coachGap = 9.0' in fa and \
    'if k >= 1, k < item.cycles - 1, k > coachDemonstration, into <= 0.4 * item.cycleSeconds, now - lastSaid >= FollowAlong.coachGap {' in fa and \
    'if coaching, coachSaid < FollowAlong.coachTips {' in fa, \
    'the coach speaks at most three times an exercise, at the start of a demonstration, never over the cue before'
for name in ['Features/Exercise/ExerciseCoach.swift']:
    assert not re.search(r'\b(LivePose|PoseInteraction|LiveResult|CheckRecord|Memory)\b', uncommented(swift(name))), 'the coach does not read the camera, the album or the checks'
assert 'guard !text.isEmpty else { continue }' in swift('Features/Exercise/FollowAlongSession.swift'), 'an exercise without words is not announced as silence'
# The simpler pages (2026-11-28): three tabs with Exercise first; the Exercise tab opens on today with one thing to
# start, and the library and the person's plans and routines one level down; Records holds the videos and the trends;
# the Follow Along setup keeps its safety lines and what a recording keeps in the open and "I'm ready" always at the
# bottom; the summary's list is folded; the Checks home leads with the guided checks and folds the rest.
tabs_src = swift('App/UX/RootTabs.swift')
today_src = swift('Features/Exercise/ExerciseToday.swift')
for name, src in [('App/UX/RootTabs.swift', tabs_src), ('Features/Exercise/ExerciseToday.swift', today_src)]:
    assert re.search(r'^import Foundation$', src, re.M) and not re.search(r'import (SwiftUI|UIKit)', src), f'{name}: Foundation only, checked on Linux'
assert 'static let all = [exercise, checks, records]' in tabs_src and 'case "recordings", "progress": return records' in tabs_src and \
    'default: return exercise' in tabs_src, 'three tabs, Exercise first; the two tabs Records replaced open Records; an unknown tag lands on Exercise'
tab_order = [root_struct.index(t) for t in ['.tag("exercise")', '.tag("checks")', '.tag("records")']]
assert root_struct.count('.tabItem {') == 3 and tab_order == sorted(tab_order) and \
    'TabView(selection: Binding(get: { RootTabs.current(tab) }, set: { tab = $0 })) {' in root_struct and \
    '@SceneStorage("rootTab") private var tab = RootTabs.exercise' in root_struct, \
    'three tabs — Exercise, Checks, Records — and a stored tab that no longer exists is mapped, never shown empty'
records_src = swift('Features/Dashboard/RecordsTab.swift')
assert 'MemoriesView(record: record, choose: choose, choosing: choosing)' in records_src and 'ProgressTab()' in records_src and \
    'RecordsSection.current(stored)' in records_src and 'MemoriesView(' not in root_struct and 'ProgressTab()' not in root_struct, \
    'Records holds the videos and the trends, one switch apart'
assert 'case .startPinned(let r):\n            return .routine(r, pinned: true)' in today_src and \
    'case .openLast(let r):\n            return plan.map(inUse) ?? .routine(r, pinned: false)' in today_src and \
    'case .explore(let note):\n            return plan.map(inUse) ?? .choosePlan(note: note)' in today_src and \
    'case .none:\n            return .none' in today_src, \
    'today offers one thing: the pinned routine, the plan in use, the last routine, or the way to a plan'
assert 'Button { plans.use(plan.id); ExerciseLandingMarks.pin(nil) } label: {' in plan_views, 'choosing a plan gives it the top of the Exercise screen'
assert '@Published var page: ExercisePage = .today' in swift('Features/Exercise/ExerciseWorkspaceState.swift'), 'the Exercise tab opens on today'
today_list = views[views.index('private var todayList: some View {'):views.index('// MARK: The library')]
assert today_list.count('todayCard\n') == 1 and 'routineSection' not in today_list and 'filters' not in today_list and \
    'ForEach(ExerciseArea.allCases)' not in today_list and '.searchable(' not in today_list and \
    today_list.count('PrimaryActionButton(') == 1 and views.count('PrimaryActionButton(') == 1 and \
    views.count('.searchable(') == 1 and 'case .today:\n            todayList\n' in views, \
    'today: one card with one action, this week and the rows that lead one level down — no list of exercises, no routines, no search'
plan_card = plan_views[plan_views.index('struct PlanWeekCard: View {'):plan_views.index('    private func playable(')]
assert plan_card.count('PrimaryActionButton(') == 2 and plan_card.index('PrimaryActionButton(title: tr("Start session %lld"') < plan_card.index('} else {\n                    Button(action: browse) {'), \
    'the plan card has one action: the next session, or — with the week stamped — the way to the sessions'
setup = fa_views[fa_views.index('struct FollowAlongSetupView: View {'):fa_views.index('// MARK: - The session')]
setup_body = setup[setup.index('var body: some View {'):setup.index('private var optionsSummary: String {')]
setup_options = setup[setup.index('@ViewBuilder private var options: some View {'):]
fold = setup_body.index('DisclosureGroup(isExpanded: $optionsOpen) {')
assert setup_body.index('line("hand.raised", tr("Stop if you feel chest pain, dizziness, unusual breathlessness or new pain."))') < fold and \
    setup_body.index('if plan.recorded {') < setup_body.index('CameraSideNote(framing: ExerciseFraming.of(plan.exercises))') < fold and \
    'The iPhone on a stand films you during each exercise' in setup_body[:fold] and \
    'Stop if you feel' not in setup_options and 'CameraSideNote(' not in setup_options, \
    'the setup folds the choices only: the safety lines, and what a recording keeps once it is on, stay in the open'
ready = setup_body[setup_body.index('.safeAreaInset(edge: .bottom, spacing: 0) {'):setup_body.index('.navigationTitle(tr("Follow along"))')]
assert 'Button(action: start) {' in ready and 'tr("I\'m ready")' in ready and setup.count('tr("I\'m ready")') == 1 and \
    '.disabled(plan.exercises.isEmpty)' in ready, '"I\'m ready" is always on the screen, at the bottom of the setup'
for control in ['Picker(tr("Pace"), selection: $plan.pace)', 'Toggle(tr("Spoken cues"), isOn: $spoken)', 'Toggle(isOn: $coach) {',
                'Text(tr("Keep going by itself"))', 'Text(tr("Show me beside the figure"))', 'Text(tr("Film me while I follow"))']:
    assert control in setup_options, f'the setup keeps every choice it had, folded: {control}'
summary_view = fa_views[fa_views.index('struct FollowAlongSummaryView: View {'):]
assert 'private var listOpen: Bool { !marked && (editing || did.isEmpty) }' in summary_view and \
    'if listOpen {\n                        VStack(spacing: 10) {' in summary_view and \
    'Button(action: onClose) {\n                    Text(tr("Done"))' in summary_view, \
    'the summary: the exercise-by-exercise list is folded (open when nothing is turned on); after the stamp, one large Done'
home = swift('Features/Checks/ChecksHomeView.swift')
order = [home.index(t) for t in ['groupHeader(tr("Guided checks")', 'ForEach(Array(CheckProgram.allCases.enumerated())', 'Label(tr("Report for the doctor")',
                                 'FoldedGroup(title: tr("Video tests")', 'FoldedGroup(title: tr("Questions and measurements")',
                                 'Button { unattended = true } label: {', 'FoldedGroup(title: tr("Neurological movements")']]
assert order == sorted(order) and home.count('FoldedGroup(title:') == 3 and \
    'ForEach(CheckCatalog.videoTests) { kind in testTile(kind) }' in home and 'ForEach(CheckCatalog.neuroTests) { kind in testTile(kind) }' in home and \
    home.count('questionIcon(.') == 5 and 'NavigationLink { AbilitiesView() } label: {' in home, \
    'the Checks home: the guided checks first; every test, question and measurement still there, folded into groups'
folded = swift('App/UX/FoldedGroup.swift')
assert 'DisclosureGroup(isExpanded: $isOpen) {' in folded and '.frame(minHeight: 56, alignment: .leading)' in folded, \
    'a folded group is a native disclosure (VoiceOver says collapsed or expanded) with a large row'
# ---- 2026-11-28 (later): the album by plan has three levels; the hand and foot movements have their curves.
# By training plan: plan, then exercise, then days or months. Only there, and only when no video would be left out.
assert 'if arrangement == .plan {\n                switch key {\n                case .plan, .noPlan: nests = true\n                case .all, .exercise, .checks, .other: nests = false' in groups_src, \
    'only the arrangement by plan has a level of exercises, and only its groups of exercise videos'
assert 'if byExercise, !sorted.contains(where: { $0.exerciseID == nil }) {' in groups_src and \
    'var out = RecordingGroup(key: key, count: sorted.count, latest: sorted.first?.date ?? .distantPast, buckets: buckets)' in groups_src, \
    'a group is divided by exercise only when every one of its videos has an exercise; its own days or months are always kept'
assert 'out.children = ordered(parts.map { group(.exercise($0.key), $0.value, byExercise: false) })' in groups_src, \
    'the exercises under a plan: ordered like any groups, each with its days or months, and no level below'
arranged = swift('Features/Album/ArrangedRecordings.swift')
assert 'static func isOpen(only: Bool, toggled: Bool) -> Bool { only != toggled }' in groups_src and \
    'let only = group.children.count == 1' in arranged and \
    'DisclosureGroup(isExpanded: Binding(get: { RecordingGroups.isOpen(only: only, toggled: toggled.contains(path)) },' in arranged, \
    'an exercise under a plan is a native disclosure (VoiceOver says collapsed or expanded): a plan\'s only exercise open, the others closed'
assert 'if group.children.isEmpty {\n                days(group.buckets, prominent: heading == nil)' in arranged and \
    'VStack(alignment: .leading, spacing: 10) { days(child.buckets, prominent: false) }' in arranged and \
    'Text(Self.videos(child.count))' in arranged and arranged.count('.frame(minHeight: 44)') >= 1, \
    'a group without exercises shows its days as before; an exercise row says how many videos it holds and is large enough to tap'
# The curve of a repeated movement is the signal the count read, and its dots are the movements counted.
neuro_measures = swift('Assessment/NeuroMeasures.swift')
assert 'cycleTrace(times, x, t0, t1, floor: floor, smoothS: smoothS).stats' in neuro_measures and \
    neuro_measures.count('let pk = alt.indices.filter { alt[$0].1 == 1 }') == 1 and neuro_measures.count('BM.localMaxima(xs, ts,') == 1, \
    'one count: `cycles` is the numbers of `cycleTrace`, not a second copy of the algorithm'
assert 'out.count = pk.count\n        let pt = pk.map { ts[alt[$0].0] }' in neuro_measures and \
    neuro_measures.count('return CycleTrace(stats: out, times: ts, values: xs, peaks: pt)') == 2 and \
    'out.count = 0\n            return CycleTrace(stats: out, times: ts, values: xs)' in neuro_measures, \
    'the trace\'s peaks are the movements counted, wherever the count stops'
assert 'var c = cycles(h.times, x, t0, t1, floor: handFloor(seg.task))' in neuro_measures and \
    'let x = NeuroMeasures.handSignal(h, side == "left" ? 0 : 1, w.task, t0, t1)' in neuro_tracks and 'floor: NeuroMeasures.handFloor(w.task),' in neuro_tracks and \
    'switch footSignal(b, task: seg.task, side: side, t0, t1) {' in neuro_measures and \
    'guard case .signal(let x, let floor, let unit) = NeuroMeasures.footSignal(b, task: w.task, side: side, t0, t1) else { continue }' in neuro_tracks, \
    'the curve and the measure read the same signal with the same floor (hands: handSignal, handFloor; feet: footSignal)'
assert 'let trace = NeuroMeasures.cycleTrace(times, x, t0, t1, floor: floor)' in neuro_tracks and 'marks: trace.peaks, seen: seen)' in neuro_tracks and \
    "let seen = raw.isEmpty ? 0 : Double(raw.filter { !$0.isNaN }.count) / Double(raw.count)" in neuro_tracks, \
    'a repeated movement\'s dots are the trace\'s peaks; "seen" is what was tracked before any gap was filled'
for key in ['finger_gap', 'hand_opening', 'hand_turn', 'toe_height', 'foot_height', 'foot_height_shin']:
    assert f'"{key}"' in neuro_tracks and f'case "{key}": return tr("' in check_panel, f'the curve "{key}" is made and has its title'
assert 'marks: line.key == part.lines.first?.key ? part.marks : [],' in check_panel and \
    '} else if part.task != "drift" {' in check_panel and 'Each dot is one movement counted. Seen by the camera for %@ of this part.' in check_panel and \
    'return CGFloat(min(3.5, max(2, width / Double(count) * 0.4)))' in check_panel, \
    'the dots are drawn on the line they were counted on, explained, and kept apart when there are many'
review_screens = swift('Features/CheckReview/CheckReviewScreens.swift')
assert 'guard kind == .armDrift || kind == .footMoves || kind == .handMoves, !segments.isEmpty else {' in review_screens and \
    'return HandTrack.load(memoryID: id).map { NeuroTracks.tracks(hands: $0.series, segments: segments) } ?? []' in review_screens and \
    'return AssessmentPipeline.series(memoryID: id, aspect: aspect).map { NeuroTracks.tracks($0, segments: segments) } ?? []' in review_screens and \
    'Task.detached(priority: .userInitiated) { () -> [NeuroPartTrack] in' in review_screens, \
    'the card under a test\'s video loads the curves of the arm, hand and foot tests (hands from the hand points), off the main thread'
# ---- 2026-11-29: colour by function, the name MoveYears · 常动, and opening a part of the app by voice.
# Colour by function. Each tab says which function it is, the tab bar's selection follows it, a root sheet takes the
# pigment of what it is about, and Follow Along is Exercise's wherever it was started from.
tokens = swift('App/UX/UXTokens.swift')
assert 'enum UXArea: String, Sendable, CaseIterable {\n    case exercise, checks, records' in tokens and \
    'environment(\\.uxArea, area).tint(area.ink)' in tokens and 'static let defaultValue = UXArea.exercise' in tokens, \
    'three functions; `.uxArea` sets the environment value and the tint together'
for a in AREAS:
    for role in (f'ux{a}', f'ux{a}Pressed', f'ux{a}Soft', f'uxOn{a}Soft'):
        assert re.search(r'static let ' + role + r' = Color\(light: 0x[0-9A-F]{6}, dark: 0x[0-9A-F]{6}, lightHigh: 0x[0-9A-F]{6}, darkHigh: 0x[0-9A-F]{6}\)', tokens), \
            f'{role}: light, dark and both Increase Contrast variants'
root_view = uncommented(root_src)
for area, tag in [('exercise', 'exercise'), ('checks', 'checks'), ('records', 'records')]:
    assert re.search(r'\.uxArea\(\.' + area + r'\)\n\s*\.tabItem \{ Label\(tr\("\w+"\),systemImage:UXArea\.' + area + r'\.symbol\) \}\.tag\("' + tag + '"\)', root_view), \
        f'the {area} tab wears its pigment and its symbol'
assert '.tint(UXArea(tab: tab).ink)\n' in root_view and 'modalContent(modal).uxArea(area(of: modal))' in root_view and \
    'case .profile, .settings: return UXArea(tab: tab)' in root_view and \
    re.search(r'FollowAlongCover\(plan: plan, [^\n]*\n\s*\.uxArea\(\.exercise\)', root_view), \
    'the selected tab, the root sheets and Follow Along take a function\'s pigment'
button = swift('App/UX/PrimaryActionButton.swift')
assert '@Environment(\\.uxArea) private var area' in button and 'role.onFill(area)' in button and 'role.pressedFill(area) : role.fill(area)' in button, \
    'the filled button takes the screen\'s pigment from the environment'
for path in ['App/UX/FoldedGroup.swift', 'App/UX/ReadMoreSection.swift', 'App/UX/ActionSummaryRow.swift', 'App/UX/SymbolChip.swift']:
    assert '@Environment(\\.uxArea)' in swift(path), f'{path} reads the screen\'s function'
chip = swift('App/UX/SymbolChip.swift')
assert 'let a = area ?? screenArea' in chip and '.accessibilityHidden(true)' in chip and '.foregroundStyle(a.ink)' in chip and '.fill(a.soft)' in chip, \
    'a chip is the function\'s symbol on its soft fill, decoration to VoiceOver (the row\'s words say what it is)'
assert 'symbol: UXArea.records.symbol, area: .records, action: openTrends)' in swift('Features/Exercise/ExerciseViews.swift'), \
    'a row that leads to another function wears that function\'s chip'
assert swift('Features/Checks/ProgressTab.swift').count('.buttonStyle(.uxFilled)\n                .uxArea(.checks)') == 1 and \
    '.tint(Color.uxAlertText)' in home and '.tint(Color.uxChecks)' in home, \
    'the report wears Checks\' indigo also on the Records page; when to get help wears the carmine of safety'
for path, area in [('Features/Checks/GetHelpView.swift', 'checks'), ('Features/Checks/ClinicianReport.swift', 'checks'),
                   ('Features/Checks/ResultViews.swift', 'checks'), ('Features/Results/MemoryDetailView.swift', 'records')]:
    assert f'.uxArea(.{area})' in swift(path), f'{path} is a {area} screen wherever it is opened from'
theme = swift('App/Theme.swift')
assert 'design: .serif' not in uncommented(source) and 'withDesign(.serif)' not in uncommented(source), 'titles in the system\'s own face: one face for Latin letters, digits and Chinese'
assert '.uxRowCard(radius: radius)' in theme, 'a card outside a List is the same surface as a row in a List'
contrast_src = (root / 'Checks/contrast-check.py').read_text()
assert 'MACHADO' in contrast_src and "separate([f'ux{a}' for a in AREAS], MODES" in contrast_src and 'CVD_MIN, FULL_MIN = 8.0, 15.0' in contrast_src, \
    'the pigments are measured under simulated colour vision deficiency, not judged by eye'
onboarding = swift('Features/Onboarding/OnboardingView.swift')
assert 'case brand\n    case safety, timing, doctor' in onboarding and 'ForEach(Array(UXArea.allCases.enumerated()), id: \\.element)' in onboarding and \
    'UXSymbolChip(systemImage: area.symbol, area: area)' in onboarding and 'Text(area.title).font(.headline).foregroundStyle(area.ink)' in onboarding, \
    'the first welcome page teaches the three functions: each with its colour, its symbol and its name'
pose_remote = swift('Live/PoseRemote.swift')
assert 'case .primary: return .uxOnAccent' in pose_remote and 'case .danger: return .uxOnPhase' in pose_remote and '.foregroundStyle(label)' in pose_remote, \
    'the big buttons on the dark screens: each label for its fill'
assert 'Color.uxAlarmFill : Color(white: 0.08)' in swift('Features/Unattended/UnattendedViews.swift'), 'the fall alarm\'s screen is not a red a protanope sees as black'

# The name. MoveYears · 常动 wherever a person reads; the working name only where it is what the app IS to the phone
# and to its own files (asserted above: the target, the module, the bundle identifier, the data folder).
brand = swift('App/Brand.swift')
assert 'static let name = "MoveYears"' in brand and 'static let chineseName = "常动"' in brand and 'static let fullName = "MoveYears · 常动"' in brand and \
    'tr("Understand how you move. Keep doing what you love.")' in brand and 'tr("Personal Movement Intelligence Platform")' in brand
for f in files:
    t = uncommented(f.read_text())
    for m in re.finditer(r'\btr\(\s*"((?:[^"\\]|\\.)*)"', t):
        assert 'MoveWell' not in m.group(1), f'{f.name}: a text still says MoveWell: {m.group(1)[:60]!r}'
    assert not re.search(r'(Text|Label)\(verbatim: "MoveWell', t) and 'Self.text("MoveWell"' not in t, f'{f.name}: the old name is drawn on screen'
catalog_text = (root / 'MoveWell/Localizable.xcstrings').read_text()
assert 'MoveWell' not in catalog_text, 'Localizable.xcstrings still says MoveWell'
assert '"MoveYears " + name) + ".mp4"' in swift('Services/ReviewExport.swift') and '"MoveYears " + day' in swift('Features/Checks/ClinicianReport.swift') and \
    'let app = "MoveYears"' in swift('Services/Exports.swift') and 'format = "movewell.check-results/2"' in swift('Services/Exports.swift'), \
    'exported files carry the name; stored formats keep their identifiers'
for page in (root / 'docs').glob('*.html'):
    visible = re.sub(r'https?://[^\s"<]+|<code>[^<]*</code>|MOVEWELL_SPEC\.md', '', page.read_text())
    assert 'MoveWell' not in visible, f'docs/{page.name} still says MoveWell to a reader'
    assert 'MoveYears' in page.read_text(), f'docs/{page.name} names the product'
assert 'MoveYears: Movement & Mobility' in (root / 'APP_STORE_METADATA.md').read_text() and '常动：运动与身体能力' in (root / 'APP_STORE_METADATA.md').read_text()

# Opening a part of the app by voice (App/UX/VoiceCommand.swift: the rules, checked on Linux; App/Voice: Siri).
voice_rules = swift('App/UX/VoiceCommand.swift')
assert re.search(r'^import Foundation$', voice_rules, re.M) and not re.search(r'import (SwiftUI|UIKit|AppIntents)', voice_rules), 'the voice rules are pure'
assert 'if context.recoveryRequired { return .failure(.recovering) }\n        if !context.tabsShown { return .failure(.setupFirst) }\n        if context.modalUp { return .failure(.busy) }' in voice_rules, \
    'a command is refused before anything else is decided: no album, no tabs yet, or something is up'
assert 'guard now - request.at <= Self.freshFor, now >= request.at else { pending = nil; return nil }' in voice_rules, 'a request nobody took in time is dropped'
shortcuts_src = swift('App/Voice/AppShortcuts.swift')
shortcuts = uncommented(shortcuts_src)
intents = re.findall(r'struct (\w+): AppIntent \{', shortcuts)
assert len(intents) == 7 and shortcuts.count('AppShortcut(intent: ') == len(intents) <= 10, 'seven App Shortcuts, one per intent (Siri takes ten at most)'
for name in intents:
    body = shortcuts[shortcuts.index(f'struct {name}: AppIntent {{'):]
    body = body[:body.index('\n}\n')]
    assert body.count('_ = try VoiceCommands.shared.accept(') == 1 and 'context: .current).get()' in body and 'return .result()' in body, \
        f'{name} only hands a command to the voice rules; a refusal is thrown, so Siri says it'
    assert '@available(iOS 26.0, *)\n    static var supportedModes: IntentModes { .foreground }' in body, f'{name}: in front on iOS 26 and later'
    assert f'@available(*, deprecated) extension {name} {{ static var openAppWhenRun: Bool {{ true }} }}' in shortcuts, f'{name}: in front on iOS 17 to 25'
    assert f'AppShortcut(intent: {name}(),' in shortcuts, f'{name} has its App Shortcut'
for forbidden in ['startFollowAlong', 'TestStart(', 'CameraController', 'presentation.present', 'workspace.', 'store.save', 'UserDefaults.standard.set']:
    assert forbidden not in shortcuts, f'an App Intent opens nothing and starts nothing itself ({forbidden})'
assert re.search(r'\.filter \{ \$0\.session\.role == \.windowApplication \}', shortcuts) and '$0.rootViewController?.presentedViewController != nil' in shortcuts, \
    'something is up: asked of the phone\'s own windows, not of the TV\'s screen'
def cases(src, enum):
    block = src[src.index(f'enum {enum}'):]
    return re.search(r'\n    case ([\w, ]+)\n', block).group(1).split(', ')
kinds = set(re.findall(r'\b(\w+)\b', ' '.join(re.findall(r'^\s+case ([\w, ]+)$', swift('Models/Checks.swift')[swift('Models/Checks.swift').index('enum CheckKind'):swift('Models/Checks.swift').index('var id: String { rawValue }')], re.M))))
assert cases(voice_rules, 'VoiceTest') == cases(shortcuts, 'SiriTest') and set(cases(voice_rules, 'VoiceTest')) <= kinds, 'the tests a person can name are tests the app has'
assert cases(voice_rules, 'VoiceGuidedCheck') == cases(shortcuts, 'SiriGuidedCheck') == cases(home, 'CheckProgram'), 'the guided checks a person can name are the three of the Checks home'
assert 'guard tabsShown, presentation.state.idle, exerciseWorkspace.followAlong == nil else {\n            voice.drop(request)' in root_view and \
    '.onChange(of: voice.pending, initial: true) { _, request in carryOut(request) }' in root_view, \
    'the root carries a request out only when nothing is up, also one that launched the app'
ex_views = swift('Features/Exercise/ExerciseViews.swift')
voice_ex = ex_views[ex_views.index('private func carryOutVoice()'):ex_views.index('/// The page\'s own title')]
assert 'guard aboutSeen, !about, !stampCard, !plansOpen else { return }' in voice_ex and 'workspace.startFollowAlong(.session(index, of: plan, library: library))' in voice_ex and \
    'openRoutine(r.id)' in voice_ex and 'case .none, .plan, .choosePlan:\n                break' in voice_ex, \
    'today\'s exercise by voice is the card\'s own button: Follow Along\'s setup, after "About these exercises" the first time, and nothing when the card has nothing to start'
voice_home = home[home.index('private func carryOutVoice('):home.index('/// A group of entry points by purpose')]
assert 'guard start == nil, single == nil, program == nil, !report, !help, !unattended else {\n            voice.drop(request)' in voice_home and \
    'start = TestStart(kind: kind, trial: nextTrial(kind))' in voice_home and 'program = CheckProgram(rawValue: check.rawValue)' in voice_home, \
    'a test by voice opens as "Record now" does — at its safety questions — and never over something of this screen'
# The lines of three screens the Linux type-check cannot open as files (they reach AVFoundation, PhotosUI, the store)
# are compiled as written from Checks/linux/ui/call_sites.swift. A copy only checks what it copies: each line below
# has to stand in the screen and in the copy alike, so a change to one that is not made to the other fails here.
call_sites = (root / 'Checks/linux/ui/call_sites.swift').read_text()
def squeezed(text):
    return {' '.join(line.split()) for line in text.split('\n')}
IN_STEP = {
    'Features/Dashboard/RootView.swift': [
        '.uxArea(.exercise)', '.uxArea(.checks)', '.uxArea(.records)',
        '.tabItem { Label(tr("Exercise"),systemImage:UXArea.exercise.symbol) }.tag("exercise")',
        '.tabItem { Label(tr("Checks"),systemImage:UXArea.checks.symbol) }.tag("checks")',
        '.tabItem { Label(tr("Records"),systemImage:UXArea.records.symbol) }.tag("records")',
        '.tint(UXArea(tab: tab).ink)',
        'modalContent(modal).uxArea(area(of: modal))',
        '.onChange(of: voice.pending, initial: true) { _, request in carryOut(request) }',
        '@ObservedObject private var voice = VoiceCommands.shared',
        'private func carryOut(_ request: VoiceRequest?) {',
        'guard tabsShown, presentation.state.idle, exerciseWorkspace.followAlong == nil else {',
        'voice.drop(request)',
        'if let landing = request.landing.tab { tab = landing }',
        'switch voice.take(request, as: .root) {',
        'case .showTrends: UserDefaults.standard.set(RecordsSection.trends.rawValue, forKey: RecordsSection.key)',
        'case .doctorReport: presentation.present(.report)',
        'case .getHelp: presentation.present(.help)',
        'private func area(of modal: RootModal) -> UXArea {',
        'case .recording, .processing, .importTips, .exerciseTrends: return .records',
        'case .help, .report: return .checks',
        'case .profile, .settings: return UXArea(tab: tab)',
        'Text(verbatim: Brand.fullName).font(.headline).foregroundStyle(Color.uxText)',
        'Text(Brand.category).font(.subheadline).foregroundStyle(Color.uxSupportingText)',
        'Text(Brand.tagline).font(.subheadline).foregroundStyle(Color.uxSupportingText)',
    ],
    'Features/Checks/ChecksHomeView.swift': [
        '.uxRowCard()',
        'Label(tr("Report for the doctor"), systemImage: "doc.richtext")',
        '.tint(Color.uxChecks)',
        'Label(tr("When to get help"), systemImage: "cross.case")',
        '.tint(Color.uxAlertText)',
        'UXSymbolChip(systemImage: "tv")',
        '.onChange(of: voice.pending, initial: true) { _, request in carryOutVoice(request) }',
        'private func carryOutVoice(_ request: VoiceRequest?) {',
        'switch request.landing.step {',
        'case .test, .guidedCheck: break',
        'guard start == nil, single == nil, program == nil, !report, !help, !unattended else {',
        'voice.drop(request)',
        'switch voice.take(request, as: .checks) {',
        'case .test(let test):',
        'case .guidedCheck(let check):',
    ],
    'Features/Checks/ProgressTab.swift': [
        'symbol: "figure.walk.motion")',
        'symbol: UXArea.exercise.symbol)',
        'row(tr("Export for the Mac"), tr("Several days of your training diary and their videos, as one folder."),',
        'symbol: "square.and.arrow.up")',
        'Label(tr("Report for the doctor"), systemImage: "doc.richtext").font(.headline).frame(maxWidth: .infinity, minHeight: 50)',
        '.buttonStyle(.uxFilled)',
        '.uxArea(.checks)',
        'private func row(_ title: String, _ supporting: String, symbol: String) -> some View {',
        'UXSymbolChip(systemImage: symbol)',
        '.mgCard(padding: 14)',
    ],
}
copied = squeezed(call_sites)
for name, lines in IN_STEP.items():
    there = squeezed(swift(name))
    for line in lines:
        assert line in there, f'{name} no longer has the line `{line}`: change Checks/linux/ui/call_sites.swift with it, and this list'
        assert line in copied, f'Checks/linux/ui/call_sites.swift no longer has `{line}` of {name}: the copy is what the Linux type-check compiles'
# --- Analysis when asked (2026-11-29): a video is analysed when the person asks for it or for its day, not because it
# was saved. The queue has one gate; every sentence that used to promise an analysis is in one file, in two wordings.
def imports_of(text): return set(re.findall(r'^import (\w+)', text, re.M))
requests_src = swift('Services/AnalysisRequests.swift')
analysis_src = swift('Services/LocalStore+Analysis.swift')
store_src = swift('Services/LocalStore.swift')
assert imports_of(requests_src) == {'Foundation'}, 'Services/AnalysisRequests.swift: the rules are Foundation only (checked on Linux)'
assert 'static func mayRun(readsVideo: Bool, automatic: Bool, asked: Bool) -> Bool {\n        automatic || asked || !readsVideo\n    }' in requests_src, \
    'a pass that reads the video runs when analysis is automatic or the person asked for that video, and only then'
gate = analysis_src[analysis_src.index('    func nextStep(for m: Memory) -> AnalysisStep? {'):analysis_src.index('    func neededStep(for m: Memory) -> AnalysisStep? {')]
assert 'AnalysisRequests.mayRun(readsVideo: step.readsVideo, automatic: analyseAutomatically,' in gate and 'asked: analysisAsked.contains(m.id)) else { return nil }' in gate, \
    'the queue\'s gate is nextStep(for:): what reads a video waits to be asked for'
reads = analysis_src[analysis_src.index('    var readsVideo: Bool {'):analysis_src.index('extension LocalStore {')]
assert 'case .quick, .detail, .hands: return true' in reads and 'case .migrate, .observations: return false' in reads, \
    'the passes that read the video are the first pass, the full-rate pass and the hand points'
# Everything the queue does goes through the gate: what a video lacks (neededStep) is asked only where it is not acted on.
queue = analysis_src[analysis_src.index('    // MARK: queue'):analysis_src.index('    // MARK: running a step')]
assert 'neededStep(' not in queue.replace('let left = memory(id).flatMap { $0.analysisError == nil ? neededStep(for: $0) : nil }', ''), \
    'the queue chooses its work with nextStep(for:), never with neededStep(for:) — that one is not gated'
assert 'for m in album.memories.sorted(by: { $0.date > $1.date }) where nextStep(for: m) != nil { enqueue(m.id) }' in analysis_src, \
    'opening the app queues only what may run'
assert store_src.count('analyzeWhenSaved(id, userInitiated:') == 2 and 'analyze(id, userInitiated' not in store_src, \
    'a saved video — recorded, imported or a recorded exercise\'s segment — is handed to analyzeWhenSaved, which queues it only when analysis is automatic'
assert 'func analyzeWhenSaved(_ id: UUID, userInitiated: Bool) {\n        guard analyseAutomatically else { return }' in analysis_src
assert '@Published var analyseAutomatically = UserDefaults.standard.bool(forKey: AnalysisRequests.automaticKey)' in store_src and \
    'AnalysisRequests.automaticKey' not in '\n'.join(swift(str(f.relative_to(root / 'MoveWell'))) for f in files if 'register(defaults' in f.read_text()), \
    'analysis is not automatic unless the person turns it on: the switch reads false where nothing was chosen'
assert 'AnalysisRequests.mayRun(readsVideo: true, automatic: analyseAutomatically, asked: analysisAsked.contains(m.id))' in swift('Services/BackgroundWork.swift'), \
    'iOS is not asked for background time on account of videos nobody asked for'
assert 'analysisAsked.remove(id)' in store_src[store_src.index('    func deleteMemory(_ id: UUID) throws {'):], 'a deleted video is no longer asked for'
# The sentences that promised an analysis are in AnalysisWords.swift alone, each beside its other wording.
words_src = swift('App/UX/AnalysisWords.swift')
PROMISES = ['analysis after the session', 'analysis runs after the session', 'will be analysed on this iPhone', 'Save and analyse',
            'are analysed on this iPhone in the next minutes', 'analysed one after another in the background', 'movement analysis runs now',
            'analysed again with InstantHMR automatically', 'After the session a 3D movement analysis', 'afterwards a 3D movement analysis estimates']
for f in files:
    if f.name == 'AnalysisWords.swift': continue
    text = f.read_text()
    for promise in PROMISES:
        assert promise not in text, f'{f.relative_to(root)} says "{promise}": a screen must not promise an analysis that waits to be asked for — use AnalysisWords'
for promise in PROMISES[:8]:
    for m in re.finditer(re.escape(promise), words_src):
        before = words_src[max(0, m.start() - 260):m.start()]
        # Directly in the "automatic" branch: `automatic ? tr("…` or inside `if automatic { … }`, with nothing closed in between.
        assert re.search(r'automatic\s*\?\s*tr\("[^"]*$', before) or re.search(r'if automatic \{[^}]*$', before), \
            f'AnalysisWords: "{promise}" is said only when analysis is automatic'
    assert promise in words_src, f'AnalysisWords no longer has "{promise}"'
assert imports_of(words_src) == {'Foundation'}
for name, call in [('Features/RecordedExercise/RecordedExerciseViews.swift', 'AnalysisWords.sessionSummary(saved)'),
                   ('Features/RecordedExercise/RecordedExerciseSession.swift', 'notice = AnalysisWords.segmentSaved'),
                   ('Features/Exercise/ExerciseStageViews.swift', 'AnalysisWords.sessionVideosSaved'), ('Features/Exercise/ExerciseStageViews.swift', 'AnalysisWords.filesSaved(r.saved)'),
                   ('Features/Checks/TestRunView.swift', 'Text(AnalysisWords.recordedRhythm)'), ('Features/Checks/TestRunView.swift', 'Text(AnalysisWords.recordedMeasures)'),
                   ('Features/Checks/ImportTestView.swift', 'AnalysisWords.importButton(videos.count)'), ('Features/Checks/ImportTestView.swift', 'AnalysisWords.importedSeveral'),
                   ('Features/Unattended/UnattendedSession.swift', 'AnalysisWords.unattendedDone'), ('Features/Settings/PoseEngineSettingsView.swift', 'Text(AnalysisWords.engineChange)')]:
    assert call in swift(name), f'{name}: {call}'
# Where the person asks: the card in Records (a day), the video's own page and a test's result (one video), and the switch.
assert 'AnalysisDaysCard(days: store.analysisDays(), held: store.analysisHeld) { day in store.analyzeDay(containing: day) }' in root_src
card_src = swift('Features/Album/AnalysisDaysCard.swift')
assert 'Button { analyse(day.date) } label: {' in card_src and 'if day.toAnalyse > 0 {' in card_src and 'LocalStore' not in uncommented(card_src), \
    'the card asks for a day through the function it is given (it knows nothing of the store)'
detail_src = swift('Features/Results/MemoryDetailView.swift')
assert 'Button(failed ? tr("Retry") : tr("Analyse")) { if kept { store.retryKeptAnalysis(m.id) } else { store.analyze(m.id) } }' in detail_src and \
    '} else if m.report == nil || !poseReady || m.analysisStage == .quick {' in detail_src, \
    'a video that was not analysed (or not in full) says so on its page, with Analyse; Retry is for a failed one'
results_src = swift('Features/Checks/ResultViews.swift')
assert 'Button(tr("Analyse this video")) { store.analyze(id) }' in results_src and results_src.count('store.analysisState(of: m) == .toAnalyse') == 2, \
    'a test\'s result says that its video is not analysed yet and offers to analyse it'
assert 'Toggle(tr("Analyse new videos automatically"), isOn: Binding(get: { store.analyseAutomatically },' in root_src and 'set: { store.setAnalyseAutomatically($0) }))' in root_src

# --- The export for the Mac (2026-11-29): several days of the training diary and their videos as one folder, in a
# documented format. The format's code is Foundation only (the Mac version compiles it as it is), only reads the app's
# files, and nothing unfinished goes in.
exchange = {f.name: f.read_text() for f in (root / 'MoveWell/Exchange').glob('*.swift')}
assert set(exchange) == {'ExchangeFormat.swift', 'ExchangeBuilder.swift', 'ExchangeWriter.swift'}
for name, text in exchange.items():
    assert imports_of(text) == {'Foundation'}, f'MoveWell/Exchange/{name} is Foundation only'
    for reach in ['LocalStore', 'UserDefaults', 'URLSession', 'UIKit', 'tr("']:
        assert reach not in uncommented(text), f'MoveWell/Exchange/{name} reaches {reach}: the format knows the stored models and files, nothing else of the app'
fmt, builder, writer = exchange['ExchangeFormat.swift'], exchange['ExchangeBuilder.swift'], exchange['ExchangeWriter.swift']
reader_src = (root / 'Scripts/read-exchange.py').read_text()
contract = (root / 'EXCHANGE_FORMAT.md').read_text()
for ident in ['moveyears.exchange/1', 'moveyears.exchange.diary/1']:
    assert f'"{ident}"' in fmt and f"'{ident}'" in reader_src and ident in contract, f'{ident}: the Swift code, the Python reader and EXCHANGE_FORMAT.md name the same format'
# The contract names every key the code writes, in the table of the file it is in — and no key the code does not
# write. A structure's own keys are its stored properties, not those of the structures declared inside it.
def struct_keys(name, text):
    start = text.index(name)
    i = text.index('{', start)
    depth, own, line_start = 0, [], None
    j = i
    while True:
        c = text[j]
        if c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: break
        elif c == '\n' and depth == 1:
            m = re.match(r'\s+var (\w+)\s*:', text[j + 1:text.index('\n', j + 1)])
            if m: own.append(m.group(1))
        j += 1
    return own
def section(title, until):
    return contract[contract.index(title):contract.index(until)]
def table_rows(text):
    """The first cell's keys of each row → the row."""
    rows = {}
    for line in text.splitlines():
        if line.startswith('| `'):
            first = line.split('|')[1]
            for key in re.findall(r'`(\w+)`', first): rows[key] = line
    return rows
sec3, sec4 = section('## 3. `manifest.json`', '## 4. `diary.json`'), section('## 4. `diary.json`', '## 5. ')
manifest_rows = table_rows(sec3)
day_rows, video_rows = table_rows(sec4[:sec4.index('A video:')]), table_rows(sec4[sec4.index('A video:'):])
for struct, rows, what in [('struct ExchangeManifest: Codable', manifest_rows, 'manifest.json'),
                           ('    struct Day: Codable', day_rows, 'a day of diary.json'),
                           ('    struct Video: Codable', video_rows, 'a video of diary.json')]:
    keys = struct_keys(struct, fmt)
    assert len(keys) >= 7, f'{struct.strip()}: its keys were not read ({keys})'
    assert set(keys) == set(rows), f'EXCHANGE_FORMAT.md and the code disagree on the keys of {what}: ' \
        f'only in the code {sorted(set(keys) - set(rows))}, only in the contract {sorted(set(rows) - set(keys))}'
# The structures inside: their keys are named in the row of the key that holds them.
for struct, row in [('    struct App: Codable', manifest_rows['app']), ('    struct Contents: Codable', manifest_rows['contents']),
                    ('    struct Counts: Codable', manifest_rows['counts']), ('    struct File: Codable', manifest_rows['files']),
                    ('    struct PlanMark: Codable', day_rows['planMarks']), ('    struct Analysis: Codable', video_rows['analysis']),
                    ('    struct Names: Codable', sec4[sec4.index('`names` gives'):])]:
    keys = struct_keys(struct, fmt)
    assert keys, f'{struct.strip()}: its keys were not read'
    for key in keys:
        assert f'`{key}`' in row, f'EXCHANGE_FORMAT.md does not describe "{key}" where {struct.strip()} is described'
assert struct_keys('struct ExchangeDiary: Codable', fmt) == ['format', 'days', 'names'] and all(f'`{k}`' in sec4 for k in ['format', 'days', 'names'])
assert "PoseFiles.partial" not in builder and "hmrPartial" not in builder and "legacy" not in uncommented(builder), \
    'no checkpoint of a stopped pass and no legacy file is copied'
assert '.filter { options.results || $0.checkID == nil }' in builder, 'without the results, the tests\' videos stay too'
w = uncommented(writer)
body = w[w.index('static func write('):w.index('static func freeName(')]
assert body.index('for (i, copy) in copies.enumerated()') < body.index('ExchangeFormat.manifestName') < body.index('try fm.moveItem(at: work, to: final)'), \
    'the manifest is written after every file, and the folder gets its name after the manifest'
assert 'defer { if !finished { try? fm.removeItem(at: work) } }' in body, 'an export that stops leaves nothing behind'
assert 'removeItem(at: from' not in w and 'moveItem(at: from' not in w and 'dataRoot.appendingPathComponent' in w and \
    not re.search(r'(\.write\(to|removeItem\(at|moveItem\(at|createDirectory\(at): dataRoot', w) and w.count('dataRoot.appendingPathComponent') == 2, \
    'the app\'s own files are only read: its folder is named twice in the writer, to measure a file and to copy from it'
loop = body[body.index('for (i, copy) in copies.enumerated()'):body.index('var manifest = ExchangeManifest(')]
assert loop.index('if isCancelled() { throw ExchangeError.cancelled }') < loop.index('try fm.copyItem(at: from, to: to)') and \
    'try sha256(of: to, isCancelled: isCancelled)' in loop and loop.count('if isCancelled() { throw ExchangeError.cancelled }') == 2, \
    'a stop is asked about before each file is copied, while it is read back, and once more before the manifest'
# The screen: gathers through a function it is given, shares with the system's sheet or Files, keeps no copy.
export_view, export_model, gather_src = (swift('Features/Exchange/' + n) for n in ('ExchangeExportView.swift', 'ExchangeExportModel.swift', 'ExchangeGather.swift'))
assert 'LocalStore' not in uncommented(export_view) and 'LocalStore' not in uncommented(export_model), 'the export screen and its model do not reach the store (the Linux type-check opens them)'
assert imports_of(export_model) == {'Foundation', 'Combine'}
assert 'ShareLink(item: url)' in export_view and '.fileMover(isPresented: $movingToFiles, file: url)' in export_view and '.onDisappear { model.close() }' in export_view
assert export_model.count('ExchangeWriter.clear(exportsFolder)') == 3, 'earlier exports are removed when the screen opens, when the person starts again and when it closes'
assert 'options.days = options.days.intersection' in export_model and 'chooseAll()' not in export_model[export_model.index('func load('):export_model.index('// MARK: choosing')], \
    'no day is chosen for the person'
assert 'URLSession' not in export_view + export_model + gather_src
assert 'NavigationLink(tr("Export for the Mac")) { ExchangeExportScreen() }' in root_src and 'NavigationLink { ExchangeExportScreen() } label: {' in swift('Features/Checks/ProgressTab.swift')
for doc in ['PRIVACY_POLICY.md', 'docs/privacy.html']:
    text = (root / doc).read_text()
    assert 'Export for the Mac' in text and 'not part of any report or export' not in text and 'After the session each video is analysed' not in text, \
        f'{doc}: the export for the Mac and analysis when asked are described'
run_sh = (root / 'Checks/linux/run.sh').read_text()
assert 'request_checks.swift' in run_sh and 'exchange_checks.swift' in run_sh and 'exchange-reader-check.py' in run_sh and '$APP/Exchange/*.swift' in run_sh and \
    '$APP/Services/AnalysisRequests.swift' in run_sh, 'the Linux run checks analysis when asked and the exchange folder, and reads the folder with the Python reader'
# The lines of RootView compiled as written (Checks/linux/ui/analysis_call_sites.swift) stay in step with it.
analysis_sites = squeezed((root / 'Checks/linux/ui/analysis_call_sites.swift').read_text())
for line in ['AnalysisDaysCard(days: store.analysisDays(), held: store.analysisHeld) { day in store.analyzeDay(containing: day) }',
             'Toggle(tr("Analyse new videos automatically"), isOn: Binding(get: { store.analyseAutomatically },',
             'set: { store.setAnalyseAutomatically($0) }))']:
    assert line in squeezed(root_src), f'RootView no longer has the line `{line}`: change Checks/linux/ui/analysis_call_sites.swift with it'
    assert line in analysis_sites, f'Checks/linux/ui/analysis_call_sites.swift no longer has `{line}` of RootView'
for signature in ['func analysisDays(calendar: Calendar = .current) -> [AnalysisDay] {', 'func analyzeDay(containing date: Date, calendar: Calendar = .current) -> Int {',
                  'func setAnalyseAutomatically(_ on: Bool) {']:
    assert signature in analysis_src and signature.replace(' {', '') in '\n'.join(' '.join(l.split()) for l in (root / 'Checks/linux/ui/analysis_call_sites.swift').read_text().split('\n')), \
        f'the stand-in store of analysis_call_sites.swift and LocalStore have the same `{signature}`'

plist_names = plistlib.loads((root / 'MoveWell/Info.plist').read_bytes()).get('INAlternativeAppNames', [])
assert 1 <= len(plist_names) <= 3, 'the other names Siri answers to: three at most'
assert (root / 'MoveWell/App/Voice/AppShortcuts.xcstrings').exists(), 'the phrases in three languages'
assert 'Siri' in (root / 'PRIVACY_POLICY.md').read_text() and 'Siri' in (root / 'docs/privacy.html').read_text() and 'it sends nothing to Siri' in root_src, \
    'the privacy texts say what Siri is and is not told'
print(f'PASS: {len(files)} Swift files checked; MoveYears 1.0 identity ({BUNDLE_ID}; the background tasks named under it), AGPL source notices, icon, privacy manifest (incl. required-reason APIs), build-time bundled YOLO26l path, InstantHMR Medium only, quarantine stripping, SAM/Apache licence texts, pose archives, motor rule book and background-task keys present; infant checks silent, help page independent of results, photo library never read; video estimates never scored, standards.json sources cited, parity fixtures and Python reference tests, safety-first test flow, harder tests gated, record-only tests unscored, the neurological tests opt-in, unscored and stopped by sudden one-sided symptoms, AWGS 2025 opt-in, power only with a measured seat; the 3D test guide bundled, offline, for every test in three languages; a paused queue starts nothing and asks iOS for no time; notifications opt-in and never with a result; the counted trial of a day by the summary rules; the unattended mode: only tests safe alone, walks for the green tier, timed tests checked by a person, no mirror while testing, fall alarm, a silent movie file; release reliability: failed album writes kept and retried, files erased only after the index, re-analysis keeps the earlier analysis (journal, launch recovery), local signposts, MoveWell research export; the exercise library: one copy of the motion data, offline, apart from the checks, no pose model, no drawing off screen, labelled a teaching prototype, MIT notice bundled; Follow Along: movement only on the person’s Start, rests end in Get ready, demonstrations not repetitions, done only when the person marks it, one ticker, interruptions pause; routines on the device only; exercise without a profile; unattended results wait for Continue / Repeat / Finish and interruptions pause without touching the fall alarm; the TV: a screen of its own only on the TV-aware screens, Follow Along on the TV with the phone as a remote; choosing by hand on the frames’ times; the recorded exercise offered only when turned on, silent, no navigation while moving, the cue after recording starts, one registration, the 3D analysis pinned; readable colour pairs (sage on soft sage kept out of text, filled buttons with their own label colour, Increase Contrast); one root sheet and no guessed delay, the Exercise workspace and Follow Along above the language boundary; one exercise screen projected from the sessions, actions carrying state and revision, the figure ready only on the page’s answer, the camera-stall pause without auto-resume, a practice that navigates nothing; the far view: the camera’s own frames shown before the pose model (on its own queue) and only while setting up, no picture made from pose frames, the setup advice large and said at a limited rate in one voice; the camera: each side’s widest lens at 1280 × 720, the front camera only for filming yourself without a TV, chosen once, never mirrored in files, no Center Stage, the lens kept with each recording; the records as a stamp card: tiles only of what played, the person’s own stamp, no streaks or goals, nothing personal on the TV’s results board; upper-body exercises framed from the head to the hands (no tilt or feet advice), corrections said three times at most, a minor one once; the buttons sized from the screen; the figure never stretched after a move between screens; Follow Along’s live picture shown only, never kept, on the phone’s own screen; the simpler pages: three tabs, today’s one thing to start, the choices folded and the safety lines in the open, the guided checks first; colour by function: three pigments measured under simulated colour vision deficiency, each tab, sheet and shared control wearing its function’s, no raw system colour, no white label on a pigment; the name MoveYears · 常动 wherever a person reads; seven App Shortcuts that only hand a command to the voice rules, refused while anything is up; analysis when asked: one gate in the queue, a saved video waits for its day or for itself, no screen promises an analysis that will not run by itself; the export for the Mac: a Foundation-only format that the Swift code, the Python reader and EXCHANGE_FORMAT.md name alike, the app’s files only read, the manifest written last, nothing unfinished copied.')
print('PASS: Gate A (kept analyses never lost on a failed rollback, unknown safety answers not low risk, one result gate, tapping attempts guarded, touches saved with their result); Gate B (compiled protocols match their sources, ProtocolKit Foundation-only and pure, journal before effects); Gate C (the screenTap shadow: Debug and research only, nothing physical).')
print('NOT RUN here: Xcode build (a Debug device build passed in Xcode 27.2 on 2026-11-26; build again after changes), simulator, Core ML runtime, camera/device acceptance.')
