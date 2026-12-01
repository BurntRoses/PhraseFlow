#!/bin/bash
# Ordinary updates use Sparkle. Interactive reinstallation is an explicit fallback.
set -euo pipefail
export LC_ALL=C
fail(){ printf '%s\n' "$*" >&2; exit 1; }
mode=install
case "$#:${1:-}" in 0:) ;; 1:--reinstall) mode=reinstall ;; *) fail '用法：install.sh [--reinstall]' ;; esac
[[ $(uname -s) = Darwin ]] || fail '需要 macOS 14 或更高版本。'
major=$(sw_vers -productVersion | cut -d. -f1); (( major >= 14 )) || fail '需要 macOS 14 或更高版本。'
here=$(cd "$(dirname "$0")" && pwd); app='如流.app'; dest='/Applications'
open_installed(){
  local bundle="$1" uid; uid=$(/usr/bin/id -u)
  if [[ "$uid" = 0 || "$(/usr/bin/stat -f %u /dev/console)" != "$uid" ]]; then
    printf '已安装：%s\n登录 Mac 后即可打开如流。\n' "$bundle"; return 0
  fi
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$bundle" || :
  printf '正在打开：%s\n' "$bundle"
  /usr/bin/open "$bundle" || fail "如流已安装，但未能启动。请在访达中打开：$bundle"
}
installed=''; service=''; appid='cn.shengru.dictation'
for d in /Applications "$HOME/Applications"; do
  for bundle in "$d"/*.app; do
    [[ -f "$bundle/Contents/Info.plist" ]] || continue
    id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Contents/Info.plist" 2>/dev/null || true)
    if [[ "$id" = "$appid" ]]; then
      if [[ "$mode" = install ]]; then open_installed "$bundle"; exit 0; fi
      [[ -z "$installed" ]] || fail '找到多份如流。请先在访达中只保留你使用的那一份，再重新安装。'
      [[ ! -L "$bundle" && ! -L "$d" ]] || fail '安装位置是替身或链接，请从实际安装位置操作。'
      installed="$bundle"; dest="$d"
    fi
  done
done
if [[ "$mode" = reinstall ]]; then
  [[ -n "$installed" ]] || fail '未找到已安装的如流。请双击安装镜像中的如流，选择“安装并打开”。'
  [[ -t 0 && $(/usr/bin/id -u) != 0 && $(/usr/bin/stat -f %u /dev/console) = "$(/usr/bin/id -u)" ]] || fail '请在当前登录的 Mac 上双击“重新安装如流.command”，不要使用 sudo。'
  [[ -w "$dest" ]] || fail '当前账户不能替换此处的如流。请使用有安装权限的账户。'
  prior=$(/usr/bin/stat -f '%d:%i' "$installed")
elif [[ ! -w "$dest" ]]; then dest="$HOME/Applications"; mkdir -p "$dest"; fi
url=$(/usr/bin/xmllint --nonet --xpath 'string(/rss/channel/item[1]/enclosure/@url)' "$here/appcast.xml")
[[ "$url" == https://github.com/BurntRoses/shengru/releases/download/*/Shengru.dmg ]] || fail '无法读取发布地址。'
work=$(mktemp -d "${TMPDIR:-/tmp}/shengru-install.XXXXXX"); stage=''; mount="$work/volume"
finish(){ if [[ -d "$mount/$app" ]]; then hdiutil detach "$mount" -quiet || return; fi; rm -rf "$work"; if [[ -n "$stage" ]]; then rm -rf "$stage"; fi; }; trap finish EXIT
# A local source checkout may already contain the matching release image. Work on a private copy and verify it just like a download.
if [[ -f "$here/PhraseFlow.dmg" ]]; then
  printf '正在校验安装镜像…\n'; /bin/cp "$here/PhraseFlow.dmg" "$work/PhraseFlow.dmg"
else
  printf '正在下载如流…\n'; /usr/bin/curl --proto '=https' --proto-redir '=https' -fL --retry 2 "$url" -o "$work/PhraseFlow.dmg"
