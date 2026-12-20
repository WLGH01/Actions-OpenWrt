#!/usr/bin/env bash
set -euo pipefail
mode=$1
workspace=${GITHUB_WORKSPACE:?}

# 24.10 lists two mutually exclusive LLVM choices. Normalize only the build copy.
if grep -qxF CONFIG_BPF_TOOLCHAIN_HOST=y .config && grep -qxF CONFIG_BPF_TOOLCHAIN_BUILD_LLVM=y .config; then
  sed -i '/^CONFIG_BPF_TOOLCHAIN_HOST=/d; /^CONFIG_USE_LLVM_HOST=/d' .config
fi
if [[ "$mode" == packages ]]; then
  # Replace existing y/m/n entries instead of creating duplicate Kconfig assignments.
  sed -nE 's/\r$//; /^CONFIG_PACKAGE_[A-Za-z0-9_.+-]+=[ym]$/p' "$workspace/$PACKAGE_CONFIG" > selected.config
  [[ -s selected.config ]] || { echo "::error::未选择软件包"; exit 1; }
  awk -F= 'NR == FNR { wanted[$1]=1; next }
    { key=$1; sub(/^# /,"",key); sub(/ is not set$/,"",key); if (!(key in wanted)) print }
  ' selected.config .config > .config.base
  cat .config.base selected.config > .config
else
  # ImmortalWrt renamed the OAF LuCI frontend. Prefer the original if still available.
  if grep -qxF CONFIG_PACKAGE_luci-app-oaf=y .config &&
     ! compgen -G 'package/feeds/*/luci-app-oaf/Makefile' >/dev/null &&
     [[ -f package/feeds/luci/luci-app-appfilter/Makefile ]]; then
    echo "使用上游 OAF 包名 luci-app-appfilter"
    sed -i -e 's/^CONFIG_PACKAGE_luci-app-oaf=/CONFIG_PACKAGE_luci-app-appfilter=/' \
           -e 's/^CONFIG_PACKAGE_luci-i18n-oaf-/CONFIG_PACKAGE_luci-i18n-appfilter-/' .config
  fi
  cp .config .ci-requested.config
  sed -i '/^CONFIG_TARGET_ROOTFS_PARTSIZE=/d' .config
  printf '\nCONFIG_TARGET_ROOTFS_PARTSIZE=%s\n' "$ROOTFS_SIZE" >> .config
fi

# BTF requires full debug information. Honk also uses fentry tracing.
sed -i -E '/^(# )?CONFIG_KERNEL_(DEBUG_INFO(_REDUCED|_BTF)?|FTRACE|FUNCTION_TRACER|DYNAMIC_FTRACE)(=| is not set)/d' .config
cat >> .config <<'CONFIG'

CONFIG_KERNEL_DEBUG_INFO=y
# CONFIG_KERNEL_DEBUG_INFO_REDUCED is not set
CONFIG_KERNEL_DEBUG_INFO_BTF=y
CONFIG_KERNEL_FTRACE=y
CONFIG_KERNEL_FUNCTION_TRACER=y
CONFIG_KERNEL_DYNAMIC_FTRACE=y
CONFIG
make defconfig
for opt in TARGET_x86_64_DEVICE_generic KERNEL_DEBUG_INFO_BTF KERNEL_FUNCTION_TRACER KERNEL_DYNAMIC_FTRACE; do
  grep -qxF "CONFIG_$opt=y" .config || { echo "::error::配置项未生效 $opt"; exit 1; }
done
if [[ "$mode" == firmware ]]; then
  bash "$workspace/ci/validate.sh" config
  grep -qxF "CONFIG_TARGET_ROOTFS_PARTSIZE=$ROOTFS_SIZE" .config || { echo "::error::RootFS 大小未生效"; exit 1; }
  awk 'NR == FNR { actual[$0]=1; next }
    /^CONFIG_PACKAGE_[A-Za-z0-9_.+-]+=[ym]$/ && !($0 in actual) {print "::warning::配置项未生效 " $0}
  ' .config .ci-requested.config
else
  sed -E 's/^CONFIG_PACKAGE_([^=]+)=.*/\1/' selected.config | sort -u > selected.txt
  while IFS= read -r pkg; do
    grep -qxF -e "CONFIG_PACKAGE_$pkg=y" -e "CONFIG_PACKAGE_$pkg=m" .config ||
      { echo "::error::软件包未生效 $pkg"; exit 1; }
  done < selected.txt
fi
