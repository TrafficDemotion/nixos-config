# sunshine nightly（2026.1214.917）—— 上游预编译 AppImage 的 Nix 包装。
#
# 为什么不用 nixpkgs 的 sunshine：nixpkgs（含 master）还停在 2026.914.233613，
# 而 wlr screencopy 的 DMA-BUF 泄漏（上游 issue #5810）修复在它之后
# （PR #5764 2026-10-09 合并、#6248 2026-12-10 合并）；2026.914 实测串流 ~81
# 分钟就把 guest 24G RAM + 20G swap 吃光（OOM 时 shmem ≈ 22.7G，进程 RSS 都很小）。
# 2026-12 起上游源码把第三方依赖改成 CPM（configure 阶段联网下载），nixpkgs
# 的构建配方还没跟上，所以这里直接包上游的 AppImage 产物。
#
# AppImage 自带 96 个库（Qt6/curl/openssl/glib 等），二进制 RPATH=$ORIGIN/../lib
# 直接命中；缺的（libstdc++/xcb/X11/zlib/GL 族/freetype/libdrm/libva/wayland/
# libgbm/pipewire 等）由 autoPatchelfHook 指到 nix store。
# 资源目录是编译期相对路径 ./usr/share/sunshine（AppImage 构建把前缀换成 "."），
# 上游 AppRun 就是 cd 到 AppDir 再 exec，所以 wrapper 同样先 cd 再 exec。
{
  lib,
  stdenv,
  fetchurl,
  appimageTools,
  autoPatchelfHook,
  libdrm,
  libva,
  wayland,
  libgbm,
  pipewire,
  libx11,
  libxcb,
  libglvnd,
  zlib,
  gmp,
  libkrb5,
  e2fsprogs,
  freetype,
  harfbuzz,
  fontconfig,
  libgpg-error,
  libICE,
  libSM,
  avahi,
}:

let
  version = "2026.1214.917";
  src = fetchurl {
    url = "https://github.com/SunshineStream/Sunshine/releases/download/v${version}/Sunshine_${version}_x86_64.AppImage";
    hash = "sha256-DUPrfcS+Ae2if6ZhMEr/djGxx6Tf7WK3HmYVpajBu8A=";
  };
  appdir = appimageTools.extract {
    pname = "sunshine-appimage";
    inherit version src;
  };
in
stdenv.mkDerivation {
  pname = "sunshine";
  inherit version;

  dontUnpack = true;

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    stdenv.cc.cc.lib
    libdrm
    libva
    wayland
    libgbm
    pipewire
    libx11
    libxcb
    libglvnd
    zlib
    gmp
    libkrb5
    e2fsprogs
    freetype
    harfbuzz
    fontconfig
    libgpg-error
    libICE
    libSM
  ];

  # avahi 的两个库是 dlopen 出来的（不在 NEEDED 里），RPATH 不会自动带上，
  # 用 autoPatchelfHook 的 runtimeDependencies 把它加进 RPATH。
  runtimeDependencies = [ avahi ];

  buildPhase = "true";

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share" "$out/bin" "$out/lib/udev/rules.d"
    cp -a "${appdir}" "$out/share/sunshine-app"

    cat > "$out/bin/sunshine" <<EOF
    #!${stdenv.shell}
    cd "$out/share/sunshine-app"
    exec ./usr/bin/sunshine "\$@"
    EOF
    chmod +x "$out/bin/sunshine"

    # udev 规则（NixOS 模块会把 cfg.package 塞进 services.udev.packages）
    install -Dm444 "${appdir}/usr/share/sunshine/udev/rules.d/60-sunshine.rules" "$out/lib/udev/rules.d/60-sunshine.rules"

    runHook postInstall
  '';

  meta = {
    description = "Game stream host for Moonlight (upstream AppImage nightly)";
    license = lib.licenses.gpl3Only;
    mainProgram = "sunshine";
    platforms = [ "x86_64-linux" ];
  };
}