fi
(cd "$work" && /usr/bin/shasum -a 256 -c "$here/SHA256SUMS") || fail '安装镜像与本版不符，未安装。'
mkdir "$mount"; hdiutil attach "$work/PhraseFlow.dmg" -nobrowse -readonly -mountpoint "$mount" -quiet
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$mount/$app/Contents/Info.plist") = cn.shengru.dictation ]] || fail '安装镜像中的应用不匹配。'
stage=$(mktemp -d "$dest/.shengru-install.XXXXXX"); /usr/bin/ditto "$mount/$app" "$stage/$app"; /usr/bin/codesign --verify --strict --deep --all-architectures "$stage/$app"
# curl is not a Launch Services downloader. Mark the internet download for normal first-launch assessment.
if ! /usr/bin/xattr -p com.apple.quarantine "$stage/$app" >/dev/null 2>&1; then
  /usr/bin/xattr -w com.apple.quarantine "$(printf '0083;%x;PhraseFlow Installer;' "$(date +%s)")" "$stage/$app"
fi
if [[ "$mode" = reinstall ]]; then
  build(){ /usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$1/Contents/Info.plist"; }
  old=$(build "$installed"); new=$(build "$stage/$app")
  [[ "$old" =~ ^[0-9]+$ && "$new" =~ ^[0-9]+$ ]] || fail '无法确认版本，已保留原应用。'
  (( 10#$new >= 10#$old )) || fail '安装包比当前版本旧，已保留原应用。'
  printf '\n已校验安装包。请保存当前听写并退出如流，再选择：\n'
  printf '1  仅重新安装，保留权限\n2  重新安装，重新授权输入监控（右 ⌘）\n3  重新安装，重新授权辅助功能（写入其他应用）\n4  重新安装，重新授权麦克风（录音）\n'
  printf '听写记录、词库和设置均保留。所选权限需再次在系统中允许。\n输入数字后按回车，直接回车取消：'
  IFS= read -r choice || exit 0
  case "$choice" in 1) ;; 2) service=ListenEvent ;; 3) service=Accessibility ;; 4) service=Microphone ;; ''|0) exit 0 ;; *) fail '未选择操作，已取消。' ;; esac
  [[ ! -L "$installed" && $(/usr/bin/stat -f '%d:%i' "$installed") = "$prior" && $(build "$installed") = "$old" ]] || fail '安装位置或版本已变化，未替换。'
  replace=yes
  if [[ -n "$service" && "$old" = "$new" ]] &&
     /usr/bin/cmp -s "$installed/Contents/MacOS/VoiceInput" "$stage/$app/Contents/MacOS/VoiceInput" &&
     /usr/bin/cmp -s "$installed/Contents/_CodeSignature/CodeResources" "$stage/$app/Contents/_CodeSignature/CodeResources" &&
     /usr/bin/codesign --verify --strict --deep --all-architectures "$installed" 2>/dev/null; then
    replace=no
  fi
  # Swap on the same volume, with no interval where the installed path is empty.
  # The old bundle stays inside our private staging directory until cleanup.
  /usr/bin/osascript -l JavaScript - "$appid" "$stage/$app" "$installed" "$replace" <<'JXA'
ObjC.import('AppKit');
ObjC.bindFunction('renamex_np', ['int', ['string', 'string', 'unsigned int']]);
function run(args) {
  if ($.NSRunningApplication.runningApplicationsWithBundleIdentifier(args[0]).count > 0)
    throw Error('如流仍在运行。请退出如流后重试，原应用和权限未改动。');
  if (args[3] === 'yes' && $.renamex_np(args[1], args[2], 2) !== 0) // RENAME_SWAP
    throw Error('未能替换，原应用和权限未改动。');
}
JXA
  if [[ "$replace" = no ]]; then printf '当前已是同一份如流，无需替换应用。\n'
  else printf '已重新安装如流。\n'; fi
  if [[ -n "$service" ]]; then
    if ! /usr/bin/tccutil reset "$service" "$appid"; then
      printf '系统未能清除所选权限。请在系统设置中重新授权。\n' >&2
      open_installed "$installed"; exit 1
    fi
    printf '已清除所选权限的旧记录。请在如流的权限页重新允许；若系统要求，请选择“退出并重新打开”。\n'
  fi
  open_installed "$installed"; exit 0
fi
/bin/mv -n "$stage/$app" "$dest/"; [[ ! -e "$stage/$app" ]] || fail '安装位置已有应用，未覆盖。'
open_installed "$dest/$app"
