# ImmortalWrt x86_64 云编译

在 [Actions](https://github.com/WLGH01/Actions-OpenWrt/actions/workflows/custom-builder.yml) 中选择 **自定义 OpenWrt 固件编译**，点击 **Run workflow**，再选择仓库分支。源码分支留空即可使用下表中的默认值。

| 仓库分支 | ImmortalWrt 源码 | 包管理器 | 部分预选插件 |
| --- | --- | --- | --- |
| `24.10` | `openwrt-24.10` | opkg / IPK | daed、PassWall、Nikki、HomeProxy |
| `25.12`、`main` | `openwrt-25.12` | apk / APK | Honk、PassWall、Nikki、HomeProxy |

目标是 x86/64 generic，默认 LAN 地址为 `192.168.3.1`，RootFS 分区为 5120 MiB。各分支的完整配置见 [`.config`](.config)，实际打入镜像的软件包以固件中的 `.manifest` 清单为准。

## 自定义固件编译

[自定义工作流](.github/workflows/custom-builder.yml) 使用有 sudo 权限的 Linux 自托管 Runner。源码、feeds、配置、编译和产物上传都在同一个 Job 中完成。并行编译失败会自动使用 `make -j1 V=s` 重试。

| 参数 | 用法 |
| --- | --- |
| `repo_url`、`repo_branch` | 默认使用 ImmortalWrt。切换大版本请直接选择对应仓库分支，确保 feeds 和配置相匹配。 |
| `config_file`、`feeds_file` | 相对于仓库根目录，默认为 `.config` 和 `feeds.conf.default`。 |
| `build_jobs` | 留空使用逻辑 CPU 数减 2，最少 1。也可填写正整数。 |
| `rootfs_size` | RootFS 大小，单位为 MiB。 |
| `upload_release` | 默认勾选，发布到 [Releases](https://github.com/WLGH01/Actions-OpenWrt/releases)。取消勾选仍可下载固件 Artifact。 |

在运行详情的 **Artifacts** 中下载 `custom-openwrt-firmware` 和 `custom-openwrt-build-log`。日志从拉取源码开始记录。检查镜像文件名中的 `combined` 和 `efi`，按启动方式选用对应镜像。

自定义编译按仓库分支、源码地址、源码分支和 feeds 文件内容生成独立的 `~/workdir/openwrt-<哈希>`。实际路径见日志中的“源码目录”。同一目录保留编译缓存，各版本共用 `~/workdir/dl`。首次切换到新流程会重新编译，旧的 `~/workdir/openwrt` 保留。请为不同版本预留磁盘空间。

## 其他工作流

- [OpenWrt 固件编译](.github/workflows/openwrt-builder.yml) 复用相同的自托管编译流程，使用临时源码目录，结束后清理本次临时目录。产物为 `openwrt-firmware` 和 `openwrt-build-log`。
- [单独编译 IPK 或 APK 软件包](.github/workflows/ipk-builder.yml) 在 GitHub 托管的 Ubuntu Runner 上运行。编辑 [ipk.config](ipk.config)，每行填写一个 `CONFIG_PACKAGE_<包名>=m`。工作流根据 OpenWrt 元数据定位源码并合并同一源码的子包目标，核对所选文件后上传 `openwrt-ipk-packages` 或 `openwrt-apk-packages`。独立打包不会改变固件插件选择。
- [源码更新检查](.github/workflows/update-checker.yml) 手动运行时检查所选分支的上游源码。未命中成功记录时调用自定义编译并默认发布 Release。成功记录保存在 Actions 缓存中，缓存失效会重新编译。要启用每日北京时间 04:17 的检查，在仓库 Actions 变量中设置 `OPENWRT_AUTO_BUILD=true`。定时任务只检查默认分支。

## 构建与排查

[构建脚本](ci/build.sh) 先运行 [diy-part1.sh](diy-part1.sh) 更新和调整 feeds，再重建索引、安装 feeds。[配置脚本](ci/configure.sh) 仅修改构建目录内的配置副本，检查 BTF、FUNCTION_TRACER、DYNAMIC_FTRACE 和目标机型。24.10 预设同时选择两种 LLVM 工具链时，固件编译使用源码构建 LLVM。之后运行 [diy-part2.sh](diy-part2.sh) 设置默认 LAN 地址和软件包修补项。

[校验脚本](ci/validate.sh) 会在以下阶段拦截异常，失败时不会发布新固件。

- 获取源码前核对仓库分支、源码版本与 feeds 中的版本号。使用默认源时建议将源码分支留空。自定义仓库分支若不含版本号，只能核对 feeds 中声明的版本。
- `make defconfig` 后及发布前分别核对配置和 `.manifest`，要求预选为 `=y` 的 LuCI 应用和关键服务都在。单独打包的 `=m` 项和插件子选项不作为固件必装包。若上游只有新版 OAF 管理页，构建副本会使用 `luci-app-appfilter` 对应原来的 `luci-app-oaf`。
- 按选定的文件系统、启动方式和压缩格式逐个检查非空镜像。默认 24.10 需要 SquashFS 的 BIOS 和 EFI 两张镜像，25.12 与 main 还需要 EXT4 的 BIOS 和 EFI 镜像，共四张。

遇到问题先查看日志中的缺包名称或镜像路径。其他“配置项未生效”警告可对照 feeds 版本和依赖排查。

## 许可证

[MIT License](LICENSE)
