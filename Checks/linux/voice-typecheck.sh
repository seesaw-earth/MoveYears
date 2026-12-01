#!/bin/bash
# Type-checks the Siri side (MoveWell/App/Voice/AppShortcuts.swift: the App Intents, the App Shortcuts and their
# phrases, what Siri says on a refusal, what the app is doing now, the phrases shown in Settings) together with the
# voice rules it hands its commands to (App/UX/VoiceCommand.swift), on Linux or on a Mac without Xcode, against
# stand-ins for App Intents, SwiftUI and UIKit (Checks/linux/ui). The iOS 26 `supportedModes`, gated on the Swift 6.2
# compiler in the app, is checked here too. Like the other UI checks it runs as far as SIL.
# The App Intents stand-in is written from Apple's documentation, not from the SDK: this catches a mistake on our side
# (a label, a type, a name), and an Xcode build is still required — as is trying the phrases on a phone.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/MoveWell"
UI="$ROOT/Checks/linux/ui"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
mkdir shim
mod() { local name="$1"; shift; swiftc -emit-module -parse-as-library -I shim -module-name "$name" "$@" -emit-module-path "shim/$name.swiftmodule"; }
mod CoreGraphics "$ROOT/Checks/linux/shim/CoreGraphics.swift"
mod Combine "$ROOT/Checks/linux/shim/Combine.swift"
mod SwiftUI "$UI/SwiftUI.swift" "$UI/SwiftUI+exercise.swift" "$UI/SwiftUI+touch.swift" "$UI/SwiftUI+ux.swift"
mod UIKit "$UI/UIKit.swift" "$UI/UIKit+scenes.swift" "$UI/UIKit+layers.swift"
mod AppIntents "$UI/AppIntents.swift"
sed 's/#if compiler(>=6.2)/#if true/' "$APP/App/Voice/AppShortcuts.swift" > AppShortcuts+check.swift
test "$(grep -c '#if true' AppShortcuts+check.swift)" = "$(grep -c 'struct .*: AppIntent {' AppShortcuts+check.swift)"
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellVoiceCheck "$UI/voice_standins.swift" \
  "$APP/App/UX/RootTabs.swift" "$APP/App/UX/UXTokens.swift" "$APP/App/UX/VoiceCommand.swift" "$APP/Services/Perf.swift" AppShortcuts+check.swift
echo "voice: $(grep -c 'struct .*: AppIntent {' AppShortcuts+check.swift) App Intents, their App Shortcuts and the voice rules type-check against the stand-ins (no errors)"
