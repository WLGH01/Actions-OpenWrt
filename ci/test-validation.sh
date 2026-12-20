#!/usr/bin/env bash
# Offline regression tests only. No source checkout, make, or firmware needed.
set -euo pipefail
ci=$(cd "$(dirname "$0")" && pwd)
testdir=$(mktemp -d)
trap 'rm -rf -- "$testdir"' EXIT
cd "$testdir"

reject() {
  local reason=$1
  shift
  if bash "$ci/validate.sh" "$@" > result.log 2>&1; then
    echo "Unexpected success: $* ($reason)" >&2
    exit 1
  fi
  grep -qF "$reason" result.log || { cat result.log >&2; exit 1; }
}

export REPO_URL=https://github.com/immortalwrt/immortalwrt
export REPO_BRANCH GITHUB_REF_NAME
for ref in 24.10 25.12 main; do
  GITHUB_REF_NAME=$ref
  REPO_BRANCH=openwrt-25.12
  wrong=openwrt-24.10
  plugin=honk
  filesystems=(squashfs ext4)
  if [[ "$ref" == 24.10 ]]; then
    REPO_BRANCH=openwrt-24.10
    wrong=openwrt-25.12
    plugin=daed
    filesystems=(squashfs)
  fi

  printf 'src-git packages https://example.org/packages;%s\n' "$REPO_BRANCH" > feeds
  echo 'src-git dae https://example.org/dae;kix' >> feeds
  bash "$ci/validate.sh" source feeds
  REPO_BRANCH=$wrong reject "$wrong" source feeds
  echo "src-git luci https://example.org/luci;$wrong" >> feeds
  reject "feed luci" source feeds

  mkdir "$ref"
  prefix="$ref/immortalwrt-x86-64-generic"
  manifest="$prefix.manifest"
  {
    echo CONFIG_TARGET_ROOTFS_SQUASHFS=y
    if [[ "$ref" != 24.10 ]]; then echo CONFIG_TARGET_ROOTFS_EXT4FS=y; fi
    echo CONFIG_GRUB_IMAGES=y
    echo CONFIG_GRUB_EFI_IMAGES=y
    echo CONFIG_TARGET_IMAGES_GZIP=y
    echo CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y
    echo CONFIG_PACKAGE_luci-app-optional=m
    echo "CONFIG_PACKAGE_luci-app-$plugin=y"
    echo "CONFIG_PACKAGE_$plugin=y"
  } > .ci-requested.config
  cp .ci-requested.config .config
  bash "$ci/validate.sh" config
  sed -i "s/^CONFIG_PACKAGE_$plugin=y$/CONFIG_PACKAGE_$plugin=m/" .config
  reject "$plugin" config
  sed '/^CONFIG_GRUB_EFI_IMAGES=/d' .ci-requested.config > .config
  reject GRUB_EFI_IMAGES config
  cp .ci-requested.config .config

  echo "$plugin - 1.0" > "$manifest"
  reject "luci-app-$plugin" firmware "$ref"
  echo "luci-app-$plugin - 1.0" >> "$manifest"
  for fs in "${filesystems[@]}"; do
    for boot in combined combined-efi; do
      echo test > "$prefix-$fs-$boot.img.gz"
    done
  done
  bash "$ci/validate.sh" firmware "$ref"
  for image in "$prefix"-*.img.gz; do
    mv "$image" "$image.bak"
    reject "$image" firmware "$ref"
    : > "$image"
    reject "$image" firmware "$ref"
    mv "$image.bak" "$image"
  done
  echo "PASS $ref"
done
