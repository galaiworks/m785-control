#!/bin/zsh
set -euo pipefail

# 作業フォルダ内に署名済みローカルアプリを組み立てる。システムへはインストールしない。
TASK_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$TASK_ROOT"
export M785_APP_OUTPUT="${1:-staging/M785Control.app}"
export M785_APP_SIGN_IDENTITY="-"
# 未指定だけをローカル確認用にする。空文字や明示の「-」は署名指定の不備として拒否する。
if (( ${+M785_SIGN_IDENTITY} )); then
  export M785_APP_SIGN_IDENTITY="$M785_SIGN_IDENTITY"
  /usr/bin/python3 -E - <<'PY'
import os
identity = os.environ['M785_APP_SIGN_IDENTITY']
prefix = 'Developer ID Application: '
if not identity.startswith(prefix) or not identity[len(prefix):].strip():
    raise SystemExit('Distribution signing requires a non-empty Developer ID Application identity')
PY
fi
# 稼働版へ書き込まず、作業フォルダ内の新しい候補へだけ組み立てる。
/usr/bin/python3 -E - <<'PY'
import os
from pathlib import Path
root = Path.cwd().resolve()
logical = Path(os.environ['M785_APP_OUTPUT'])
target = logical.resolve()
if not target.is_relative_to(root) or target.name != 'M785Control.app':
    raise SystemExit('Output must be M785Control.app inside this project')
if target.is_relative_to(root/'dist'):
    raise SystemExit('Release directory is protected; build a separate candidate')
if logical.exists() or logical.is_symlink():
    raise SystemExit('Output already exists; use a new candidate directory')
PY
mkdir -p .build
/usr/bin/python3 -E scripts/check-localizations.py
# 配布候補へ開発者の作業パスとデバッグ情報を含めない。
swift build -c release --product M785Control -Xswiftc -warnings-as-errors \
  -Xswiftc -gnone -Xswiftc -debug-prefix-map -Xswiftc "$TASK_ROOT=/M785Control" \
  -Xswiftc -file-prefix-map -Xswiftc "$TASK_ROOT=/M785Control" \
  -Xcc -g0 -Xcc "-ffile-prefix-map=$TASK_ROOT=/M785Control" > .build/build-log.txt 2>&1
# 検証途中のバンドルを完成候補として残さない。署名成功後だけ最終候補へ移す。
export M785_APP_TEMP_ROOT="$(/usr/bin/mktemp -d "$TASK_ROOT/.build/m785-app.XXXXXX")"
export M785_APP_BUILD_BUNDLE="$M785_APP_TEMP_ROOT/M785Control.app"
mkdir -p "$M785_APP_BUILD_BUNDLE/Contents/MacOS" "$M785_APP_BUILD_BUNDLE/Contents/Resources"
cp .build/release/M785Control "$M785_APP_BUILD_BUNDLE/Contents/MacOS/M785Control"
/usr/bin/python3 -E - <<'PY'
import plistlib
import shutil
import os
from pathlib import Path
# SwiftPMの絶対ビルドパスを使わず、単独アプリとして8言語を同梱する。
app=Path(os.environ['M785_APP_BUILD_BUNDLE'])
resources=app/'Contents/Resources'
source=Path('.build/release/M785Control_M785Core.bundle')
languages=['ja','en','zh-Hans','ko','es','fr','de','pt']
if not source.is_dir():
    raise SystemExit('Missing resource bundle')
shutil.copytree(source, resources/source.name, dirs_exist_ok=True)
for language in languages:
    folder=next((p for p in source.iterdir() if p.name.lower()==(language+'.lproj').lower()),None)
    if folder is None:
        raise SystemExit('Missing language: '+language)
    shutil.copytree(folder, resources/(language+'.lproj'), dirs_exist_ok=True)
    if not (resources/(language+'.lproj/Localizable.strings')).is_file():
        raise SystemExit('Missing catalog: '+language)
p=app/'Contents/Info.plist'
data={
 'CFBundleIdentifier':'com.galaiworks.M785Control',
 'CFBundleName':'M785 Control',
 'CFBundleDisplayName':'M785 Control',
 'CFBundleExecutable':'M785Control',
 'CFBundlePackageType':'APPL',
 'CFBundleShortVersionString':'0.3.3',
 'CFBundleVersion':'11',
 'CFBundleDevelopmentRegion':'ja',
 'CFBundleLocalizations':languages,
 'CFBundleIconFile':'AppIcon',
 'LSMinimumSystemVersion':'14.0',
 'NSHighResolutionCapable':True,
 'NSPrincipalClass':'NSApplication',
}
p.write_bytes(plistlib.dumps(data))
PY
/usr/bin/swift scripts/make-icon.swift .build/AppIcon.iconset
/usr/bin/iconutil -c icns -o "$M785_APP_BUILD_BUNDLE/Contents/Resources/AppIcon.icns" .build/AppIcon.iconset
# 公証に必要なHardened Runtimeを有効化。配布署名にはセキュアタイムスタンプを付ける。
if [[ "$M785_APP_SIGN_IDENTITY" == "-" ]]; then
  /usr/bin/codesign --force --options runtime --sign - --identifier com.galaiworks.M785Control --timestamp=none "$M785_APP_BUILD_BUNDLE"
else
  /usr/bin/codesign --force --options runtime --sign "$M785_APP_SIGN_IDENTITY" --identifier com.galaiworks.M785Control --timestamp "$M785_APP_BUILD_BUNDLE"
fi
/usr/bin/codesign --verify --deep --strict "$M785_APP_BUILD_BUNDLE"
/usr/bin/python3 -E - <<'PY'
import os
from pathlib import Path
target=Path(os.environ['M785_APP_OUTPUT'])
if target.exists() or target.is_symlink():
    raise SystemExit('Output appeared during build; candidate was not published')
target.parent.mkdir(parents=True,exist_ok=True)
Path(os.environ['M785_APP_BUILD_BUNDLE']).rename(target)
Path(os.environ['M785_APP_TEMP_ROOT']).rmdir()
PY
print -r -- "${M785_APP_OUTPUT:A}"
