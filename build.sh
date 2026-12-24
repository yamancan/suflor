#!/bin/sh
# Builds Suflor.app. Without a certificate (CODESIGN_IDENTITY) the fixed requirement keeps the audio permissions across rebuilds.
# `./build.sh checks` builds SuflorChecks.app instead: the same code with the checks and a name of its own, not optimised, in three seconds.
set -e
cd "$(dirname "$0")"
if [ "$1" = checks ]; then APP=SuflorChecks; ID=app.suflor.checks; else APP=Suflor; ID=app.suflor; fi
A=$APP.app/Contents; rm -rf $A/Resources; mkdir -p $A/MacOS $A/Resources
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleName</key><string>Suflor</string><key>CFBundleExecutable</key><string>Suflor</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.2</string><key>CFBundleDevelopmentRegion</key><string>en</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>CFBundleIconFile</key><string>Suflor</string><key>LSUIElement</key><true/><key>NSAudioCaptureUsageDescription</key><string>Listens to the sound of the computer to hear what you are asked. The sound goes to the service whose key you entered, to be turned into text.</string><key>NSMicrophoneUsageDescription</key><string>Listens to you to follow where you are in your answer. The sound goes to the service whose key you entered, to be turned into text.</string></dict></plist>
P
cp icon/Suflor.icns $A/Resources/; cp -R agent $A/Resources/
if [ "$1" = checks ]; then
    O=$(mktemp -d); trap 'rm -r "${O:?}"' EXIT
    find "$PWD/Sources" -name '*.swift' -print0 | (cd "$O"; xargs -0 swiftc -Onone -enable-batch-mode -j8 -swift-version 5 -D CHECKS -module-name Suflor -c)
    swiftc "$O"/*.o -o $A/MacOS/new
else
    swiftc -O -whole-module-optimization -num-threads 8 -swift-version 5 $(find Sources -name '*.swift' | grep -v /Checks/) -o $A/MacOS/new
fi
mv $A/MacOS/new $A/MacOS/Suflor   # a failed build leaves the old one intact
if [ -n "$CODESIGN_IDENTITY" ]; then codesign --force -s "$CODESIGN_IDENTITY" -i $ID $APP.app
else codesign --force -s - -i $ID -r="designated => identifier \"$ID\"" $APP.app; fi
