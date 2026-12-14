{
  description = "nixos — paan 的 NixOS 26.05（QEMU/KVM + Intel 核显直通 + Hyprland/Caelestia）";

  inputs = {
    # 先钉在机器上原来那个 channel 的 revision，首次重建几乎不用重新下载；
    # 之后想升级用：sudo nix flake update --flake /etc/nixos
    nixpkgs.url = "github:NixOS/nixpkgs/a3116115851d68b8952a2a4221cc25a84e56b532";

    # nixpkgs-unstable：给 gamescope 与 driftwm 用的第二套包集（各取一个包）。
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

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
