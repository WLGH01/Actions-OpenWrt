#!/usr/bin/env bash
# Invoked from a single runner job. Only this job's temporary build is disposable.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
mode=${1:?expected firmware or packages}
workspace=${GITHUB_WORKSPACE:?}
base="$HOME/workdir"
fail() { echo "::error::$*" >&2; exit 1; }

[[ "$mode" == firmware || "$mode" == packages ]] || fail "未知编译类型"
git check-ref-format "refs/heads/$REPO_BRANCH" || fail "源码分支名称无效"
[[ "$REPO_BRANCH" != -* ]] || fail "源码分支名称无效"
[[ -s "$workspace/$CONFIG_FILE" && -s "$workspace/$FEEDS_FILE" ]] || fail "找不到配置或 feeds 文件"
if [[ "$mode" == firmware ]]; then
  [[ "$ROOTFS_SIZE" =~ ^[1-9][0-9]*$ ]] || fail "RootFS 大小无效"
else
  [[ -s "$workspace/$PACKAGE_CONFIG" ]] || fail "软件包配置文件不存在或为空"
fi
jobs=${BUILD_JOBS:-}
if [[ -z "$jobs" ]]; then
  threads=$(nproc)
  jobs=$((threads > 2 ? threads - 2 : 1))
fi
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || fail "编译并发数无效"

echo "::group::准备源码 ($REPO_BRANCH)"
mkdir -p "$base/dl"
if [[ "$CLEAN_BUILD" == true ]]; then
  tree=$(mktemp -d "$base/openwrt-clean.XXXXXXXX")
  trap 'rm -rf -- "$tree"' EXIT
else
  # Different repositories, upstream branches and feed definitions must not share a build tree.
  key=$( { printf '%s\0' "$REPO_URL" "$REPO_BRANCH" "$GITHUB_REF_NAME"; cat "$workspace/$FEEDS_FILE"; } | sha256sum)
  tree="$base/openwrt-${key:0:16}"
fi
echo "源码目录 $tree"
if [[ -d "$tree/.git" ]]; then
  [[ "$(git -C "$tree" config --get remote.origin.url)" == "$REPO_URL" ]] || fail "缓存仓库地址不匹配"
  git -C "$tree" fetch --depth=1 origin "+refs/heads/$REPO_BRANCH:refs/remotes/origin/$REPO_BRANCH"
  git -C "$tree" checkout -f -B "$REPO_BRANCH" FETCH_HEAD
else
  git clone --depth=1 --single-branch --branch "$REPO_BRANCH" -- "$REPO_URL" "$tree"
fi
cd "$tree"
git log -1 --oneline
# Keep compiler results and downloads. Regenerate feed links, metadata and image outputs.
rm -rf -- tmp package/feeds
if [[ ! -e dl ]]; then ln -s "$base/dl" dl; fi
echo "::endgroup::"

echo "::group::更新软件源"
cp "$workspace/$FEEDS_FILE" feeds.conf.default
bash "$workspace/diy-part1.sh"
./scripts/feeds update -i
./scripts/feeds install -a
echo "::endgroup::"

echo "::group::应用配置"
cp "$workspace/$CONFIG_FILE" .config
bash "$workspace/ci/configure.sh" "$mode"
bash "$workspace/diy-part2.sh"
echo "::endgroup::"

echo "编译并发数 $jobs"
if [[ "$mode" == packages ]]; then
  bash "$workspace/ci/packages.sh" "$jobs"
  exit 0
fi

echo "::group::下载源码"
for attempt in 1 2 3; do
  if make download -j2; then break; fi
  [[ "$attempt" != 3 ]] || fail "下载源码失败"
  sleep 15
done
echo "::endgroup::"

target=bin/targets/x86/64
if [[ -d "$target" ]]; then
  find "$target" -maxdepth 1 -type f -delete
fi
if ! make -j"$jobs"; then
  echo "::warning::并行编译失败，开始单线程重试"
  make -j1 V=s
fi

# A previous run's images must never make an empty build look successful.
shopt -s nullglob
images=("$target"/*-combined*.img "$target"/*-combined*.img.gz)
(( ${#images[@]} )) || fail "未生成 x86/64 combined 固件"
for image in "${images[@]}"; do
  [[ -s "$image" ]] || fail "镜像为空 $image"
done
mkdir -p "$workspace/firmware"
find "$target" -maxdepth 1 -type f -exec cp -pt "$workspace/firmware/" -- {} +
ls -lh "$workspace/firmware"
