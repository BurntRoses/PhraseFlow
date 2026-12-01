#!/bin/bash
# Publish the DMG under its immutable tag before pushing the signed feed to main.
set -euo pipefail
(( $# == 3 || ($# >= 4 && $# % 2 == 0) )) || { echo '用法：制作更新清单.command <PhraseFlow.dmg> <发布标签> <输出目录> [上一版镜像 [其他起点的签名清单 镜像]…]' >&2; exit 1; }
img=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); tag=$2; out=$3; tools=${SPARKLE_TOOLS:?请指定 Sparkle 发布工具 bin 目录}; account='cn.shengru.dictation.updates'
[[ $(basename "$img") = PhraseFlow.dmg && "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
here=$(cd "$(dirname "$0")/.." && pwd); feed=${PREVIOUS_FEED:-$here/appcast.xml}
mkdir -p "$out"; t=$(mktemp -d); m="$t/mnt"; old="$t/baseline"; mkdir "$m" "$old"
finish(){ local dir; for dir in "$old" "$m"; do if [[ -d "$dir/如流.app" ]]; then hdiutil detach "$dir" -quiet || return; fi; done; rm -rf "$t"; }; trap finish EXIT
hdiutil verify -quiet "$img"; hdiutil attach "$img" -readonly -nobrowse -mountpoint "$m" -quiet
bundle="$m/如流.app"; codesign --verify --deep --strict --all-architectures "$bundle"
readkey(){ /usr/libexec/PlistBuddy -c "Print $1" "$bundle/Contents/Info.plist"; }
[[ $(readkey CFBundleIdentifier) = cn.shengru.dictation && $("$tools/generate_keys" --account "$account" -p) = "$(readkey SUPublicEDKey)" ]] || { echo '更新签名与这份应用不一致。' >&2; exit 1; }
# Once a Developer ID build has shipped, an update built in a fresh folder must still satisfy its identity.
# Release machines can supply the previous distribution bundle; the canonical local installation is the default.
previous=${PREVIOUS_APP:-/Applications/如流.app}
if [[ -n ${PREVIOUS_APP:-} ]] && [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$previous/Contents/Info.plist" 2>/dev/null || :) != cn.shengru.dictation ]]; then echo '指定的文件不是上一版如流，未生成更新清单。' >&2; exit 1; fi
if [[ -d "$previous" && $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$previous/Contents/Info.plist") = cn.shengru.dictation ]] &&
   codesign --verify --strict --all-architectures -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$previous" 2>/dev/null; then
  dr=$(codesign -d -r- "$previous" 2>&1 | sed -nE 's/^([#] )?designated => //p')
  [[ -n $dr ]] && codesign --verify --strict --all-architectures -R="$dr" "$bundle" || { echo '新版与上一版的开发者签名不一致，未生成更新清单。' >&2; exit 1; }
fi
v=$(readkey CFBundleVersion); short=$(readkey CFBundleShortVersionString); os=$(readkey LSMinimumSystemVersion); [[ $v =~ ^[0-9]+$ && $short =~ ^[0-9.]+$ && $os =~ ^[0-9.]+$ ]] || exit 3
sig=$("$tools/sign_update" --account "$account" -p "$img"); "$tools/sign_update" --account "$account" --verify "$img" "$sig"
size=$(stat -f%z "$img"); date_rfc=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')
[[ "$tag" == "v$short" ]] || { echo '发布标签与应用版本不一致。' >&2; exit 2; }
delta_xml=''; mkdir "$t/assets"
add_baseline(){
  local feed=$1 baseline=$2 src srcshort oldurl prev pl dr patch patchsig small sparklen restored
  # A rebuilt or locally thinned bundle is not the base users received. Verify the archived release against its signed feed.
  "$tools/sign_update" --account "$account" --verify "$feed"
  field(){ /usr/bin/xmllint --nonet --xpath "string(/rss/channel/item[1]/$1)" "$feed"; }
  src=$(field '*[local-name()="version"]'); srcshort=$(field '*[local-name()="shortVersionString"]'); oldurl=$(field 'enclosure/@url')
  [[ $src =~ ^[1-9][0-9]*$ && $srcshort =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && ( $oldurl == "https://github.com/BurntRoses/shengru/releases/download/v$srcshort/PhraseFlow.dmg" || $oldurl == "https://github.com/BurntRoses/shengru/releases/download/v$srcshort/Shengru.dmg" ) ]] || exit 3
  (( src < v )) || { echo '新版构建编号须高于旧版。' >&2;exit 3; }
  if [[ -z $baseline ]]; then
    local filename=PhraseFlow.dmg
    [[ $srcshort != 1.1.2 ]] || filename=Shengru.dmg
    baseline="$t/previous.dmg"; curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "https://github.com/BurntRoses/PhraseFlow/releases/download/v$srcshort/$filename" -o "$baseline"
  fi
  [[ $(stat -f%z "$baseline") == "$(field 'enclosure/@length')" ]] || exit 3
  "$tools/sign_update" --account "$account" --verify "$baseline" "$(field 'enclosure/@*[local-name()="edSignature"]')"
  hdiutil attach "$baseline" -readonly -nobrowse -mountpoint "$old" -quiet
  prev="$old/如流.app"; pl="$prev/Contents/Info.plist"
  [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$pl") == "$src" && $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$pl") == cn.shengru.dictation ]] || exit 3
  codesign --verify --deep --strict --all-architectures "$prev"
  if codesign --verify -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$prev" 2>/dev/null; then
    dr=$(codesign -d -r- "$prev" 2>&1 | sed -nE 's/^([#] )?designated => //p'); [[ -n $dr ]] && codesign --verify --all-architectures -R="$dr" "$bundle" || exit 3
  fi
  restored="$t/restored-$src.app"; [[ ! -e "$restored" ]] || { echo "重复的起始版本：$src" >&2;exit 3; }
  patch="PhraseFlow-$src-$v.delta"; "$tools/BinaryDelta" create "$prev" "$bundle" "$t/$patch"
  patchsig=$("$tools/sign_update" --account "$account" -p "$t/$patch"); "$tools/sign_update" --account "$account" --verify "$t/$patch" "$patchsig"
  "$tools/BinaryDelta" apply "$prev" "$restored" "$t/$patch"
  codesign --verify --deep --strict --all-architectures "$restored"; /usr/sbin/mtree -c -k type,mode,link,sha256digest -p "$bundle" >"$t/tree"; /usr/sbin/mtree -f "$t/tree" -p "$restored"
  small=$(stat -f%z "$t/$patch"); echo "已还原并核对：${src} → ${v}，补丁 ${small} 字节，完整包 ${size} 字节。"
  # Clients through build 32 explicitly reject delta file names in their user driver.
  if (( src >= 33 && small < size )); then
    sparklen=$(stat -L -f %z "$prev/Contents/Frameworks/Sparkle.framework/Sparkle")
    delta_xml+="<enclosure url=\"https://github.com/BurntRoses/shengru/releases/download/$tag/$patch\" type=\"application/octet-stream\" length=\"$small\" sparkle:deltaFrom=\"$src\" sparkle:deltaFromSparkleExecutableSize=\"$sparklen\" sparkle:edSignature=\"$patchsig\"/>"; mv "$t/$patch" "$t/assets/"
  else echo '该起始版本使用完整更新。'; fi
  hdiutil detach "$old" -quiet
}
if [[ -f $feed ]]; then add_baseline "$feed" "${4:-}"
elif (( $# >= 4 )); then echo '缺少上一版的签名清单。' >&2; exit 3; fi
if (( $# >= 4 )); then shift 4; while (( $# )); do add_baseline "$1" "$2"; shift 2; done; fi
# Builds through 36 pin the former repository path; GitHub redirects it to PhraseFlow.
# Builds before 21 also pin the former filename. Offer those clients the signed build 33 first.
notes=$(readkey PhraseFlowReleaseNotes | sed 's/\&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
cat >"$t/appcast.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
 <channel><title>如流 · PhraseFlow</title><link>https://github.com/BurntRoses/PhraseFlow</link><description>macOS</description>
  <item><title>如流 $short</title><pubDate>$date_rfc</pubDate>
   <sparkle:version>$v</sparkle:version><sparkle:shortVersionString>$short</sparkle:shortVersionString><sparkle:minimumUpdateVersion>21</sparkle:minimumUpdateVersion><sparkle:minimumSystemVersion>$os</sparkle:minimumSystemVersion>
   <description sparkle:descriptionFormat="plain-text">$notes</description>
   <enclosure url="https://github.com/BurntRoses/shengru/releases/download/$tag/PhraseFlow.dmg" type="application/octet-stream" length="$size" sparkle:edSignature="$sig"/>
${delta_xml:+   <sparkle:deltas>$delta_xml</sparkle:deltas>}
  </item>
  <item><title>如流 1.1.2</title><sparkle:version>33</sparkle:version><sparkle:shortVersionString>1.1.2</sparkle:shortVersionString><sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
   <enclosure url="https://github.com/BurntRoses/shengru/releases/download/v1.1.2/Shengru.dmg" type="application/octet-stream" length="157412298" sparkle:edSignature="45VxgS+ynANPnVyaFsnF3A+gchs8tVR56jQoRAsBnJpvmYx2OK1v6W6y6Rp8K/va1iOuDl6vcYAeJJObgGa8AQ=="/>
  </item>
 </channel>
</rss>
XML
"$tools/sign_update" --account "$account" "$t/appcast.xml"; "$tools/sign_update" --account "$account" --verify "$t/appcast.xml"; (cd "$(dirname "$img")" && shasum -a 256 PhraseFlow.dmg) > "$t/SHA256SUMS"
for patch in "$t/assets/"*.delta; do if [[ -f $patch ]]; then mv "$patch" "$out/"; fi; done
mv "$t/SHA256SUMS" "$t/appcast.xml" "$out/"
