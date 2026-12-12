{
  description = "nixos — paan 的 NixOS 26.05（QEMU/KVM + Intel 核显直通 + Hyprland/Caelestia）";

  inputs = {
    # 先钉在机器上原来那个 channel 的 revision，首次重建几乎不用重新下载；
    # 之后想升级用：sudo nix flake update --flake /etc/nixos
    nixpkgs.url = "github:NixOS/nixpkgs/a3116115851d68b8952a2a4221cc25a84e56b532";

    # nixpkgs-unstable：给 gamescope 与 driftwm 用的第二套包集（各取一个包）。
    # 历史：2026-09 曾用它 callPackage 本地 vendored 的 ./pkgs/sunshine.nix（当时
    # 26.05/unstable 的 sunshine 2026.516 有 wlr 抓屏 ~1 GB/min 的 dma-buf 泄漏，
    # 连上约 4 分钟 guest 内存见底、Hyprland 在 screencopy 路径 SEGV）；2026-12-12
    # Sunshine 改用下面 nixpkgs-sunshine 那条钉住的 rev，详见那段注释。
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # 2026-12-12：Sunshine 改用「上游 nixpkgs 原生包」。
    # 原来 vendored 的 ./pkgs/sunshine.nix 钉的是上游 v2026.910.221003，而那个
    # tag 已被上游删除（`git ls-remote --tags` 里没有 ⇒ fetchFromGitHub 直接
    # `couldn't find remote ref`），本机锁的 nixpkgs-unstable（2026-09-10）里
    # 的 sunshine 也指同一个 tag、一样坏。这里单独钉一个 2026-12-11 的 rev，
    # 只从它取 sunshine（版本 2026.914.233613，仍含 wlr DMA-BUF 泄漏修复；
    # 实测 `nix build --dry-run` 全是 will be fetched、无 will be built，
    # 即 hydra 有二进制缓存，本机不用编译）。gamescope 仍走原 nixpkgs-unstable。
    nixpkgs-sunshine.url = "github:NixOS/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Caelestia 桌面外壳（Quickshell）。官方 NixOS 文档指定的装法就是 flake 引入。
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # driftwm（无限画布合成器，lilith 那类效果的最接近开源实现）。
    # 用本机已有的 nixpkgs-unstable 构建（rustc 1.97.1，已在 store 里）：
    # 它自己 pin 的那份 nixpkgs 工具链在本机没缓存，proxy 拉 substitute 反复失败。
    # 只取 packages.<system>.default，不用它的 NixOS 模块（那个模块依赖
    # programs.xwayland / services.graphical-desktop，本 pin 里没有这两个选项）。
    driftwm = {
      url = "github:malbiruk/driftwm";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      user = "paan";
    in
    {
      nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit inputs; };
        modules = [
          ./configuration.nix
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "hm-backup";
            home-manager.extraSpecialArgs = { inherit inputs; };
            home-manager.users.${user} = import ./home.nix;
          }
        ];
      };
    };
}
