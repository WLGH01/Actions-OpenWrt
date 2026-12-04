#!/bin/bash
# OpenWrt DIY script part 1: customize feeds before feed update.
# Branch: 25.12 (ImmortalWrt openwrt-25.12, x86_64)
set -e

# Third-party feeds required by the current x86_64 configuration.
sed -i '1i src-git kenzo https://github.com/kenzok8/openwrt-packages' feeds.conf.default
sed -i '2i src-git small https://github.com/kenzok8/small' feeds.conf.default

# 清理自托管 runner 上次构建在 feeds 仓库中留下的本地修改，避免 feeds update 时 git pull 冲突
for d in feeds/*/; do
  if [ -d "$d/.git" ]; then
    git -C "$d" checkout -- . 2>/dev/null || true
    git -C "$d" clean -fd 2>/dev/null || true
  fi
done

./scripts/feeds update -a

# daed, dae and their LuCI apps come from the ImmortalWrt feeds on 25.12.
# Drop the copies bundled in kenzok8/small so the native packages win.
rm -rf feeds/small/daed feeds/small/luci-app-daed feeds/small/daed-geoip feeds/small/daed-geosite
rm -rf feeds/small/dae feeds/small/luci-app-dae
rm -rf feeds/small/luci-app-daede

# 保险：host rust 引导默认强制下载 Rust CI 的预编译 LLVM（ci-artifacts），
# 该产物会被 Rust CI 定期清理，一旦 404 整条 world 直接失败。
# 当前 .config 已不选 ss-rust，rust 不该被编译；这里只防止将来误选后直接崩。
if [ -f feeds/packages/lang/rust/Makefile ]; then
  sed -i 's/--set=llvm.download-ci-llvm=true/--set=llvm.download-ci-llvm=false/' \
    feeds/packages/lang/rust/Makefile
fi

# 25.12 已删除 luci-lib-docker、cgroupfs-mount、boost-system（Boost.System 已改为 header-only），
# 但 kenzok8 的包仍声明这些依赖：编译期只是 WARNING，装 rootfs 时 apk 会直接
# 报 "no such package" 并中断。这里去掉这些悬空依赖。
if [ -f feeds/kenzo/luci-app-dockerman/Makefile ]; then
  sed -i '/+luci-lib-docker/d' feeds/kenzo/luci-app-dockerman/Makefile
  sed -i 's/ +cgroupfs-mount//' feeds/kenzo/luci-app-dockerman/Makefile
fi
for mf in feeds/small/trojan/Makefile feeds/small/trojan-plus/Makefile; do
  [ -f "$mf" ] && sed -i 's/ +boost-system//' "$mf"
done

# Remove conflicting native packages so the selected third-party feed wins.
rm -rf feeds/luci/applications/luci-app-mosdns
rm -rf feeds/packages/net/{alist,adguardhome,mosdns,xray*,v2ray*,sing*,smartdns}
rm -rf feeds/packages/utils/v2dat
rm -rf feeds/packages/lang/golang
git clone --depth=1 --single-branch --branch 1.27 \
  https://github.com/kenzok8/golang feeds/packages/lang/golang

if [ -d "$GITHUB_WORKSPACE/custom-packages" ]; then
  cp -a "$GITHUB_WORKSPACE/custom-packages/." package/
fi
