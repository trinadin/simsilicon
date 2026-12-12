#!/bin/bash
# packmac.sh - Assemble a native Apple Silicon .app from the self-contained publish output.
set -e
cd "$(dirname "$BASH_SOURCE[0]")"
SUF=""
if [ "$1" = "arm64" ]; then SUF="-arm64"; fi
SRC="publish/osx${SUF}"
APP="dist/The Sims${SUF}.app"  # R156: native name (was Simitone${SUF}.app)
NUGET="$PWD/.nuget-packages"
# ENG-29 gotcha (2026-12-11): dotnet publish's incremental copy can leave a
# STALE project assembly in publish/osx${SUF} (a gate then silently exercises
# old code — the first ENG-29 "162/0" ran a Nov-3 client). Refresh the project
# DLLs from their own Release output before assembling; a normal
# `dotnet build Client/Simitone/<proj>/<proj>.csproj -c Release` produces them.
for proj in Simitone.Client Simitone.Shared; do
  f="Client/Simitone/$proj/bin/Release/net9.0/$proj.dll"
  if [ -f "$f" ]; then cp -f "$f" "$SRC/$proj.dll"; fi
done
# The same stale-copy trap hits data files: publish/version.txt comes from
# tso.client/bin, which is not rebuilt when only tso.common changes, so the
# in-game version label can lag the bundle (it read 0.9.4 inside a 0.9.5 app).
# version.txt's source of truth is tso.common.
if [ -f FreeSO/TSOClient/tso.common/version.txt ]; then
  cp -f FreeSO/TSOClient/tso.common/version.txt "$SRC/version.txt"
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R "$SRC"/. "$APP/Contents/MacOS/"
# Resource folders in MacOS are mistaken for nested code by codesign --deep.
# Keep one real copy in Resources and preserve FreeSO's ./Content lookup.
# The SDK-generated nested app duplicates the publish root and is not used.
rm -rf "$APP/Contents/MacOS/Content" "$APP/Contents/MacOS/Simitone.Desktop.app"
# REL-13: ship ONLY the engine substrate the TS1 game actually reads — the
# full publish Content/ carries the TSO online-game payload (Objects 262MB,
# Avatar, Cities, ArchiveCities, Blueprints, Patch, Sounds, MeshReplace,
# upgrades.json, banlist...), which is EA/TSO-derived, unused by the TS1
# path, and is NOT distributed. The allowlist below is battery-verified
# (144/0 from a dist packed with exactly this set; each entry was demanded
# by a boot or check failure when absent).
mkdir -p "$APP/Contents/Resources/Content"
for item in UI Fonts OGL 3D DX iOS uigraphics Cursors TS1Patch Textures \
            cas.fsov UIScript.egt FSODataDefinition.dat; do
  [ -e "$SRC/Content/$item" ] && cp -R "$SRC/Content/$item" "$APP/Contents/Resources/Content/"
done
ln -sfn ../Resources/Content "$APP/Contents/MacOS/Content"
# Eto.Forms assemblies are never emitted by MSBuild on macOS; copy explicitly.
cp -n "$NUGET/eto.forms/2.9.0/lib/net6.0/Eto.dll" "$APP/Contents/MacOS/" 2>/dev/null || true
cp -n "$NUGET/eto.platform.mac64/2.9.0/lib/netstandard2.0/Eto.Mac64.dll" "$APP/Contents/MacOS/" 2>/dev/null || true
# Native SDL/OpenAL used by DesktopGL on macOS.
for f in "$NUGET/monogame.library.sdl/2.32.2.1/runtimes/osx/native/libSDL2-2.0.0.dylib" "$NUGET/monogame.library.openal/1.23.1.10/runtimes/osx/native/libopenal.dylib"; do
  [ -f "$f" ] && cp -n "$f" "$APP/Contents/MacOS/" || true
done
# SDL's macOS loader looks for the canonical name libSDL2.dylib; provide a symlink.
ln -sf libSDL2-2.0.0.dylib "$APP/Contents/MacOS/libSDL2.dylib" 2>/dev/null || true
cp Info.plist "$APP/Contents/Info.plist"
# REL-09 F2: ship third-party license notices with the bundle.
cp -n THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/THIRD-PARTY-NOTICES.md" 2>/dev/null || true
# R156: NATIVE icon — the REAL in-game plumbob (mesh + texture read from the
# local game data at pack time, rasterized under the PLUMB-01-decoded native
# lighting laws; no proprietary bytes committed by the repo). Falls back to
# the drawn plumbob if the game data is missing, then to the legacy icon.
if python3 tools/make_native_icon.py --out build/NativeIcon.icns --gamedata "game-data/The Sims" 2>/dev/null && [ -f build/NativeIcon.icns ]; then
  cp build/NativeIcon.icns "$APP/Contents/Resources/Icon.icns"
else
  cp -n build/Icon.icns "$APP/Contents/Resources/Icon.icns" 2>/dev/null || true
fi
chmod +x "$APP/Contents/MacOS/TheSims"
codesign --force --deep -s - "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP"
du -sh "$APP"
