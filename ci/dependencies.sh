#!/usr/bin/env bash
set -euo pipefail
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  ack asciidoc autoconf automake autopoint binutils bison build-essential \
  bzip2 ccache cmake cpio curl device-tree-compiler dwarves fastjar flex gawk gettext \
  gcc-multilib g++-multilib git gperf help2man intltool libc6-dev-i386 \
  libelf-dev libfuse-dev libglib2.0-dev libgmp-dev libltdl-dev libmpc-dev \
  libmpfr-dev libncurses-dev libpython3-dev libreadline-dev libssl-dev libtool \
  make ninja-build p7zip-full patch pkgconf python3 python3-pyelftools \
  python3-setuptools qemu-utils rsync scons squashfs-tools subversion swig \
  texinfo unzip vim wget xsltproc zlib1g-dev zstd
