#!/usr/bin/env bash
set -euo pipefail
jobs=$1
out="$GITHUB_WORKSPACE/ipk-out"
extension=ipk
if grep -qxF CONFIG_USE_APK=y .config; then extension=apk; fi
echo "extension=$extension" >> "$GITHUB_OUTPUT"

# OpenWrt records the source Makefile for each binary package. Multiple
# subpackages (e.g. daed, daed-geoip, daed-geosite) share one compile target.
awk '
  NR == FNR { wanted[$1]=1; next }
  /^Source-Makefile: / { source=$2 }
  /^Package: / && ($2 in wanted) {
    if (source !~ /^package\/.+\/Makefile$/) next
    path=source
    sub(/\/Makefile$/, "", path)
    targets[path]=1
    delete wanted[$2]
  }
  END {
    for (name in wanted) print "::error::找不到源码包 " name > "/dev/stderr"
    if (length(wanted)) exit 1
    for (path in targets) print path "/compile"
  }
' selected.txt tmp/.packageinfo | sort > package-targets.txt
[[ -s package-targets.txt ]]
cat package-targets.txt
make -j"$jobs" prepare
while IFS= read -r target; do
  echo "编译 $target"
  make -j"$jobs" "$target" || make -j1 V=s "$target"
done < package-targets.txt

mkdir -p "$out"
while IFS= read -r pkg; do
  pattern="${pkg}_*.ipk"
  if [[ "$extension" == apk ]]; then pattern="$pkg-[0-9]*.apk"; fi
  mapfile -d '' -t files < <(find bin -type f -name "$pattern" -size +0c -print0)
  if (( ${#files[@]} == 0 )); then
    echo "::error::未找到 $pkg 的 .$extension 文件"
    exit 1
  fi
  cp --parents -- "${files[@]}" "$out/"
done < selected.txt
