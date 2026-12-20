#!/usr/bin/env bash
set -euo pipefail
fail() { echo "::error::$*" >&2; exit 1; }

check_source() {
  local expected="" version="" feeds=$1
  case "$GITHUB_REF_NAME" in
    24.10) expected=24.10 ;;
    25.12|main) expected=25.12 ;;
  esac
  if [[ "$REPO_BRANCH" =~ (^|[-_/])v?([0-9]{2}\.[0-9]{2})($|[-_/.]) ]]; then
    version=${BASH_REMATCH[2]}
    if [[ -n "$expected" && "$version" != "$expected" ]]; then
      fail "仓库分支 $GITHUB_REF_NAME 与源码 $REPO_BRANCH 不匹配，请选择 openwrt-$expected"
    fi
    expected=$version
  elif [[ "$REPO_URL" =~ github\.com[:/]immortalwrt/immortalwrt(\.git)?/?$ && -n "$expected" ]]; then
    fail "仓库分支 $GITHUB_REF_NAME 需要 openwrt-$expected，不能使用 $REPO_BRANCH"
  else
    echo "::warning::自定义源码分支 $REPO_BRANCH 不含版本号，仅核对 feeds 中声明的版本"
  fi

  # Check version pins, ignoring comments, commit pins and unrelated third-party branches.
  awk -v expected="$expected" '
    $1 ~ /^src-git(-full)?$/ {
      sub(/\r$/, "")
      split($3, url, ";")
      pin=url[2]
      if (pin ~ /^openwrt-[0-9][0-9]\.[0-9][0-9]$/) {
        sub(/^openwrt-/, "", pin)
        if (!expected) expected=pin
        if (pin != expected) {
          print "::error::feed " $2 " 使用 " pin "，应为 " expected
          bad=1
        }
      } else if (expected && $2 ~ /^(packages|luci|routing|telephony)$/ && pin ~ /^(master|main)$/) {
        print "::error::feed " $2 " 使用 " pin "，应为 openwrt-" expected
        bad=1
      }
    }
    END {exit bad}
  ' "$feeds"
}

# Only require applications and service packages explicitly selected for the image.
# LuCI feature toggles (e.g. *_INCLUDE_*) and modules (=m) are not installed packages.
check_packages() {
  local phase=$1 actual=$2
  awk -v phase="$phase" '
    FILENAME == ARGV[1] {
      sub(/\r$/, "")
      if (/^CONFIG_PACKAGE_(luci-app-[A-Za-z0-9.+-]+|honk|daed|nikki|sing-box|xray-core|mosdns|smartdns|docker|dockerd|appfilter)=y$/) {
        sub(/^CONFIG_PACKAGE_/, ""); sub(/=y$/, ""); wanted[$0]=1
      }
      next
    }
    phase == "config" && /^CONFIG_PACKAGE_.*=y$/ {
      sub(/^CONFIG_PACKAGE_/, ""); sub(/=y$/, ""); delete wanted[$0]
    }
    phase == "manifest" {delete wanted[$1]}
    END {
      for (pkg in wanted) {
        print "::error::" phase " 缺少预选插件或服务 " pkg
        bad=1
      }
      exit bad
    }
  ' .ci-requested.config "$actual"
}

check_config() {
  check_packages config .config
  local opt
  for opt in GRUB_IMAGES GRUB_EFI_IMAGES TARGET_IMAGES_GZIP TARGET_ROOTFS_SQUASHFS TARGET_ROOTFS_EXT4FS; do
    if grep -qxF "CONFIG_$opt=y" .ci-requested.config; then
      grep -qxF "CONFIG_$opt=y" .config || fail "镜像选项未生效 CONFIG_$opt"
    fi
  done
}

check_firmware() {
  local target=$1 prefix fs boot file suffix=.img
  local -a filesystems=() boots=() manifests
  shopt -s nullglob
  manifests=("$target"/*-generic.manifest)
  (( ${#manifests[@]} == 1 )) || fail "应有一份 x86/64 generic 固件包清单"
  [[ -s "${manifests[0]}" ]] || fail "固件包清单为空"
  check_packages manifest "${manifests[0]}"
  prefix=${manifests[0]%.manifest}

  grep -qxF CONFIG_TARGET_ROOTFS_SQUASHFS=y .config && filesystems+=(squashfs)
  grep -qxF CONFIG_TARGET_ROOTFS_EXT4FS=y .config && filesystems+=(ext4)
  grep -qxF CONFIG_GRUB_IMAGES=y .config && boots+=(combined)
  grep -qxF CONFIG_GRUB_EFI_IMAGES=y .config && boots+=(combined-efi)
  grep -qxF CONFIG_TARGET_IMAGES_GZIP=y .config && suffix=.img.gz
  (( ${#filesystems[@]} && ${#boots[@]} )) || fail "配置未选择可用的 combined 镜像"
  for fs in "${filesystems[@]}"; do
    for boot in "${boots[@]}"; do
      file="$prefix-$fs-$boot$suffix"
      [[ -f "$file" && -s "$file" ]] || fail "缺少镜像或镜像为空 $file"
    done
  done
}

case "$1" in
  source) check_source "$2" ;;
  config) check_config ;;
  firmware) check_firmware "$2" ;;
  *) fail "未知校验类型 $1" ;;
esac
