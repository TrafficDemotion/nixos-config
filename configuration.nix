# /etc/nixos/configuration.nix —— 系统级配置
#
#   重建：    sudo nixos-rebuild switch --flake /etc/nixos#nixos
#   只试不切：sudo nixos-rebuild test   --flake /etc/nixos#nixos
#   回滚：    sudo nixos-rebuild switch --rollback（或启动菜单里选上一代）
#
# 目录：flake.nix 入口 / configuration.nix 系统 / home.nix 用户（kitty 配色、Caelestia 设置）
#       hypr/hyprland.lua = Hyprland 配置；edid/ = 软件假负载用的显示器 EDID
#       hardware-configuration.nix 自动生成，不要手改

{ config, lib, pkgs, inputs, ... }:
{
  imports = [ ./hardware-configuration.nix ./kernelsu-waydroid/default.nix ./rclone-alist.nix ];

  # Sunshine 用一个本地 vendored 的包定义（./pkgs/sunshine.nix）升到上游
  # v2026.910.221003：nixpkgs 26.05 与 unstable 都还停在 2026.516，而那个版本的
  # wlr 抓屏会以 ~1 GB/min 泄漏 dma-buf 内存（实测：连上客户端约 4 分钟后 guest
  # 内存见底、Hyprland 在 screencopy 路径 SEGV 进 safe mode；停掉 sunshine 进程
  # 内存立刻全回来）。新版含 2026-06 的 wlroots DMA-BUF modifier 修复与后续两个
  # 泄漏修复。用 unstable 的包集来 callPackage，保证 Qt6/cmake 等依赖够新。
  # 回滚：删掉下面这个 overlays 即可回到 nixpkgs 自带的 Sunshine。
  nixpkgs.overlays = [
    (final: prev: {
      # 2026-12-12：改用上游原生包（nixpkgs 2026-12-11 的 rev，见 flake.nix 的
      # nixpkgs-sunshine input）。原 vendored 包 ./pkgs/sunshine.nix 因为上游删了
      # v2026.910.221003 tag 已无法 fetch；该文件现已不再被引用（可从 git 历史恢复）。
      sunshine = inputs.nixpkgs-sunshine.legacyPackages.${pkgs.stdenv.hostPlatform.system}.sunshine;
      # gamescope：同样借 unstable 的包（只为这一个包，不动系统 nixpkgs）。
      # 原因：26.05 钉在 3.16.23（2026-04 的 tag），缺上游 PR #2246 对 SDLBackend 的修复
      # ⇒ 关窗时必 SIGABRT（~CSDLBackend 里 m_SDLThread 是 joinable std::thread，析构即
      # terminate；栈 ~CSDLBackend ← IBackend::Set ← steamcompmgr_exit），systemd 因此把
      # 「关窗」当成 failure；unstable（flake.lock 那个 rev）已是 3.16.28。
      # 实测：这 79 个依赖路径全部命中 cache.nixos.org，无需本地编译。
      # 回滚：删掉下面这一行即可回到系统 nixpkgs 的 3.16.23。
      gamescope = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.gamescope;
    })
  ];

  # ═══════════════════════ 启动 / 内核 / 硬件 ═══════════════════════

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # 直通的 Intel 核显（Alder Lake-S）不在 initrd 里加载：i915 等真正根分区挂好后再初始化，
  # 这样它就能从系统固件目录读到下面那份 EDID；放 initrd 里的话固件也得跟着塞进 initrd，没必要。
  # 注：这里原本还有 boot.kernelModules = [ "uinput" ]，那是给 Sunshine 造虚拟键鼠用的；
  # 2026-09-11 起 NixOS 不再当串流主机，已删（要恢复的话 Sunshine 的 NixOS 模块自己不加载
  # uinput 模块 —— 得把这行加回来，见下面 services.sunshine 那段注释）。

  # uinput：2026-10-05 起给 evsieve 造「虚拟 Xbox 手柄」用（现在只剩「左 Super → Guide」一条）。
  # 这个模块会建 uinput 组并给 /dev/uinput 授权
  # （GROUP=uinput MODE=0660），paan 加进该组见下面 users.users.paan.extraGroups。
  hardware.uinput.enable = true;

  # evsieve：把键盘的 左 Super 复制成「虚拟 Xbox 手柄」的 Guide（btn:mode）= 流里的「steam 键」。
  # ⚠️ 2026-10-05 曾把 方向键/Enter/Esc 也复制成 d-pad / A / B；**2026-10-07 撤掉**，原因：
  #   本服务故意**不 grab**（要保证本地键盘照常可用），于是每次按键会走两路（原键盘 + 虚拟手柄），
  #   而 Steam 的库两路都吃 ⇒ 按一次方向键走两格（ChimeraOS 上先发现，Wolf 主机上复现；
  #   实测 stop 本服务后只走一格）。Steam 客户端本身就认键盘的方向键 / Enter / Esc，
  #   所以镜像那六个键没必要 —— 留着只会让每一次导航都翻倍。
  # ⚠️ **但撤掉镜像后手柄就失效了**（20:5x 实测）：evsieve 只给输出设备声明**被 --map 真正写到**的能力
  #   （下面那串 --output 能力列表只是"过滤器"，不会凭空造出能力）⇒ 设备只剩 BTN_MODE，
  #   内核的 js 节点消失、Moonlight/SDL 不再把它当手柄上报 ⇒ guest 里没有手柄 ⇒ 按 Super 叫不出 Steam 菜单。
  #   **解法**：用键盘上不存在的 **F13–F18 当"哑键"**把 dpad/面键的能力补回来 ——
  #   能力回来了（设备重新被识别为手柄），而没有任何真实按键会触发它们
  #   （K380 没有 F13+；万一将来某把键盘能发 F13，后果也只是流里多一个手柄按键）。
  #   ⚠️ 代价：这样**游戏内**就不能再用手柄 dpad/AB 在 Steam 侧栏里导航了（要那个能力就得改成
  #   "evsieve 抓住键盘、再把除方向键/Enter/Esc 外的键原样重发"，那样本地方向键会失效）。
  # 跑成系统服务（root）：用户服务拿不到 /dev/uinput 写权限（uinput 组要重新登录才进会话），
  # root 服务免掉组/ACL/重登这一整类问题。
  # ⚠️ 两个稳定设备路径由下面 services.udev.extraRules 建；键盘没连上时 evsieve 会退出并被
  # Restart 拉起（每 5 秒一次，只刷日志），连上后自动开始工作。
  # 2026-10-11 修复「Windows 串流端 Win 键要按两次」：Guide 脉冲延迟 0.5s 发放
  #（--delay btn:mode period=0.5）——Win 键按压先走完、Guide 后到，不再打扰。
  systemd.services.evsieve-pad = {
    description = "evsieve: keyboard -> virtual Xbox pad (Moonlight gamepad forwarding)";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = ''${pkgs.evsieve}/bin/evsieve --input /dev/input/kbd-k380 --input /dev/input/kbd-atk --map key:leftmeta btn:mode --map key:f13 btn:dpad_up --map key:f14 btn:dpad_down --map key:f15 btn:dpad_left --map key:f16 btn:dpad_right --map key:f17 btn:south --map key:f18 btn:east --delay btn:mode period=0.5 --output name="Xbox 360 Controller" btn:south btn:east btn:north btn:west btn:dpad_up btn:dpad_down btn:dpad_left btn:dpad_right btn:start btn:select btn:mode btn:tl btn:tr btn:thumbl btn:thumbr abs:x:-32768..32767 abs:y:-32768..32767 abs:rx:-32768..32767 abs:ry:-32768..32767'';
      Restart = "always";
      RestartSec = 5;
    };
  };

  # ── 软件假负载（不买 EDID 假插头）────────────────────────────
  # 把实机 AOC Q24G50F 的 EDID 当固件喂给内核，让 i915 认为 HDMI-A-1 上永远接着这台显示器：
  #   * 内核控制台 / SDDM greeter / Hyprland / Sunshine 始终有输出
  #     （不再需要开机后进 tty 手动 start-hyprland，也不用每次手建 headless 虚拟屏）
  #   * 那个口一直对外输出 2560x1440 信号 → 显示器线插上去直接出画面，
  #     不依赖“直通核显的 HPD 中断进不了 guest”这个坑
  # EDID 是从 Windows 侧注册表 dump 出来的真实数据（256 字节，含 CTA 扩展块）。
  boot.kernelParams = [
    "ibt=off"
    "drm.edid_firmware=HDMI-A-1:edid/aoc-q24g50f.bin"
    # video=...e：开机时就把 HDMI-A-1 强制置为「已连接」。
    # 必须两条一起用：连接器处于 disconnected 时 i915 根本不去读 EDID，
    # 那份固件 EDID 就永远轮不到（实测：光有 edid_firmware 时该口状态仍是 disconnected）。
    "video=HDMI-A-1:2560x1440@60e"
    # memmap=74M$0x4e000000：把宿主 BIOS 给核显预留的 DVMT 区（宿主 DMAR 里报的 RMRR
    # 0x4e000000–0x527fffff，恰好 74 MiB）从 guest 的可用内存里摘掉。
    # 原因：vfio/QEMU 不给这一段在 IOMMU 里建映射，而 guest 内核把它当普通 System RAM
    # （/proc/iomem: 00100000-7b68afff）用；i915 的 buffer 一旦落在那里，核显 DMA 就被
    # IOMMU 中止 → 显示引擎断流：FIFO underrun（屏幕纯色+顶部频闪），严重时
    # flip_done timed out（画面定格、鼠标不动）。详见 ~/notes/nixos-display-freeze-20260914-rmrr.md
    # ⚠️ 以后若改宿主 BIOS 的显存(DVMT)大小，RMRR 范围会变，这里的数值要按新的重算。
    "memmap=74M$0x4e000000"
    # i915.enable_dsb=0：2026-10-22 起核显的 DSB（Display State Buffer，硬件卸载提交缓冲）
    # 引擎卡在硬件层 —— 每次原子提交都超时（`[CRTC:88:pipe A] DSB 0 is busy` /
    # `flip_done timed out` / `commit wait timed out`）⇒ 合成器无法 modeset，
    # 屏幕「有信号但全黑」。sysfs 驱动重载与宿主 warm reset 都清不掉（实测），
    # 只有关掉 DSB 能绕开：提交改走直接 MMIO 写，画面与功能无损失（内核会被 taint）。
    # 判据：`sudo dmesg -T | grep -cE "DSB 0 is busy|flip_done timed out"` = 0。
    # 若日后整机彻底断电（AC 断开）后 DSB 恢复正常，可删掉这一行再重建。
    "i915.enable_dsb=0"
  ];
  hardware.firmware = [
    (pkgs.runCommandLocal "edid-aoc-q24g50f" { } ''
      install -Dm644 ${./edid/aoc-q24g50f.bin} $out/lib/firmware/edid/aoc-q24g50f.bin
    '')
  ];

  # 固件（i915 的 DMC/HuC/GuC 等）。不开这个内核会一直报
  # i915/adls_dmc_ver2_01.bin、i915/tgl_guc_70.bin -ENOENT，DMC/GuC 全废。
  hardware.enableRedistributableFirmware = true;

  # 图形栈 + 核显硬件编解码（VA-API / QSV：mpv、Firefox、Sunshine 都用）
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      intel-media-driver # VA-API (iHD)
      vpl-gpu-rt # oneVPL GPU runtime（ADL 及更新）
      intel-compute-runtime # OpenCL
    ];
  };

  services.qemuGuest.enable = true; # QEMU guest agent

  # ── 禁止系统睡眠：VM 里挂起 = 假死 ──────────────────────────
  # PVE 虚拟机进 s2idle 后没有可用的唤醒源，挂起即永久假死：内存不释放、
  # 核显无输出、网络不通，只能在 PVE 控制台硬重启。
  # 2026-09-11 两次卡死都来自 Caelestia 的 idle 挂起（源头已在 home.nix 里去掉），
  # 这里再加一道硬闸：任何来源的 suspend 请求都被拒绝。
  # ── 锁屏：用 Caelestia 自带的（2026-09-11 真因已查明并修复）──────────
  # "每次锁屏必崩" 的原因不是 Caelestia 本身，而是 Hyprland 里的孤儿 ext-session-lock
  # （quickshell issue #1054：上次崩溃时没释放的锁会让之后每次锁屏都 FATAL abort，
  #   而 abort 本身又在制造新孤儿锁 —— 自我强化）。重启一次图形会话清除后即恢复正常。
  # 曾临时用 programs.hyprlock 顶替，它还会连带给 hypridle 装 unit（hypridle 没有
  # ~/.config/hypr/hypridle.conf，启动即 abort），现已移除。
  # ⚠️ 绝不要在锁屏状态下重启 caelestia / display-manager —— 那正是制造孤儿锁的方式。

  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernate = "no";
    AllowSuspendThenHibernate = "no";
    AllowHybridSleep = "no";
  };

  # 机器上没有 swap 设备，加压缩内存交换，避免 OOM
  zramSwap.enable = true;

  # 无磁盘 swap 时 3.8G 内存扛不住从源码编译（quickshell 那次就被 OOM killer 杀了）。
  # 2026-10-15 起 swap 迁到独立 8G 小盘（sata1）的裸设备上：btrfs swapfile
  # 与内核页损坏（Bad page state）类问题相关，改用非 btrfs 裸盘规避。
  swapDevices = [ { device = "/dev/disk/by-id/ata-QEMU_HARDDISK_QM00015"; } ];

  # btrfs 每月自动 scrub
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/" ];
  };

  # 2026-10-24：/home 的文件级兜底 = btrfs 时间线快照。
  # 起因：yazi 的 d 改成永久删除（为了不在 NAS 的 CIFS 共享里生成 .Trash-1000），
  # 本地误删就没了回收站兜底；快照与应用无关，删完几小时后想起来仍能捞回。
  # 用法：
  #   snapper -c home list                      # 列出快照（paan 免 sudo）
  #   ls /home/.snapshots/<N>/snapshot/paan     # 直接浏览（嵌套子卷，不需要挂载）
  #   snapper -c home undochange <N>..0 /home/paan/xxx   # 单文件还原
  # ⚠️ 首次启用要先手动建子卷（模块只写 /etc/snapper/configs，不建 .snapshots，
  #    否则 snapper create 报 "IO Error (open failed path:/home/.snapshots)"）：
  #      sudo btrfs subvolume create /home/.snapshots && sudo chmod 750 /home/.snapshots
  # 代价：被删的文件只要还被任何快照引用就不释放空间，空间由下面的 LIMIT 控制。
  # 回滚：删掉这一整段 + rebuild（已生成的快照会留在 /home/.snapshots，需手动 btrfs subvolume delete）。
  services.snapper = {
    configs.home = {
      SUBVOLUME = "/home";
      ALLOW_USERS = [ "paan" ];
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = "12";
      TIMELINE_LIMIT_DAILY = "7";
      TIMELINE_LIMIT_WEEKLY = "0";
      TIMELINE_LIMIT_MONTHLY = "0";
      TIMELINE_LIMIT_YEARLY = "0";
    };
  };

  # ═══════════════════════════ 网络 ═══════════════════════════

  networking.hostName = "nixos";
  networking.networkmanager.enable = true;
  # 不要再开 networking.wireless：那是 wpa_supplicant 直管，和 NetworkManager 抢网卡

  # ════════════════════ Waydroid（Android 容器）════════════════════
  # 用 NixOS 官方模块（nixos/modules/virtualisation/waydroid.nix），不引第三方 flake。
  # 模块负责的部分：装 waydroid 包 + 启 waydroid-container.service（D-Bus 的
  # id.waydro.Container）、virtualisation.lxc.enable、把 waydroid0 加进防火墙信任
  # 接口、写 /etc/gbinder.d/waydroid.conf、加 psi=1 内核参数。
  #
  # 内核侧这台机器已经就绪，**不需要额外内核模块**（模块本身也不会去 modprobe
  # binder_linux）：NixOS 自带内核 CONFIG_ANDROID_BINDER_IPC=y +
  # CONFIG_ANDROID_BINDERFS=y —— binder 是内建的，系统里没有 binder_linux 这个
  # 模块，/proc/filesystems 里就有 `binder`，waydroid 自己 mount -t binder 到
  # /dev/binderfs、创建 anbox-binder{,-vndbinder,-hwbinder} 再软链到 /dev/。
  # 其余前置条件实测都已满足：CONFIG_MEMFD_CREATE=y（不需要 ashmem）、
  # /dev/dri/card0 与 renderD128 存在、cgroup2、user namespace 可用。
  #
  # 镜像不进 Nix 声明：首次必须跑一次 `sudo waydroid init`（从 ota.waydro.id 拉
  # lineage-20 VANILLA system ~840 MB + MAINLINE vendor ~180 MB，解到
  # /var/lib/waydroid/），属运行期状态，和 ~/.local/state 那类一样不随回滚。
  virtualisation.waydroid.enable = true;

  # ⚠️ 必须显式指定 nft 版包：NixOS 自带内核**没有编 legacy iptables**
  # （ip_tables / iptable_nat / iptable_filter 这些模块一个都不存在），而
  # waydroid 的 waydroid-net.sh 会**优先挑 PATH 里的 `iptables-legacy`**
  # （上游脚本第 35 行 `IPTABLES_BIN="$(command -v iptables-legacy)"`），
  # nixpkgs 的 iptables 包恰好把它注入进 PATH —— 结果是启动 session 时
  # `iptables v1.8.13 (legacy): can't initialize iptables table 'filter':
  # Table does not exist (do you need to insmod?)` → `Failed to setup waydroid-net.`
  # → session 起不来、waydroid0 网桥建不出来。
  # nixpkgs 的选包判据是 config.networking.nftables.enable（本机 false，于是默认给了
  # iptables 版），但本机防火墙链路实际早就走 nf_tables（`iptables -V` = nf_tables），
  # 所以这里直接换掉：waydroid-nftables 就是官方
  # `waydroid.override { withNftables = true }`（build 时 USE_NFTABLES=1，脚本改用 nft）。
  virtualisation.waydroid.package = pkgs.waydroid-nftables;
  # KernelSU-Next 宿主侧（声明式，见 kernelsu-waydroid/default.nix）
  services.kernelsu-waydroid.enable = true;

  # ⚠️ 容器网络必须显式给地址（否则 Android 完全出不了网）。
  # 镜像自带的 /vendor/bin/waydroid-init（由 /vendor/etc/init/waydroid-init.rc 的
  # `on post-fs-data` 触发，每次 Android 启动跑一次）会**读 /proc/net/route 推导**
  # Android 的以太网配置，写进 /data/misc/ethernet/ipconfig.txt 和
  # /data/misc/apexdata/com.android.tethering/misc/ethernet/ipconfig.txt。
  # 而 Waydroid 1.6.3 的 tools/helpers/lxc.py **不写 lxc.net.0.ipv4.***，
  # 容器启动时既没地址也没路由 → 推导失败 → 回退到硬编码的
  # `172.16.0.2/16` + 网关 `172.16.0.1`（该网段根本没有网关；宿主的 masquerade 也
  # 只覆盖 192.168.240.0/24）→ 容器彻底没网：microG 连不上 Google、Aurora 说离线、
  # app 内登录失败，而宿主侧一切正常。
  # 所以每次容器启动前，把静态地址补进 lxc 配置，让 waydroid-init 每次都能推导出正确结果。
  # 容器 config 每次由 session 重写，因此必须挂在 preStart —— 与 KernelSU 的 hook
  # 注册同一个时机（见 kernelsu-waydroid/default.nix）。
  systemd.services.waydroid-container.preStart = lib.mkAfter ''
    cfg=/var/lib/waydroid/lxc/waydroid/config
    if ! grep -q '^lxc.net.0.ipv4.address' "$cfg"; then
      sed -i '/^lxc.net.0.link = waydroid0$/a lxc.net.0.ipv4.address = 192.168.240.112/24' "$cfg"
      sed -i '\|^lxc.net.0.ipv4.address = 192.168.240.112/24$|a lxc.net.0.ipv4.gateway = 192.168.240.1' "$cfg"
    fi
  '';

  # ⚠️ 容器内 Android 解析不了内网专有域名（truenas.internal / *.lan 报 UnknownHostException）。
  # 根因：镜像的 /vendor/bin/waydroid-init 每次 Android 启动都会重写
  # /data/misc/ethernet/ipconfig.txt 与 apexdata 里那份，静态配置里 DNS **硬编码 8.8.8.8**
  # （strings /vendor/bin/waydroid-init 里就有这个字面量）；而 *.internal / *.lan 的 A 记录
  # 只存在于 OpenWrt 的 AdGuard Home ⇒ 公网域名能解析、内网域名一律 NXDOMAIN。
  # 另外 Android 16 的 Private DNS 自动模式会把 8.8.8.8 验证通过、改走 DoT/853，
  # 会绕过任何只处理 53 端口的做法（现象：busybox nslookup 通了、netd 仍 UnknownHostException）。
  # 处置：宿主侧把容器的 DNS 流量重定向到 waydroid0 自己的 dnsmasq（192.168.240.1:53，
  # 它再转发给内网 AdGuard）；853 送到没有监听的端口，让 DoT 立刻失败、回落明文 DNS。
  # 好处：与 Android 侧那份被写死的 DNS 地址无关，容器重启后依然有效，不再依赖手工改 ipconfig.txt。
  # 先 -D 再 -A 是幂等写法（防火墙 reload 不会整体清空 nat PREROUTING）。
  # 验证（容器内）：ping truenas.internal → 192.168.2.120；ping www.baidu.com 正常。
  networking.firewall.extraCommands = lib.mkAfter ''
    iptables -w -t nat -D PREROUTING -i waydroid0 -p udp --dport 53 -j DNAT --to-destination 192.168.240.1:53 2>/dev/null || true
    iptables -w -t nat -A PREROUTING -i waydroid0 -p udp --dport 53 -j DNAT --to-destination 192.168.240.1:53
    iptables -w -t nat -D PREROUTING -i waydroid0 -p tcp --dport 53 -j DNAT --to-destination 192.168.240.1:53 2>/dev/null || true
    iptables -w -t nat -A PREROUTING -i waydroid0 -p tcp --dport 53 -j DNAT --to-destination 192.168.240.1:53
    iptables -w -t nat -D PREROUTING -i waydroid0 -p tcp --dport 853 -j DNAT --to-destination 192.168.240.1:853 2>/dev/null || true
    iptables -w -t nat -A PREROUTING -i waydroid0 -p tcp --dport 853 -j DNAT --to-destination 192.168.240.1:853
  '';

  # ═══════ Android 侧 root = KernelSU-Next（声明式，宿主侧由 kernelsu-waydroid/ 提供）═══════
  # 2026-09-29：root 从 Kitsune Mask（Magisk Delta 26.3.1）换成 KernelSU-Next。
  # 换的原因：Kitsune 那套是 **Android 系统层注入**（overlay 的
  # system/etc/init/bootanim.rc + /data/adb/magisk），装完还得手工 chmod 755，而且
  # Zygisk 只有 canary 版才真能注入 app 进程（稳定版只进 system_server，管理器永远
  # 显示未激活）；KSU-Next 走 waydroid 专用外挂模块
  # （incapdns/KernelSU-Next-Waydroid 的 kernelsu.ko，**不重编宿主内核**）。
  # 现状（全部由 kernelsu-waydroid/default.nix 声明，本文件只开 enable）：
  #   * ko 按当前内核现编；lxc 的 pre-start hook 在容器起来前用 modloader 装载；
  #     卸载走 kernelsu-waydroid-unload unit + timer；
  #   * Magisk 那套（overlay 的 bootanim.rc / magisk / sbin、/data/adb/magisk）已删除，
  #     /data/adb/modules/* 被 KSU 原样复用（Iconify 等 overlay 仍然生效）；
  #   * Zygisk 用 Zygisk Next 1.5.0（两个 zygote 都注入 ✓），Xposed 用 Vector 2.2
  #     （LSPosed 系，管理器包名 org.matrix.vector.manager）。
  # ⚠️ 该模块的 x86 inline hook 与 CONFIG_X86_KERNEL_IBT=y 冲突（kernel BUG at
  #   arch/x86/kernel/cet.c:133，而 IBT 没有运行时开关），所以 boot.kernelParams 里
  #   必须有 `ibt=off`。
  # ⚠️ 容器重启后 KSU 的 teardown 会把 lifecycle 停在 unload-pending，pre-start 随即
  #   拒绝起容器（start refused while lifecycle is unload-pending）。恢复顺序：
  #   停 session → 反复跑 /etc/kernelsu-next-waydroid/unload 直到 kernelsu 从
  #   /proc/modules 消失 → **先起 session**（它拉起容器并重装 ko）。
  # 装法、踩坑与回滚：见 skill `nixos-waydroid`（含 references/kernelsu-next-declarative.md）。

  # ═══════════════════════════ 蓝牙 ═══════════════════════════
  # 主板的 Intel AX210 蓝牙是 USB 直通进来的（8087:0032，driver = btusb），
  # 内核开机时已经把固件喂进去了，驱动侧不需要任何配置：
  #   Bluetooth: hci0: Found device firmware: intel/ibt-0041-0041.sfi
  #            → Firmware loaded in 1421612 usecs / Device booted in 24429 usecs
  #   rfkill: 1: hci0: Bluetooth  Soft blocked: no  Hard blocked: no
  # 缺的只是用户态的 BlueZ —— 之前系统里既没有 bluetooth.service 也没有 bluetoothctl。
  hardware.bluetooth = {
    enable = true;
    # 开机就上电，不用每次手动 enable 适配器。
    powerOnBoot = true;
  };
  # 界面用它自带的，不装 blueman 之类的托盘小程序：
  # Caelestia 外壳有蓝牙状态图标 + 点击弹出面板（适配器开关 / 扫描 / 已配对设备连接）
  # 和 Nexus 里的蓝牙页（配对流程），走 Quickshell 的 BlueZ D-Bus 后端。

  # ═══════════════════════ i2c（外接显示器 DDC/CI 亮度） ═══════════════════════
  # 这台机器只有外接 HDMI 显示器，没有任何 /sys/class/backlight 设备，
  # 屏幕亮度只能走 DDC/CI（i2c 总线）。加载 i2c-dev 并把 /dev/i2c-* 授权给
  # i2c 组和本地登录用户（uaccess，由 logind 发 ACL）；
  # 否则节点是 crw------- root root，Caelestia 亮度条拿不到总线，什么都调不了。
  # 对应关系实测：HDMI-A-1 → /dev/i2c-4（i915 gmbus），AOC Q24G50F 支持 MCCS 2.2。
  hardware.i2c.enable = true;

  # ═════════════════ 输入法热键（fcitx5） ═════════════════
  # 用 fcitx5 自带的默认绑定：TriggerKeys=Ctrl+Space（+ Zenkaku_Hankaku / Hangul），
  # AltTriggerKeys=Shift_L，组枚举键 Super+Space / Shift+Super+Space。
  # 2026-09-12 曾把触发键挪到 Ctrl+Alt+Space（让串流到 Windows 时 Ctrl+Space 能透传），
  # 同日按用户要求撤销 —— 不再在 /etc/xdg 里放自定义 config，直接吃 fcitx5 默认值。
  # （如需再改，仍应放 /etc/xdg/fcitx5/config：fcitx5 会原子重写 ~/.config 那份。）

  # ═══════════════════════ 时区 / 语言 / 键盘 ═══════════════════════

  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };
  # 这里同时给 X11（Xwayland）和 Wayland 会话提供默认键盘布局
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # ═════════════════════════ 输入法（fcitx5）═════════════════════════
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      # 只走 Wayland 原生 text-input 通路：不再全局设 GTK_IM_MODULE/QT_IM_MODULE。
      # 设了这两个（NixOS 模块默认值）会让 GTK/Qt 应用改走「im 模块 + D-Bus」老路，
      # 而那条路在 Wayland 下没法给候选窗定位 —— fcitx 官方文档明说：候选窗由客户端自己画，
      # Gtk3 的 xdg_popup 不能重定位，只能用 hide/show 兜，表现为候选栏乱跑/闪烁/发卡。
      # 关掉后 GTK3/4 用自带的 wayland im 模块（text-input-v3），候选窗由合成器摆位
      # （Hyprland 实现了 zwp_input_popup_surface_v2）；Qt 6.7+ 同理走 text-input-v3。
      # XMODIFIERS 仍由模块保留，Xwayland/X11 应用不受影响。
      waylandFrontend = true;
      addons = with pkgs; [
        qt6Packages.fcitx5-chinese-addons # 中文：拼音 / 双拼 / 五笔 等
        fcitx5-mozc # 日文：Mozc（与上面同一份 fcitx5 core 5.1.19，已验证）
      ];
      # 预置引擎列表（写进 /etc/xdg/fcitx5/profile）。你在 fcitx5 配置工具里的改动会落到
      # ~/.config/fcitx5/，优先级更高，rebuild 不会冲掉。
      settings.inputMethod = {
        "Groups/0" = {
          Name = "Default";
          "Default Layout" = "us";
          DefaultIM = "pinyin";
        };
        "Groups/0/Items/0" = {
          Name = "keyboard-us";
          Layout = "";
        };
        "Groups/0/Items/1" = {
          Name = "pinyin";
          Layout = "";
        };
        "Groups/0/Items/2" = {
          Name = "mozc";
          Layout = "";
        };
      };
    };
  };

  # ═════════════════════════════ 字体 ═════════════════════════════

  fonts = {
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      nerd-fonts.symbols-only
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
    ];
    fontconfig.defaultFonts = {
      monospace = [ "JetBrainsMono Nerd Font" ];
      sansSerif = [
        "Noto Sans CJK SC"
        "Noto Sans"
      ];
      emoji = [ "Noto Color Emoji" ];
    };
  };

  # ═════════════════════════════ 用户 ═════════════════════════════

  users.users.paan = {
    isNormalUser = true;
    description = "paan";
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "input"
      # "uinput"：2026-10-05 加回来 —— evsieve 造虚拟手柄要写 /dev/uinput，
      # 该组由 hardware.uinput.enable 创建（GROUP=uinput MODE=0660）。
      "uinput"
    ];
    # 密码仍由 mutableUsers 管（/etc/shadow），不在这里写 hashedPassword
  };
  users.defaultUserShell = pkgs.zsh;
  programs.zsh.enable = true;

  # ══════════════════════════════ Nix ══════════════════════════════

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    # 这台出口走 Clash 透明代理：并发拉 cache.nixos.org 会被掐 TLS
    # （SSL routines::unexpected eof，单条 curl 正常、nix 并发就崩，实测）。
    # 关 HTTP/2 并串行化下载后稳定；代价是下载慢一点，换不再随机失败。
    http2 = false;
    http-connections = 1;
    max-substitution-jobs = 1;
    download-attempts = 10;
    connect-timeout = 30;
  };
  # auto-optimise-store 已过时，改用定时优化任务
  nix.optimise.automatic = true;
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  nixpkgs.config.allowUnfree = true;

  # ── 文档（2026-09-15：用户不要手册）───────────────────────────────
  # documentation.nixos.enable 默认 true，会连带把 nixos-manual-html、nixos-help
  # 和启动器里的 “NixOS Manual” 条目（nixos-manual.desktop）、以及 nix-manual
  # 的 man 页一起装进系统闭包。这里关掉；系统命令自带的其它 man 页不受影响。
  documentation.nixos.enable = false;

  # ═════════════════════════ NAS（TrueNAS CIFS）═════════════════════

  fileSystems."/mnt/truenas/DATA" = {
    device = "//192.168.2.120/DATA";
    fsType = "cifs";
    options = [
      "credentials=/etc/samba/truenas-credentials"
      "vers=3.0"
      "uid=1000"
      "gid=100"
      "file_mode=0664"
      "dir_mode=0775"
      "x-systemd.automount"
      "x-systemd.idle-timeout=60"
      "noauto"
      "nofail"
      "_netdev"
    ];
  };
  fileSystems."/mnt/truenas/PICTRUES-MEDIAS" = {
    device = "//192.168.2.120/PICTRUES-MEDIAS";
    fsType = "cifs";
    options = [
      "credentials=/etc/samba/truenas-credentials"
      "vers=3.0"
      "uid=1000"
      "gid=100"
      "file_mode=0664"
      "dir_mode=0775"
      "x-systemd.automount"
      "x-systemd.idle-timeout=60"
      "_netdev"
      "nofail"
    ];
  };
  fileSystems."/mnt/truenas/DOWNLOAD" = {
    device = "//192.168.2.120/DOWNLOAD";
    fsType = "cifs";
    options = [
      "credentials=/etc/samba/truenas-credentials"
      "vers=3.0"
      "uid=1000"
      "gid=100"
      "file_mode=0664"
      "dir_mode=0775"
      "x-systemd.automount"
      "x-systemd.idle-timeout=60"
      "_netdev"
      "nofail"
    ];
  };

  # ═══════════════════════ 桌面：Hyprland + SDDM ═══════════════════════

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = true; # UWSM 管理会话，systemd 集成（graphical-session.target 等）
  };

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };
  # 默认会话（SDDM 登录界面上的下拉框也仍可临时切换）
  services.displayManager.defaultSession = "hyprland-uwsm";

  # ═══════════════════════ 试用 niri（与 Hyprland 并存）═══════════════════════
  # 目的：验证 niri 的 Overview（缩放到全部工作区/窗口）与滚动平铺的手感。
  # Hyprland 仍是默认会话；niri 只是多出一个 SDDM 会话项（登录界面下拉框里选 "niri"）。
  # 回滚：删掉这一段 + home.nix 里 niri/config.kdl 那一行，rebuild。
  programs.niri = {
    enable = true;
    useNautilus = false; # 不额外拉 Nautilus；文件选择器交给 gtk portal
  };

  # driftwm：无限画布合成器（lilith 那种「相机 + 画布」效果）。上游 NixOS 模块
  # 依赖 programs.xwayland 与 services.graphical-desktop，这两个选项本 pin 里还没有，
  # 所以手接：装包（加在下面「系统软件」的 environment.systemPackages 里）、
  # 注册成 SDDM 会话、安装它自带的 systemd 用户单元。
  services.displayManager.sessionPackages = [ inputs.driftwm.packages.${pkgs.stdenv.hostPlatform.system}.default ];
  systemd.packages = [ inputs.driftwm.packages.${pkgs.stdenv.hostPlatform.system}.default ];

  # 自动登录：不接显示器时登录界面虽然起得来（HDMI-A-1 是常亮的虚拟输出），但看不见它，
  # 也就没法从 Moonlight 连进来用；开了自动登录，连上就是已登录的桌面。
  services.displayManager.autoLogin = {
    enable = true;
    user = "paan";
  };

  # 注销后自动再登录一次。SDDM 的 Relogin 默认是 false ⇒ 一旦注销（Caelestia 会话菜单
  # 的第一项就是"注销"：点左下角电源图标后弹出的第一个图标，很容易误触）就停在登录
  # 界面/TTY，桌面和所有应用全丢。打开之后，误触注销 ≈ 花 20-30 秒自动回到已登录桌面。
  # 代价：想"真的注销"请用重启/关机（那两项菜单里也有），或临时把这个选项改回 false。
  services.displayManager.sddm.autoLogin.relogin = true;

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config = {
      common.default = [ "gtk" ];
      hyprland.default = [
        "hyprland"
        "gtk"
      ];
    };
  };

  programs.dconf.enable = true;
  security.polkit.enable = true;

  # UPower：Caelestia 外壳要从它读电池/电源信息，没有这个服务时每次启动都会报
  # `Could not launch service org.freedesktop.UPower`（2026-09-11 在日志里看到的）。
  # 这台是虚机、没有电池，装了也只是让外壳不再报错、电源相关面板显示为空。
  services.upower.enable = true;

  # ════════════════════════════ 音频 ════════════════════════════

  security.rtkit.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;

    # pulse 协议默认每个地址只允许 64 个客户端；Waydroid 的音频 HAL 会累积
    # pulse 连接（长跑后能到 ~70 条），撞上限后服务器拒连所有新客户端
    # （mod.protocol-pulse: too many client application connections），
    # 容器里的 snd_pcm_open("pulse") 就全部失败 —— 表现为 Waydroid 没声音 /
    # 语音消息一卡一卡 / 录音失败。调大上限治标，避免日常复发。
    # 判据：journalctl --user -u pipewire-pulse | grep "too many client application connections"
    extraConfig.pipewire-pulse."99-max-clients" = {
      "pulse.properties" = {
        "server.address" = [
          {
            address = "unix:native";
            max-clients = 512;
          }
        ];
      };
    };
  };

  # 给蓝牙键盘建稳定路径：BT 设备的 /dev/input 下既没有 by-id、也没有 by-path 条目，
  # 而 home.nix 里的 evsieve-pad 服务需要固定设备路径（2026-10-05 加）。
  services.udev.extraRules = ''
    KERNEL=="event*", SUBSYSTEM=="input", ATTRS{name}=="Keyboard K380 Keyboard", SYMLINK+="input/kbd-k380"
    KERNEL=="event*", SUBSYSTEM=="input", ATTRS{name}=="ATK A9 Plus Nearlink Keyboard", SYMLINK+="input/kbd-atk"
  '';

  # 这里原来有一条给 Sunshine 用的 udev 规则（/dev/uinput、/dev/uhid 授权给 uinput 组）：
  # Sunshine 以用户级服务运行、拿不到 cap，所以靠 uaccess 给当前会话授权。
  # 2026-09-11 不再当串流主机后删掉了 —— 留着反而有害：uinput 组随 Sunshine 模块一起没了，
  # 规则里的 GROUP="uinput" 会指向不存在的组。要恢复串流主机，`services.sunshine.enable = true`
  # 就够（那个模块自己会建 uinput 组并加同样的规则）。

  # 说明：这里曾经有两个兜底单元（display-manager-hotplug.service 与
  # display-manager-hotplug-retry.timer），用于「核显没有活动输出 → 核显 greeter 秒死」时
  # 把显示管理器重新拉起来。2026-09-10 起改用软件假负载（drm.edid_firmware +
  # video=HDMI-A-1:2560x1440@60e，见本文件上方），核显的输出始终存在，greeter 不会再死，
  # 这两个单元与对应的 udev 规则已删除。

  # ═══════════════════════ 串流（2026-09-11 起关闭）═══════════════════════
  # 这台机器不再当串流**主机**：主力用法是在 NixOS 上开 Moonlight 客户端去连
  # Windows 的 Sunshine（那个方向一直很好用，且与主机无关）。Sunshine 当主机用的
  # 那几个"让渡"因此全部作废 —— 自动锁屏回来了（见 home.nix 的 idle 表）、
  # 不用再为"锁屏时串流会断"留后果。
  # 关掉它还实打实省资源：Sunshine 常驻约 0.3 GB RSS + i915 GEM/Shmem 占用，
  # 而 guest 总共只有 6 GiB（这是台 PVE 虚机，内存很紧）。
  # 恢复方法（把下面三行加回来即可；包定义与 overlay 都还留着，见 ./pkgs/sunshine.nix
  # 与上面的 nixpkgs.overlays —— 那份是 vendored 的新版 Sunshine v2026.910，
  # 因为 nixpkgs 自带的 2026.516 的 wlr 抓屏会以 ~1 GB/min 泄漏 dma-buf 内存）：
  #   services.sunshine = {
  #     enable = true;                     # 模块自带 uinput 组 + udev 授权规则
  #     settings.capture = "wlr";          # 官方文档推荐给 Hyprland
  #     settings.address_family = "both";  # 同时也监听 IPv6
  #   };
  # 另外 shell 层要补一处：本机 /dev/uinput 的 uinput 内核模块曾在
  # boot.kernelModules 里显式加载（已删），恢复 Sunshine 时把它加回来。
  # ⚠️ 另外两条实战经验（2026-09-11 用 5 次配对实验换来的，恢复时省得再踩）：
  #   * 配对要用前台 `sunshine -0 <conf>`（PIN 从 stdin 读）绕开 WebUI 的 CSRF 问题，
  #     而且**一次失败的配对会把 host 卡死** —— 之后新的配对请求它连 PIN 提示都不出，
  #     必须重启那个前台实例；所以配对时别留失败尝试。
  #   * 客户端要让它走 **IPv4**：Sunshine 开着 IPv6 监听时 avahi 会广播 ULA，
  #     Moonlight 会优先挑 ULA，而实测同一次配对走 IPv4 成功、走 ULA 失败
  #     （IPv6 侧的 serverinfo 是通的，问题出在配对流程）。

  # ── 2026-12-12 重新开启（用户要求；客户端 = Windows VM104 的 Nightjar）──
  # capture = wlr 走 Hyprland 的 wlr-screencopy：锁屏时 compositor 拒绝截屏，
  # 串流期间别让它锁屏（Caelestia idle 180s 会锁）。
  services.sunshine = {
    enable = true;
    autoStart = true;                       # 模块默认 true，写明意图
    openFirewall = true;                    # TCP 47984/47989/47990/48010 + UDP 47998-48002/48010
    settings = {
      capture = "wlr";                      # Hyprland 官方推荐
      address_family = "both";
      encoder = "vaapi";                    # 核显 UHD 730 走 VAAPI
      output_name = "HDMI-A-1";             # 假 EDID 喂出的固定输出
      # NPM 反代域名 sunshine.105.homelab.006093.xyz —— Sunshine 的 CSRF 校验会拦住
      # 非白名单 Origin 的 WebUI POST（报 Missing CSRF token），所以把域名加进白名单。
      csrf_allowed_origins = "https://sunshine.105.homelab.006093.xyz";
    };
  };

  # ═══════════════════════ SSH / 安全 ═══════════════════════

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
    };
  };

  # paan 免密 sudo（wheel 组）
  security.sudo.wheelNeedsPassword = false;

  # ═══════════════ git（/etc/nixos 自 2026-09-13 起是 git 仓库）═══════════════
  # nix 对「git 仓库里的 flake 路径」会做属主检查：非属主用户（paan）直接
  # `nix eval /etc/nixos#…` 会报 "repository path '/etc/nixos' is not owned by
  # current user (libgit2 error code = 7)" —— root（nixos-rebuild）不受影响。
  # 这里声明 system 级 safe.directory（写进 /etc/gitconfig），所有用户都能求值。
  programs.git = {
    enable = true;
    config.safe.directory = [ "/etc/nixos" ];
  };

  # ═══════════════════════ 系统软件 ═══════════════════════

  environment.systemPackages = with pkgs; [
    # 无限画布合成器 driftwm（见上面「试用 niri / driftwm」段）
    inputs.driftwm.packages.${pkgs.stdenv.hostPlatform.system}.default
    # 基础工具
    wget
    curl
    unzip
    p7zip
    ripgrep
    fd
    fzf
    gnumake
    gcc
    git
    cifs-utils
    trash-cli
    # 诊断（这次排查要用的：lspci / lsusb / vainfo / intel_gpu_top）
    pciutils
    usbutils
    dmidecode
    libva-utils
    intel-gpu-tools
    # 终端 / 编辑器
    neovim
    neovide
    btop
    zoxide
    yazi
    superfile
    lazygit
    lazydocker
    fastfetch
    # 媒体 / 图形
    mpv # 播放器（VA-API / QSV 硬解栈在上面的 hardware.graphics，2026-09-18 加）
    ffmpeg
    exiftool
    yt-dlp
    obs-studio
    moonlight
    # 浏览器：Firefox 换成 LibreWolf（2026-09-11）。同源（Gecko），
    # 但默认去掉了遥测、赞助内容和"研究"组件，隐私默认值更接近"配置好的 Firefox"。
    # 包本体由 home.nix 的 programs.librewolf 管（这样能和 profile / userChrome / 设置
    # 一起声明、一起回滚；配置目录仍是 ~/.librewolf/，跟 Firefox 的 ~/.mozilla 互不干扰）。
    tor-browser
    tor
    # Wayland / Hyprland 生态
    # 注意：waybar / dunst / rofi 这些「早期自己拼 shell」的东西都已删掉 —— 现在
    # 状态栏、通知（org.freedesktop.Notifications 由 quickshell 提供）、启动器、
    # 剪贴板选择器全由 Caelestia 外壳负责。保留的是外壳真正会用到的外部命令行工具。
    kitty
    wl-clipboard
    grim
    slurp
    xdg-utils
  ];

  # Neovim 的声明挪到了 home.nix 的 programs.neovim（插件 + init.lua 属于用户侧配置，
  # 2026-09-13 迁移）；这里只留 environment.systemPackages 里的裸 `neovim`，
  # 让 root/其它用户仍然有个能用的编辑器（paan 自己 PATH 里是 home-manager 那份带插件的包装版）。
  #
  # EDITOR/VISUAL 仍在这里给全套环境（含图形会话）声明：原来由 programs.neovim.defaultEditor
  # 提供，模块被删后只剩 home-manager 的 shell 侧变量，而图形会话只吃 /etc/set-environment，
  # 不吃 home-manager 的 hm-session-vars.sh，所以显式写这两行补回来。
  environment.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

  # 这个值决定 NixOS 兼容的数据格式版本，安装后不要改
  system.stateVersion = "26.05";
}
