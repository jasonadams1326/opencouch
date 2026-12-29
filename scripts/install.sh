#!/bin/zsh
# Builds opencouch.app into ~/Applications and starts it now and at every login.
set -euo pipefail
cd "${0:A:h}/.."
label=com.jasonadams.opencouch
app=~/Applications/opencouch.app
plist=~/Library/LaunchAgents/$label.plist

swift build -c release
launchctl bootout gui/$UID/$label 2>/dev/null || true
mkdir -p $app/Contents/MacOS ~/Library/LaunchAgents
cp app/Info.plist $app/Contents/Info.plist
cp .build/release/opencouch $app/Contents/MacOS/opencouch
# Identify the app by name rather than by build, so macOS keeps its Accessibility permission across updates.
codesign --force --sign - --identifier $label -r="designated => identifier \"$label\"" $app
cat > $plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>$app/Contents/MacOS/opencouch</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
P
for _ in {1..20}; do launchctl print gui/$UID/$label >/dev/null 2>&1 || break; sleep 0.2; done
launchctl bootstrap gui/$UID $plist
echo "Open Couch is running. Look for the controller in the menu bar."
