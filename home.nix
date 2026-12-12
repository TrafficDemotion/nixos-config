{ pkgs, inputs, config, lib, ... }:

let
  # ── Neovim 插件清单（交给 lazy.nvim 加载，见 programs.neovim 那段的说明）──
  # 这里只写【要直接用的】插件本体；各插件自己的依赖（nixpkgs 放在
  # passthru.dependencies 里 —— 例：neo-tree-nvim → plenary.nvim / nui.nvim，
  # nvim-treesitter.withPlugins → 解析器）由下面生成 lua spec 的那段递归摊平后
  # 一并交给 lazy，不用在这里重复列。
  nvimPlugins = with pkgs.vimPlugins; [
    catppuccin-nvim # 颜色主题（Mocha，与 kitty 的配色是同一套）
    lualine-nvim # statusline
    bufferline-nvim # 顶部 buffer 标签栏
    nvim-web-devicons # 上面两个插件的文件类型图标（字体：本机 monospace = JetBrainsMono Nerd Font）
    neo-tree-nvim # 文件浏览器（左侧树）
    plenary-nvim # telescope 的依赖
    telescope-nvim # 查找：文件 / 全文（用 PATH 里的 fd、ripgrep）
    which-key-nvim # 按 <leader> 后弹出可用快捷键
    nvim-autopairs # 括号/引号自动配对（setup 在 init.lua 里，全用上游默认值）
    # 缩进对齐线（上游 lukas-reineke/indent-blankline.nvim，v3，模块名 ibl）；
    # 开关与颜色写在 nvim/init.lua 的 require("ibl").setup 与 apply_custom_hl 两处。
    indent-blankline-nvim
    # 会话记忆（上游 resession.nvim）：记住「每次打开时的 split 布局」。
    # 选它而不是 auto-session：resession 是显式 API，我们要的语义是
    # 「不带参数启动才自动恢复当前目录的会话；带文件参数就照旧只开那个文件 + 树」，
    # 见 nvim/init.lua 里 resession 那一段。插件本体仍来自 nixpkgs，不下载不更新。
    resession-nvim
    # 右侧代码缩略图（上游 Isrothy/neominimap.nvim）：nixpkgs（连 nixpkgs-unstable）里都没有
    # 这个插件，所以用本地 vendored 的包定义 ./pkgs/neominimap.nix（buildVimPlugin + 钉住
    # 上游 tag）。配置在 nvim/init.lua 的 vim.g.neominimap 那段（必须在 lazy.setup 之前设）。
    (pkgs.callPackage ./pkgs/neominimap.nix { })
    # Treesitter 的解析器（语法高亮/结构化解析）。nvim 0.12 自带
    # c/lua/vim/vimdoc/query/markdown 的解析器，这里补常用语言。
    (nvim-treesitter.withPlugins (
      p: [
        p.nix
        p.lua
        p.bash
        p.python
        p.json
        p.yaml
        p.toml
        p.markdown
        p.markdown_inline
        p.c
        p.cpp
        p.go
        p.rust
        p.javascript
        p.typescript
        p.html
        p.css
        p.diff
        p.gitignore
        p.regex
        p.vim
        p.vimdoc
        p.query
      ]
    ))
  ];
in
{
  imports = [ inputs.caelestia-shell.homeManagerModules.default ];

  home.username = "paan";
  home.homeDirectory = "/home/paan";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;

  # ═══════════════════ 剪贴板历史（Caelestia 的 Super+V）═══════════════════
  # caelestia-cli 的 `caelestia clipboard` 只是 `cliphist list | fuzzel --dmenu`：
  # 它只读历史，不负责往历史里存东西。没有 watcher 时 cliphist 的库永远是空的，
  # Super+V 会弹出一个空列表（看起来像坏了）。这个模块就是官方那个 watcher
  # （wl-paste --watch cliphist store，另有 ... --type image 的那条），
  # 由 home-manager 生成用户服务，不需要自己写脚本。
  # extraOptions 默认只带 -max-dedupe-search 10，所以从启动器里点「较旧」的条目时，
  # 复制回去的内容会被当成新条目再存一条（看着像「多出一条重复」）—— 调到 500（= max-items）
  # 让整个历史范围都去重。
  services.cliphist = {
    enable = true;
    extraOptions = [ "-max-dedupe-search" "500" "-max-items" "500" ];
  };

  # ═══════════════════ 桌面外壳：Caelestia ═══════════════════
  # 状态栏 / 通知 / 启动器 / 仪表盘 / 锁屏 / 截图 / 剪贴板 全由它提供，
  # 由 home-manager 生成 systemd 用户服务（caelestia.service），不需要在 hyprland.lua 里 exec。
  # cli.enable 会把 Caelestia CLI 装进 PATH，同时带进它要求的依赖
  # （grim/slurp/swappy/fuzzel/cliphist/gpu-screen-recorder/libnotify 等）。
  programs.caelestia = {
    enable = true;
    cli.enable = true;

    # ── 打在 caelestia-shell 上的本地补丁 ──
    # 外壳的 QML 在 /nix/store 里只读，官方给的唯一覆盖点就是这个 `package`
    # 选项（HM 模块默认 = self.packages.<system>.with-cli）。补丁文件放在
    # patches/caelestia/，和这段 overrideAttrs 必须同版本演进 —— 见 README
    # 「给 Caelestia 打补丁」。改完只重跑「拷文件」那一步（约 8s，不编 C++）。
    #   0001 亮度自愈：一个 DDC 屏都探不到时每 10s 重扫 → 显示器后插/后通电
    #        也能自愈，不必再 `systemctl --user restart caelestia`；
    #        顺带给上游 #1809 的 modelData 判空（拔屏后 TypeError）。
    #   0002 Nexus 壁纸页：壁纸交给 aww 画（background.wallpaperEnabled = false）
    #        时仍显示当前壁纸预览、Wallpapers 按钮不再变灰。
    #   0003 外壳内部 UI 交互音效（C1）：新增单例 services/UiSounds.qml，挂在共享组件上——
    #        StateLayer（所有按钮/条目/图标/tile 的点击）、StyledSwitch（开关）、
    #        FilledSlider + StyledSlider（音量/亮度/媒体滑条）、CustomMouseArea（滚轮）。
    #   0007 锁屏精简：锁屏只留密码框（Content 只留 Center 一栏、Center 删掉时钟/日期/头像，
    #        只留密码框+状态行），上锁/解锁只做 opacity 淡入淡出（LockSurface 的 initAnim/unlockAnim
    #        去掉旋转/缩放/圆角回缩与中心锁图标）。
    #   0008 锁屏密码框：去掉常驻提示「Enter your password」（只去显示、保留量宽，空态密码框
    #        宽度不变；Loading…/Scanning face… 这类瞬时提示照旧显示）。
    #   0017 音频自愈：默认输出/输入节点被销毁+同名重建后按名字兜底（详见补丁头注释与
    #        notes/caelestia-shell-audio-stale-20261011.md；上游 quickshell#1301）。
    # 锚点对不上会**构建失败**（不会静默失效）：升级外壳前先 `nixos-rebuild build`。
    package =
      inputs.caelestia-shell.packages.${pkgs.stdenv.hostPlatform.system}.with-cli
      .overrideAttrs (old: {
        patches =
          (old.patches or [])
          ++ [
            ./patches/caelestia/0001-brightness-selfheal.patch
            ./patches/caelestia/0002-wallpaper-page-usable.patch
            ./patches/caelestia/0003-ui-sounds.patch
            ./patches/caelestia/0004-ui-sounds-events.patch
            ./patches/caelestia/0005-ui-sounds-tab-popout.patch
            ./patches/caelestia/0006-ui-sounds-drawers-wheel.patch
            ./patches/caelestia/0010-ui-sounds-no-throttle.patch
            ./patches/caelestia/0011-ui-sounds-no-popup.patch
            ./patches/caelestia/0012-ui-sounds-launcher-page.patch
            ./patches/caelestia/0007-lock-minimal-fade.patch
            ./patches/caelestia/0008-lock-no-password-hint.patch
            #   0013 启动器里内置剪贴板 / emoji 列表：Super+V / Super+. 不再弹 fuzzel
            #        窗口，而是以 clipboard / emoji 模式打开启动器（数据仍来自
            #        cliphist 与 `caelestia emoji`）。
            ./patches/caelestia/0013-launcher-clipboard-emoji.patch
            #   0014 剪贴板面板顺序（接 0013）：Quickshell 的 Variants 只按「值第一次出现」排序，
            #        模型里新出现的值一律追加到末尾，所以「再复制一次某条」会把那条顶到列表最
            #        底部。这里按 cliphist list 的原始顺序重排 instances（原因见补丁内注释）。
            ./patches/caelestia/0014-launcher-clipboard-order.patch
            #   0015 Nexus 设置界面：删掉 Panels / Apps / Services / Language & region 四页的
            #        导航项与对应组件 —— 这四页编辑的全是 shell.json 的键（bar/dashboard/
            #        launcher/sidebar/utilities、general.apps、services.*、nexus.*），而本机
            #        shell.json 由 HM 托管成只读软链，在这四页里改东西只会弹 Failed to save
            #        config。两个数组（PageRegistry.pages / PageCompRegistry.pageComps）按下标
            #        一一对应，必须同删；删的是下标 6..9，0..3 不动（bar popout 的映射依赖它）。
            ./patches/caelestia/0015-nexus-hide-shell-pages.patch
            #   0016 Nexus 设置界面：删掉 NavPane 上那个「Search settings」搜索框 ——
            #        上游没实现设置搜索，它只写 NexusState.searchOpen 而那个属性全外壳
            #        没有消费者，输入什么都不会发生。
            ./patches/caelestia/0016-nexus-no-search-bar.patch
            #   0017 音频自愈：Quickshell 的 defaultAudioSink/defaultAudioSource 在「默认节点被
            #        销毁后同名重建」时会永久停在 null（上游 quickshell#1301 —— 蓝牙节点每次重建、
            #        切 card profile 都会命中），整个音量 UI 变哑：改音量不再弹 OSD 音量条、
            #        拖滑条无效、喇叭图标显示成「关闭」。这里记住最后可用节点的名字，
            #        default 不可用/未就绪时按名字在现存 sinks/sources 里兜底。上游修好后删这行。
            ./patches/caelestia/0017-audio-selfheal.patch
          ];
      });

    # ── 第三方壁纸守护进程：awww（就是 swww 改名后的版本）──
    # 水滴式过渡挂在 Caelestia CLI 官方的 wallpaper.postHook 上：每次切壁纸
    # （Nexus/启动器里点、`caelestia wallpaper -f/-r`）都会执行这条命令，并把
    # WALLPAPER_PATH / SCHEME_COLOURS / THUMBNAIL_PATH 作为环境变量传进来。
    # monet 取色不受影响：取色是 `caelestia wallpaper -f` 这个 CLI 自己做的
    # （算完写 state/scheme.json，外壳只读那个文件），跟谁把图铺到屏幕上无关。
    #   --transition-type grow  从一点长出圆（水滴涟漪；outer 是反向收缩）
    #   --transition-pos        圆心，取鼠标位置 → 「点哪就从哪扩散」
    #   --invert-y              它的 y 从底边算，hyprctl cursorpos 从顶边算；
    #                           注意它是**开关**，写 `--invert-y true` 会把 true 当成图片路径报错
    # 注意 postHook 走 shell=True 且 stderr 被丢弃：命令写错不报错，只是没效果。
    cli.settings.wallpaper.postHook = "awww img \"$WALLPAPER_PATH\" --transition-type grow --transition-pos \"$(hyprctl cursorpos | tr -d ' ')\" --invert-y --transition-duration 1 --transition-fps 60";
    # 终端不再接收 CLI 推的 OSC 配色序列（gen_sequences 里写死用 surface ≈ 纯黑，
    # 会把刚换壁纸那一刻开着的终端染黑、抵消模板里 surfaceContainer 的改善）。
    # 关掉后终端配色只认配置文件；代价 = 换壁纸后已开的窗口不即时变，新开才变。
    cli.settings.theme.enableTerm = false;

    # 声明式接管外壳设置 → ~/.config/caelestia/shell.json 由 home-manager 拥有。
    # 代价：在 Caelestia 的图形设置界面里改的东西不会持久化（那文件现在是 store 软链），
    # 要改外壳设置就改这里再 rebuild —— 这正是「一切可回滚复现」的代价与好处。
    settings = {
      # 壁纸交给第三方守护进程 awww 画（2026-09-13）。关掉这个开关后，外壳那个全屏
      # background 层会从 WlrLayer.Background 降到 WlrLayer.Bottom、颜色设成 transparent，
      # 自己的 Wallpaper{} Loader 也不再实例化（Background.qml:22-23 与 :48）——这正是上游
      # 给「用 swww 之类程序接管壁纸」留的口子，层序 background < bottom < 窗口，不会打架。
      # 代价：Nexus 里那个 "Wallpapers" 网格按钮会变灰（WallpaperAndStyle.qml:157 用同一个
      # 开关做 disabled 判据）。壁纸改从启动器搜 wallpapers 换，或 `caelestia wallpaper -f/-r`；
      # 锁屏不受影响（lock/LockSurface.qml 自己渲染 Wallpapers.current）。
      background.wallpaperEnabled = false;
      appearance.transparency.enabled = false; # 想要毛玻璃改 true
      general.apps = {
        terminal = [ "kitty" ];
        explorer = [ "yazi" ];
      };
      # Caelestia 上游默认的 idle 表就是三条：
      #   { timeout = 180; idleAction = "lock"; }
      #   { timeout = 300; idleAction = "dpms off"; returnAction = "dpms on"; }
      #   { timeout = 600; idleAction = ["suspendThenHibernate"]; }   ← 本机必须去掉
      # 第三条是致命项：这是台 PVE 虚机，进 s2idle 后没有唤醒源 = 永久假死（内存不释放、
      # 核显无输出、网络不通，只能在 PVE 控制台硬重启）。所以照抄上游前两条、去掉第三条，
      # 另有 configuration.nix 里的 systemd.sleep 硬闸兜底。
      # 历史：2026-09-11 之前为了"当串流主机时锁屏会让串流断开"把第一条（自动锁屏）删了；
      # 2026-12-12 重新当串流主机后仍保持上游默认（180s 锁屏）——capture=wlr 在锁屏时
      # 抓不到画面，所以**串流期间不要让它锁屏**（持续动键鼠会重置 idle 计时）。
      general.idle.timeouts = [
        # 空闲 3 分钟自动锁屏（Caelestia 自带锁屏，动一下键鼠就回桌面）。
        { timeout = 180; idleAction = "lock"; }
        # 空闲 5 分钟熄屏。注意：如果屏幕全黑**且键盘没反应**，多半不是熄屏，而是
        # **活动 VT 被切走**（图形会话在 tty1、屏幕却在 tty3 → Hyprland 失去 DRM master
        # 后停止渲染）：按 Ctrl+Alt+F1，或从 ssh 执行 `sudo chvt 1` 恢复。
        # 真熄屏的唤醒方式：hyprctl dispatch 'hl.dsp.dpms({action="on"})'
        { timeout = 300; idleAction = "dpms off"; returnAction = "dpms on"; }
      ];
      services = {
        dataUnits = "Decimal";
        # 24 小时制（Nexus → Language & region → Clock format；上游默认按 locale 猜，这里写死）。
        useTwelveHourClock = false;
        # 所有温度默认摄氏度（2026-09-13 用户要求；Nexus → Language & region → Units 的两栏）。
        #   weatherUnits 管天气温度（上游按 locale 猜测量制，本机虽是公制，显式写出来更稳）；
        #   sensorUnits 管 CPU/GPU 这类系统温度（上游默认本来就是 Celsius，这里同样显式声明）。
        # 枚举值在 JSON 里按名字存（Settings/codecs.hpp 的 EnumCodec → QMetaEnum::keyToValue），
        # 可取值 Celsius / Fahrenheit / Kelvin（enums.hpp 的 TemperatureUnit）。
        weatherUnits = "Celsius";
        sensorUnits = "Celsius";
        # 滚轮/加减步进改成 3%（2026-09-13 用户要求；Nexus → Services → Input increments 的
        # "Volume step" / "Brightness step"，界面显示值就是这两个 ×100 —— 界面上要看到 3）。
        # 消费方：竖栏滚轮（modules/bar/Bar.qml 音量走 Audio.incrementVolume、亮度直接加）、
        # OSD 的 +/- 按钮（modules/osd/Content.qml）、Nexus 滑条两侧加减（SliderRow.qml）。
        audioIncrement = 0.03;
        brightnessIncrement = 0.03;
      };
      # 锁屏背景用壁纸，不要用 screencopy 截屏：本机屏幕是内核 EDID 假负载出来的
      # （叠加 Sunshine 自身还在 screencopy），锁屏时截屏会让 quickshell 的
      # Wayland 连接报 "invalid object" 直接挂掉，Hyprland 随后弹 lockscreen app died。
      # 见 caelestia-dots/shell#1814。视觉上仍是壁纸+模糊，一样好看。
      lock.useWallpaper = true;
      # 顶栏仪表盘弹层精简（2026-09-12 用户要求）：去掉 Dashboard 与 Weather 两个标签页，
      # 只留 Media / Performance。标签页内部的 用户卡/时钟/日历/资源环 上游没有单独开关，
      # 要关必须改 QML（重建 shell），所以这里只做到「关标签页」这一层。
      dashboard.showDashboard = false;
      dashboard.showWeather = false;
      # Performance 标签页也关掉（2026-09-16 用户要求）→ 仪表盘弹层只剩 Media 一个标签页。
      # 同一个键在 Nexus → Dashboard → General 里就是 "Show performance tab"。
      dashboard.showPerformance = false;
      # 主面板时钟显示秒（2026-09-13 用户要求；Nexus → Dashboard → General → "Show clock seconds"）。
      # 它作用的正是上面被关掉的 Dash 标签里的那个时钟（modules/dashboard/dash/DateTime.qml:49,62），
      # 所以这条先写进声明：标签页不开的话暂时看不到效果。
      dashboard.showClockSeconds = true;
      # 左侧竖栏改成非常驻（2026-09-12 用户要求）：Caelestia 1.0 的 bar 是屏幕**左侧竖栏**，
      # 上游默认 bar.persistent=true 会一直显示并占位。设 false 后它平时缩回左边框，鼠标贴到
      # 屏幕最左侧约 10px（= border.thickness）才滑出，鼠标一离开就缩回 —— 和 dashboard /
      # sidebar / utilities 那些贴边面板的手感一致（bar.showOnHover 上游默认 true，不用显式设）。
      # 代价：它不再占位（exclusive zone 退回边框宽度），最大化窗口会一直铺到屏幕左缘，栏滑出时
      # 浮在窗口之上。想临时钉住：把鼠标挪到左边框后按住左键向右拖 >20px（bar.dragThreshold）；
      # 向左拖回则取消钉住。上游没有「点图标切换」或快捷键可切，只有这个拖拽手势。
      bar.persistent = false;
      # 竖栏里的元素清单（2026-09-13 用户要求）：左上角的发行版图标（NixOS 雪花）与竖栏正中的
      # 「当前窗口图标 + 竖排标题」都关掉。两者分别是 entries 里的 logo 与 activeWindow。
      # 2026-09-29：clock 也关掉 —— 竖栏时钟显示的是本机时区（America/New_York，UTC-4）的时间，
      # 与本地（UTC+8）正好差 12 小时，看着像 12 小时制其实不是；用户要求干脆不显示。
      # （想让竖栏重新有时钟：把下面 clock 那行 enabled 改回 true；想让它显示本地时间而不是
      #  系统时区：`programs.caelestia.systemd.environment = [ "TZ=Asia/Singapore" ]`，外壳是普通
      #  Qt 程序、只认进程 TZ，实测有效 —— 注意从外壳启动的应用会继承这个 TZ。）
      # ⚠️ 这是**整份清单替换上游默认值**，不是逐条覆盖：设置框架里 list 型选项一旦在 JSON 里
      # 出现就整体接管（plugin/src/Caelestia/Settings/listnode.cpp 的 syncJson → setValue("values")，
      # 且被覆盖后的元素不再有 fallback），所以必须把上游默认的九条按原顺序写全，只改 enabled。
      # 上游默认见 plugin/src/Caelestia/Config/barconfig.hpp 的 CONFIG_LIST(EntryList, entries, …)：
      #   logo, workspaces, spacer, activeWindow, spacer, tray, clock, statusIcons, power
      # 两个 spacer 是 Layout.fillHeight（占满剩余空间），作用是把 workspaces 顶在上方、
      # 把 tray/clock/statusIcons/power 压到底部；关掉 activeWindow 后中间那块就空出来。
      # 想恢复某一项：把它那行 enabled 改回 true；想彻底交还给上游默认：整段删掉再 rebuild。
      # 副作用：以后上游若新增/改名条目，这份清单不会自动跟着变（默认清单被覆盖了）。
      bar.entries = [
        { id = "logo"; enabled = false; }
        { id = "workspaces"; enabled = true; }
        { id = "spacer"; enabled = true; }
        { id = "activeWindow"; enabled = false; }
        { id = "spacer"; enabled = true; }
        { id = "tray"; enabled = true; }
        { id = "clock"; enabled = false; }
        { id = "statusIcons"; enabled = true; }
        { id = "power"; enabled = true; }
      ];
      # 工作区指示器显示 12 个（上游默认 5；2026-09-13 先从 5 调到 10，同日再调到 12）—— 就是
      # 竖栏里那串圆角小胶囊，点击/滚轮都作用在它上面。
      # 图形界面里对应 Nexus → Taskbar → Workspaces → "Shown"（1..20），但界面里存不下来（只读）。
      # 注意 hyprland.lua 里的 SUPER+数字 绑定目前只覆盖 1..0 十个：11、12 号工作区只能靠滚轮
      # 或另加绑定（`hl.dsp.focus({ workspace = "e+1" })` 那套）切过去。
      bar.workspaces.shown = 12;
      # ── 2026-09-13 用户要求：Caelestia 图形设置里找得到的这批开关，全部写进声明 ──
      # （Nexus → Taskbar 各子页 / Services / Notifications；键名逐条对应如下）
      # Taskbar → Clock → "Show icon"：关。竖栏时钟只留时间文字，不画时钟图标。
      # （2026-09-29 起该 entry 整块关闭，这条降级为「哪天把 clock 打开」时的行为声明。）
      bar.clock.showIcon = false;
      # Taskbar → Tray → "Background" 与 "Compact"：都开（托盘加底衬、紧凑排布）。
      bar.tray.background = true;
      bar.tray.compact = true;
      # Taskbar → Active window → "Show on hover" 与 "Popout on hover"：都关。
      # 注意 "Popout on hover" 这个开关在界面上属于 Active window 子页，但存的是
      # bar.popouts.activeWindow（BarActiveWindow.qml:44-45），不在 bar.activeWindow 里；
      # 而 activeWindow 这个 entry 本身在 bar.entries 里已是 enabled=false（整块不显示）——
      # 这两条属于「哪天把那个 entry 打开」时的行为声明。
      bar.activeWindow.showOnHover = false;
      bar.popouts.activeWindow = false;
      # Taskbar → Workspaces → 两个装饰开关：Active trail（活动区前拖一条轨迹）与
      # Occupied background（有窗口的工作区加深底色）都开；"Max window icons"（每个工作区最多
      # 画几个窗口图标）从默认 5 改成 3。
      bar.workspaces.activeTrail = true;
      bar.workspaces.occupiedBg = true;
      bar.workspaces.maxWindowIcons = 3;
      # Taskbar → Status icons：加回 Microphone（id 就是 microphone）与 Speakers（id 是 audio）、
      # 去掉 Battery。⚠️ 又是**整份清单替换**（理由同上面的 bar.entries）：按上游默认顺序写全
      # 七项、只翻这三个 enabled。上游默认见 barconfig.hpp 的 CONFIG_LIST(EntryList, statusIcons, …)：
      #   lockStatus(true), audio(false), microphone(false), kbLayout(false), network(true),
      #   bluetooth(true), battery(true)
      bar.statusIcons = [
        { id = "lockStatus"; enabled = true; }
        { id = "audio"; enabled = true; }
        { id = "microphone"; enabled = true; }
        { id = "kbLayout"; enabled = false; }
        { id = "network"; enabled = true; }
        { id = "bluetooth"; enabled = true; }
        { id = "battery"; enabled = false; }
      ];
      # 启动器 fuzzy search 五项全开（2026-09-12）。上游默认五项都是 false（走 fzf 的精确/前缀匹配），
      # 打开后列表改用模糊匹配：apps / actions / schemes / variants / wallpapers。
      # 依据：LauncherPanel.qml 的 "Fuzzy search" 分区就是这五项，写 GlobalConfig.launcher.useFuzzy.*；
      # 列表侧分别在 launcher/services/{Apps,Actions,Schemes,M3Variants}.qml 与 services/Wallpapers.qml
      # 读同一个 key。注意：Nexus 设置界面里点这些开关存不下来（shell.json 是 store 软链只读），
      # 界面里的改动只在当次运行期生效，所以必须写在这里。
      launcher.useFuzzy = {
        apps = true;
        actions = true;
        schemes = true;
        variants = true;
        wallpapers = true;
      };
      # Services → Notifications 页的 Toasts 这批（2026-09-13 用户要求）：
      #   "Show in fullscreen" 选 On —— 存的值是 "all"（界面三项 off / important / all 对应
      #     toastFullscreenValues，见 NotificationsPage.qml:38）；
      #   "Visible toasts" 7 个（utilities.maxToasts，上游默认 4）。
      utilities.toasts.fullscreen = "all";
      utilities.maxToasts = 7;
      # Utilities → Quick toggles：Bluetooth、Microphone（id 是 mic）、Game mode 三个关掉
      # （卡片上不再出现这三个按钮）。⚠️ 第三份**整份清单替换**：按上游默认顺序写全七项，
      # 见 utilitiesconfig.hpp 的 CONFIG_LIST(EntryList, quickToggles, …)：
      #   wifi, bluetooth, mic, settings, gameMode, dnd, vpn(false) —— 只翻那三个 enabled。
      utilities.quickToggles = [
        { id = "wifi"; enabled = true; }
        { id = "bluetooth"; enabled = false; }
        { id = "mic"; enabled = false; }
        { id = "settings"; enabled = true; }
        { id = "gameMode"; enabled = false; }
        { id = "dnd"; enabled = true; }
        { id = "vpn"; enabled = false; }
      ];
    };
  };

  # ═══════════════ 终端：kitty（配色跟随 Caelestia 的壁纸取色）══════════════════
  # 配色不在这里写死，而是由 Caelestia 从当前壁纸现算，渲染到
  #   ~/.local/state/caelestia/theme/kitty.conf
  # 再用 kitty 自己的 include 引进来（settings 里那一行）。整条链路：
  #   模板源文件 /etc/nixos/caelestia/kitty.conf
  #     → HM 复制到 ~/.config/caelestia/templates/kitty.conf（见下面的 xdg.configFile）
  #     → 换壁纸 / `caelestia scheme set` 时，Caelestia 的 CLI 用它自带的
  #       user-template 机制（apply_user_templates）把模板用当前配色重渲染一遍
  #     → kitty 读 include，新开的窗口就是新配色
  # 2026-09-15 调整：模板里背景从 `surface`（M3 tone6 ≈ #131413，接近纯黑）改成
  # `surfaceContainer`（tone12 ≈ #1f201f，色相仍来自壁纸但不再是黑底），
  # 同时把 cli 的 theme.enableTerm 关掉 —— CLI 原本还会往每个终端推一组写死用
  # surface 的 OSC 序列，那会把刚开的窗口瞬间染成纯黑、把这里的改善抵消掉。
  # 代价：换壁纸后已开着的终端不再即时跟随，要新开窗口才看到新配色。
  # 想退回纯静态配色：删掉下面两条 xdg.configFile + 删 ~/.config/caelestia/templates/，
  # 再把 kitty settings 的 include 换成写死的 background/color0..15。
  # ═══════════════════ UI 交互音效素材（pixel） ═══════════════════
  # 音源 = AOSP/LineageOS 的 UI 音（data/sounds/effects/Effect_Tick.ogg，Apache-2.0），
  # 用 ffmpeg 转成 48k 立体声 wav、按事件做了音高/音量区分，落在 ~/.local/share/sfx/
  # （这里声明 → 进 nix store，随 generation 回滚）。播放方 2026-09-13 起基本都在外壳里
  # （patches/caelestia/0003 组件级 + 0004 事件级，pw-play），只有剪贴板/emoji 那两条
  # 键盘触发还在 hypr/hyprland.lua 里（fuzzel 是外部进程，外壳看不到）。
  #   各音的实际参数（源峰值→施加增益→成品峰值）见 README「UI 交互音效」一节。
  xdg.dataFile = {
    "sfx/window-open.wav".source = ./sfx/window-open.wav;
    "sfx/window-close.wav".source = ./sfx/window-close.wav;
    "sfx/workspace-switch.wav".source = ./sfx/workspace-switch.wav;
    "sfx/camera-shutter.wav".source = ./sfx/camera-shutter.wav;
    "sfx/lock.wav".source = ./sfx/lock.wav;
    # C1（外壳内部交互音，见 patches/caelestia/0003-ui-sounds.patch）
    "sfx/ui-click.wav".source = ./sfx/ui-click.wav;
    "sfx/ui-toggle-on.wav".source = ./sfx/ui-toggle-on.wav;
    "sfx/ui-toggle-off.wav".source = ./sfx/ui-toggle-off.wav;
    "sfx/ui-scroll.wav".source = ./sfx/ui-scroll.wav;
    "sfx/ui-open.wav".source = ./sfx/ui-open.wav;
    "sfx/ui-close.wav".source = ./sfx/ui-close.wav;
    # 事件级（patches/caelestia/0004-ui-sounds-events.patch）
    "sfx/unlock.wav".source = ./sfx/unlock.wav;
    "sfx/video-record.wav".source = ./sfx/video-record.wav;
    "sfx/video-stop.wav".source = ./sfx/video-stop.wav;
  };

  # ── 重启外壳时别再连带杀掉它拉起来的应用（2026-09-13 用户要求）──
  # caelestia.service 上游没设 KillMode → 默认 control-group：重启外壳（改 settings、
  # 重装外壳包都会触发）时，从启动器/栏里开出来的 librewolf、kitty 全在它的 cgroup 里，
  # 会被一起 SIGTERM。改成只终止主进程（qs 自己），已开的应用留着。
  systemd.user.services.caelestia.Service.KillMode = "process";

  # ── Waydroid 会话（用户级那一半）──
  # Android 容器那一半是系统服务（waydroid-container.service，NixOS 模块已 enable）；
  # 「会话」那一半是用户级的，它决定 Android 的 UI 画到**哪张 Wayland socket** 上。
  # 挂在 graphical-session.target 之后起步：本机是 uwsm 会话，实测该 target 是 active，
  # 且 uwsm 把 WAYLAND_DISPLAY=wayland-1 / XDG_RUNTIME_DIR 导进了 systemd user 环境
  # （`systemctl --user show-environment` 可见），所以手动起它时 waydroid 连得上宿主合成器。
  #
  # 【2026-09-29 起本单元不再自启动】session 交给下面的 `waydroid-gamescope.service` 独家负责
  # （它先起 gamescope，再在 gamescope 给的内层 socket 下起 session）。原因：
  # container 里那张 wayland socket 的绑定由【session 启动时的 WAYLAND_DISPLAY】决定，
  # 两个 session 抢同一张 socket 会让 container 落在错的那张上 ⇒
  # 症状 = gamescope 窗口空白/消失、画面退回宿主上那个"只能 1:1 发布 surface、比分辨率小就裁左上角"
  # 的原生窗口（2026-09-29 实测踩过两次；根因＝我误用了 `pkill -x gamescope`（匹配不到）留下的
  # 残留 gamescope 实例 + 孤儿 session 进程）。
  # 本单元保留作**手动回退**：`systemctl --user start waydroid-session` 会退回原生窗口
  # （那时把 hyprland.lua 里 `waydroid-pixel7-size` 那条规则取消注释，否则窗口会以 1080x2400 开出来）。
  # UI 不自动弹（要不要看随你）：需要时点启动器里的 "Waydroid"（包自带 Waydroid.desktop）
  # 或跑 `waydroid show-full-ui`。
  systemd.user.services.waydroid-session = {
    Unit = {
      Description = "Waydroid session (Android container session)";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.waydroid-nftables}/bin/waydroid session start";
      Restart = "on-failure";
      RestartSec = 5;
      # Android 的 lcd density。waydroid 在 session 启动时这样算
      # （`tools/actions/session_manager.py:73-80`）：先问**宿主**的 `ro.sf.lcd_density`
      # —— 宿主是 NixOS，没有 getprop，得到空串 → 落到 `GRID_UNIT_PX` 环境变量，
      # **dpi = GRID_UNIT_PX × 20** → 都没有才写 "0" 让 Android 自己决定。
      # 8 × 20 = 160 dpi，这是「没有覆盖值时」的基准密度（Android 侧现在实际生效的是覆盖值 345，
      # 见 /data/system/display_settings.xml）；160dpi 下 1dp = 1px。
      # 显示分辨率不在这里定，由 `persist.waydroid.width/height` 决定（现在 1080x2400）；
      # 「窗口能自由缩放」由 waydroid-gamescope.service 那层 gamescope 负责（见下面那段）。
      # ⚠️ 别走 `persist.waydroid.lcd_density` 那个 prop —— 实测设了也不会被读，生效的仍是 ro.sf.lcd_density。
      Environment = [ "GRID_UNIT_PX=8" ];
    };
    # 不再自启动（理由见上面那段注释）：session 归 waydroid-gamescope.service 管。
    Install.WantedBy = lib.mkForce [ ];
  };

  # ── Waydroid UI 的「缩放层」：gamescope nested（2026-09-29 用户要求固化）──
  # 要解决的矛盾：Android 侧必须保持真机 **1080x2400**（手机端串流对齐真机 1080p，
  # 由 persist.waydroid.width/height 决定），而桌面侧的窗口要能任意大小、画面还得**完整**。
  # HWC 自己那个"原生窗口"做不到：它按显示像素 1:1 发布 surface，合成器只能裁
  # （窗口小于分辨率 = 只剩左上角一块；窗口大于 = 多余区域透明）。
  # 做法：中间插一层会缩放的合成器 —— gamescope 建一个 nested 输出 1080x2400
  # （= Android 的分辨率，HWC 看到的就是 1:1 正确的），由 GPU 把整屏缩到外层窗口 405x900；
  # 窗口尺寸随你拖，画面跟着重缩放。此时 Android 的显示分辨率、给手机端的流都不变。
  # 实测要点（2026-09-29）：
  #   * 内层 socket 名由 gamescope 自己递增（gamescope-0/1/2…），**没有 --socket-name 之类开关**
  #     ⇒ 只能"先起 gamescope、由它的子进程起 session"（gamescope 会给子进程设
  #     `WAYLAND_DISPLAY=gamescope-N`，实测内层读到 gamescope-2），所以这里把 session
  #     包在 gamescope 的 `--` 里，而不是让 waydroid-session.service 自己去起。
  #   * `-r 144` = nested 输出的刷新率。写 60 时 Android 的 activeMode 也变 60Hz
  #     （`dumpsys SurfaceFlinger` 的 vsyncRate），输入到画面最多多等约 16ms
  #     —— 用户体感"比原生窗口慢半拍"；与宿主 144Hz 对齐后这个差别就没了。
  #   * 进程名坑：`pkill -x gamescope` / `pgrep -x gamescope` **匹配不到**
  #     （要用 `-f` 匹配 store 路径里的 `bin/gamescope`）—— 当天因此堆了 3 个 gamescope 实例，
  #     且残留的孤儿 session 让新 session 只回 "Session is already running"、
  #     container 继续绑旧 socket ⇒ 画面退回裁切的原生窗口。所以 ExecStartPre 必须先清场。
  #   * 代价：比原生窗口多一层合成（GPU 上复合 1080x2400 再缩放），换来尺寸自由。
  #     原生窗口仍是最快的一档，但它只能看左上角裁切的一块（除非把 Android 分辨率降到窗口尺寸，
  #     那样手机端就不是 1080p 了）。
  systemd.user.services.waydroid-gamescope = let
    # 起之前清场：残留的 gamescope 实例 + 孤儿 session（否则抢 socket，见上面说明）。
    preScript = pkgs.writeShellScript "waydroid-gamescope-pre" ''
      set -u
      export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      systemctl --user stop waydroid-session 2>/dev/null || true
      # ⚠️ 杀 session 进程必须覆盖**两种形态**：Waydroid 会把自己 daemonize 成
      # `.../.waydroid.py-wrapped`（**不带** "session start" 参数，ppid 变成 systemd --user
      # 的孤儿形态）。只按 "session start" 杀会漏掉它，而它一直占着 D-Bus 名
      # `id.waydro.Session` ⇒ 新 session 只回一句 "Session is already running" 就退出 ⇒
      # 内层脚本的 keepalive 立刻结束 ⇒ gamescope 反复重启、窗口永远建不出来（2026-09-29 实测）。
      # 下面的 regex 同时命中两副面孔，但**不碰** `... .waydroid.py-wrapped container start`
      # （那是系统服务 waydroid-container.service）。
      pkill -f "\.waydroid\.py-wrapped( session start)?$" 2>/dev/null || true
      pkill -f "bin/gamescope" 2>/dev/null || true
      # 判据用「D-Bus 名还有没有属主」，比 pgrep 可靠（daemonize 后 cmdline 会变）
      i=0
      while [ "$i" -lt 25 ]; do
        busy=0
        pgrep -f "bin/gamescope" >/dev/null 2>&1 && busy=1
        busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s id.waydro.Session >/dev/null 2>&1 && busy=1
        [ "$busy" -eq 0 ] && break
        sleep 1
        i=$((i + 1))
      done
      if busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s id.waydro.Session >/dev/null 2>&1; then
        echo "id.waydro.Session 仍有属主：清场失败，放弃本次启动（宁可不起，也不要一个绑错 socket 的窗口）" >&2
        exit 1
      fi
      sleep 1
    '';
    # 链停下来时（关窗、崩溃、systemctl stop 都算）把 session 一并收干净。
    # 为什么需要：gamescope 退出只带走它的子进程，session 那个 python 会变成孤儿继续占着
    # D-Bus 名 id.waydro.Session ⇒ 下次唤起前多一步清理，而且中间那段时间状态是"半死"
    # （container 的 socket 指向已经没了的 gamescope）。
    stopScript = pkgs.writeShellScript "waydroid-gamescope-stop" ''
      set -u
      export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      waydroid="${pkgs.waydroid-nftables}/bin/waydroid"
      "$waydroid" session stop >/dev/null 2>&1 || true
      sleep 2
      # 兜底：Waydroid daemonize 后 cmdline 不带 "session start"，两种形态都要覆盖
      pkill -f "\.waydroid\.py-wrapped( session start)?$" 2>/dev/null || true
      i=0
      while [ "$i" -lt 20 ]; do
        busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s id.waydro.Session >/dev/null 2>&1 || break
        sleep 1
        i=$((i + 1))
      done
    '';
    # gamescope 的**子进程**：跑在 gamescope 给的内层 WAYLAND_DISPLAY 上，session 一起
    # 就把 container 那张 wayland socket 绑到 gamescope 上；最后 wait 住 session
    # （session 死 ⇒ 本脚本退出 ⇒ gamescope 退出 ⇒ systemd 按 Restart 重启整条链）。
    innerScript = pkgs.writeShellScript "waydroid-gamescope-session" ''
      set -u
      waydroid="${pkgs.waydroid-nftables}/bin/waydroid"
      # 与原来 waydroid-session.service 一致：dpi = GRID_UNIT_PX × 20 = 160
      # （Android 侧实际生效的是覆盖值 345，见 /data/system/display_settings.xml）
      export GRID_UNIT_PX=8
      start_log=/tmp/waydroid-gamescope-start.log
      "$waydroid" session start > "$start_log" 2>&1 &
      i=0
      while [ "$i" -lt 90 ]; do
        "$waydroid" status 2>/dev/null | grep -q "Session:.*RUNNING" && break
        sleep 1
        i=$((i + 1))
      done
      sleep 3
      # 清场没干净时宁可失败（否则会绑定到别人的 socket，窗口看着像"空白/裁切"）
      if grep -q "already running" "$start_log" 2>/dev/null; then
        echo "session 报 already running（清场没干净）⇒ 退出，让 systemd 重跑整条链" >&2
        exit 1
      fi
      # session（重）启动会把 adbd 停掉 —— 手机端 scrcpy 靠它，这里补起来。
      /run/wrappers/bin/sudo -n "$waydroid" shell -- setprop ctl.start adbd >/dev/null 2>&1 || true
      "$waydroid" show-full-ui >/dev/null 2>&1 &
      # ⚠️ 保活用「盯 session 状态」，**不要** `wait <session pid>`：Waydroid 会把自己
      # daemonize（子进程先退出），wait 一返回就被当成"该重启" ⇒ gamescope 反复重启
      # （2026-09-29 实测：NRestarts=20、日志 45 条 already running、容器被冻成 FROZEN）。
      while :; do
        if ! "$waydroid" status 2>/dev/null | grep -q "Session:.*RUNNING"; then
          echo "session 已结束 ⇒ 退出，让 systemd 按 Restart 拉起整条链" >&2
          exit 1
        fi
        sleep 5
      done
    '';
  in {
    Unit = {
      Description = "Waydroid UI on a gamescope nested output (Android stays 1080x2400; window is freely resizable)";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
      # 【2026-09-30 实测改正】原来的「5 次 / 5 分钟」循环保护是个陷阱，已在压测里复现：
      # 任何 `systemctl stop`（关窗、graphical-session 重载、脚本清理都走它）都会把 SIGTERM
      # 发给**整个 cgroup** ⇒ gamescope 内部 fork 的 Xwayland 先死 ⇒ 它的 xwm 立刻报
      # `xwm: X11 I/O error! This is fatal. Aborting...` 并 abort()（status=6/ABRT）。
      # 于是每次 stop 都被记一次 failure，5 分钟内开关 5 次就 `start-limit-hit` ⇒ unit 永久
      # failed（必须 reset-failed 才能再起）—— 用户看到的「关窗之后再也摇不出来」。
      # 禁用启动频率限制：宁可让 Restart 一直重试，也不要卡在 failed。
      # （配合下面的 KillMode=mixed，正常情况下 stop 已经不产生 failure 了。）
      StartLimitIntervalSec = 0;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStartPre = "${preScript}";
      ExecStopPost = "${stopScript}";
      # nested 输出 1080x2400@144 → 外层窗口 405x900（初始尺寸；之后随你拖，
      # 比例由 hyprland.lua 的 gamescope-keep-aspect 保持）。
      # -S fit -F linear = 等比缩放 + 线性过滤。
      ExecStart = "${pkgs.gamescope}/bin/gamescope --backend sdl --expose-wayland -w 1080 -h 2400 -r 144 -W 405 -H 900 -S fit -F linear --force-windows-fullscreen -- ${innerScript}";
      # Restart=on-failure：**关窗就是关掉**（2026-09-29 行为 B）。前提是关窗时 gamescope
      # 干净退出（exit 0）—— 现在成立：3.16.23（26.05 那支，2026-04 的 tag）缺上游 PR #2246
      # 的 SDLBackend 修复，关窗必 SIGABRT（~CSDLBackend 里 m_SDLThread 未 join，栈是
      # ~CSDLBackend ← IBackend::Set ← steamcompmgr_exit；ValveSoftware/gamescope#1305），
      # 于是 systemd 把「关窗」当 failure 每 10s 重拉（当天还连带撞上 KernelSU 卸载那个
      # 独立 bug，已另修：unload unit 的 PATH 补了 kmod）。
      # 现在换成 unstable 的 gamescope 3.16.28（见 configuration.nix 的 overlays）⇒ 关窗
      # exit 0 ⇒ 不会自动回来；session 掉线 / gamescope 真崩（非零退出）仍会被拉起。
      # 代价（用户已知并接受）：关着的时候 container 会 FROZEN，Pixel 端串流也一起不可用。
      # ⚠️ KillMode=mixed 是**必需**的（2026-09-30 实测对照）：默认的 control-group 会把
      # SIGTERM 发给 cgroup 里**所有**进程，gamescope 内部那个 Xwayland 先死 ⇒ 它的 xwm 报
      # `X11 I/O error! This is fatal. Aborting...` ⇒ abort()（status=6/ABRT）：
      #   * `systemctl stop`（= control-group）→ Result=core-dump / status=6/ABRT
      #   * 只给主进程 SIGTERM（= mixed 的效果）→ Result=success / exit 0      ✓
      # mixed = SIGTERM 只给主进程，给它自己收尾的机会；其余进程等 TimeoutStopSec 后才 SIGKILL。
      KillMode = "mixed";
      Restart = "on-failure";
      RestartSec = 10;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };



  programs.kitty = {
    enable = true;
    settings = {
      # 字号（2026-09-13 按用户要求调小）：kitty 没有"整体缩放比例"选项，
      # 控制文字大小的就是这个 font_size，默认 11.0 pt → 现在 10.0。
      # 想再调：改这里的数字再 rebuild；临时看效果可在窗口里按 Ctrl+Shift+加/减缩放（不落盘）。
      font_size = 10.0;
      # 光标拖尾（2026-09-12 起，用户要 neovide 那种观感；kitty 没有平滑滑行/粒子，
      # cursor_trail 是官方唯一对应特效）：
      #   300  = 光标在一位停留 >300ms 后的移动才启动拖尾（默认 0 = 关）
      #   decay "0.15 0.6" = 残影最快/最慢衰减秒数（默认 "0.1 0.4"，调大＝拖尾更长）
      #   start_threshold 1 = 横/纵每移动一格都触发（默认 2）
      # 颜色沿用 cursor_trail_color 默认 none ＝ 光标背景色（现在也跟着配色变）
      cursor_trail = 300;
      cursor_trail_decay = "0.15 0.6";
      cursor_trail_start_threshold = 1;
      # 右侧缩略图（neominimap）画的是盲文点阵 U+2800–U+28FF，而 JetBrainsMono Nerd Font
      # 里没有这个区段（实测 fc-list ":charset=2800" 只有 DejaVu Sans / DejaVu Serif /
      # FreeMono / Unifont 这几族）→ 用 symbol_map 把这一段显式指给等宽的 FreeMono，
      # 否则缩略图会是一排豆腐块。FreeMono 来自系统已装的 GNU FreeFont，不需要装新包。
      symbol_map = "U+2800-U+28FF FreeMono";
      # 颜色全部来自 Caelestia 渲染出来的那份（链路见上面注释）。
      # 这里已不写任何颜色键，所以不用担心 include 之间的覆盖顺序。
      # kitty 会把 include 的路径做 ~ 展开；文件缺失时只记一条日志、不会报错停用配置。
      include = "~/.local/state/caelestia/theme/kitty.conf";
    };
  };

  # ═══════════════════ 编辑器 GUI 前端：Neovide ═══════════════════
  # neovide 本体来自 configuration.nix 的 systemPackages，这里只声明它的
  # ~/.config/neovide/config.toml（home-manager 的 programs.neovide 模块会把 settings
  # 序列化成 toml；package = null = 不再往用户 profile 里装第二份 neovide）。
  # 2026-09-16 定：窗口尺寸 1600x1000（屏幕 2560x1440）—— 尺寸不在这里配，见下面的说明；
  # 字体跟终端同一套 JetBrainsMono Nerd Font，12pt（上游默认是自带的 Fira Code 14pt，
  # 比 kitty 的 10pt 观感大一截，这里收到接近一档的位置）。
  # ⚠️ 窗口大小【不】在 neovide 里配：0.16.2 的 `--size`（以及 config 的 size）只在窗口映射前
  # 请求一次，Wayland 下会被忽略（实测 --size 400x300 依旧开成 800x600）；`--grid` 则有参数组
  # 冲突 bug 直接退出。所以尺寸写在 hypr/hyprland.lua 的窗口规则 `neovide-size` 里（合成器侧生效）。
  # 「整体缩放比例」也不在这里：它是 nvim 侧的 vim.g.neovide_scale_factor，写在
  # nvim/init.lua 的 Neovide 段（= 1.0，不额外缩放）。
  programs.neovide = {
    enable = true;
    package = null;
    settings = {
      # 字体族 + 字号。注意：neovide 里“控制字体”的官方那项其实是 nvim 的 guifont 选项
      # （见 neovide 文档 Configuration → Font），所以 nvim/init.lua 的 Neovide 段里也写了
      # 一份一模一样的 `vim.o.guifont = "JetBrainsMono Nerd Font:h10"`；这里这份是 nvim 连上
      # 之前用的首屏值（避免先闪一下默认字体）。改字号要两边一起改，或者只留 guifont 那份。
      # 2026-09-16：12pt → 11pt → 10pt（与 kitty 的 10pt 对齐）。
      # 2026-09-17：加上第二项 FreeMono —— 逗号列表就是 neovide 的字体回退链
      # （Primary, Fallback1…，见它文档 Configuration → Font），给右侧缩略图
      # （neominimap）的盲文点阵 U+2800–U+28FF 兜底；与 nvim/init.lua 里那行
      # guifont 保持一致（两处注释都写了，改的时候一起改）。
      font = {
        normal = [
          "JetBrainsMono Nerd Font"
          "FreeMono"
        ];
        size = 10.0;
      };
    };
  };

  # ═══════════════════ 编辑器：Neovim ═══════════════════
  # 插件来源 = nixpkgs（文件顶部 let 里的 nvimPlugins 列表），**加载**交给 lazy.nvim：
  # Nix 侧把这些插件的路径生成成一份 lua spec（下面那段 xdg.configFile），
  # init.lua 里 `require("lazy").setup(require("nix-plugins"), {...})` 读它。也就是：
  #   * 插件本体仍在 /nix/store —— 离线可用、随 flake.lock 可重现、不做 :TSInstall 现编；
  #   * lazy 只负责加载/开关、提供 :Lazy 与 :Lazy profile 界面，不下载也不更新
  #     （每条 spec 都带 dir = <store 路径>，lazy 视为「已安装」）。
  # 装插件 = 往顶部的 nvimPlugins 列表加一项 + rebuild；
  # 卸插件 = 从列表里删掉一行（不联网拉插件、不在 ~/.local/share/nvim 里落野插件）。
  #
  # 配置本体在 /etc/nixos/nvim/init.lua（同目录），initLua 把它读进来生成
  # ~/.config/nvim/init.lua —— 那份是指向 /nix/store 的只读软链，别直接改。
  #
  # EDITOR/VISUAL（= nvim）与 vi/vim 别名由下面三项提供。这几项以前在
  # configuration.nix 的 programs.neovim 里，2026-09-13 挪到这里，跟插件和配置放一起；
  # configuration.nix 的 environment.systemPackages 里仍留着裸 `neovim`，
  # 那样 root/其它用户（含 sudo nvim）也有编辑器可用。
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;

    # 这里只放 lazy.nvim 本体：它必须先于其它插件出现在 runtimepath 上，
    # 由 home-manager 直接铺进 packpath（~/.local/share/nvim/site/pack/hm/start），
    # 所以不需要官方文档里那段 `git clone` 的 bootstrap（本机也不让编辑器联网拉插件）。
    # 其余插件都在顶部的 nvimPlugins 列表里，由 lazy 按下面生成的 spec 加载。
    plugins = [ pkgs.vimPlugins.lazy-nvim ];

    initLua = builtins.readFile ./nvim/init.lua;
  };

  # ── lazy.nvim 的插件清单（由 Nix 生成，别手改）────────────────────────────
  # 每条 = { name, dir = <store 路径>, lazy = false }：
  #   * dir 指向 /nix/store 里的插件本体 → lazy 认为它「已安装」，不下载不更新
  #     （在 :Lazy 面板里归到本地那种，没有 install/update 动作）；
  #   * lazy = false = 启动即加载，跟改造前（全部由 packpath 自动加载）行为一致。
  #     想改成按事件/文件类型懒加载：光改这里的 lazy 不够，还得把 init.lua 里那个
  #     插件的 require(...).setup 一起挪进它的 config 回调，否则 require 找不到模块。
  # 依赖（passthru.dependencies，递归）在这里摊平 —— lazy 只认 spec 里出现过的路径，
  # 不像 home-manager 的 plugins 那样会自动带上依赖（少一个 nui，neo-tree 就直接
  # 报「模块找不到」）。
  xdg.configFile."nvim/lua/nix-plugins.lua".text =
    let
      lib = pkgs.lib;

      # 依赖闭包：自己在前、依赖在后，按 store 路径去重（用路径比较，避免深比较 attrset）
      add =
        seen: p:
        let
          path = toString p;
        in
        if builtins.any (x: toString x == path) seen then
          seen
        else
          builtins.foldl' add (seen ++ [ p ]) (p.dependencies or []);

      # lazy 面板里显示的名字 = derivation 的 pname 去掉 nixpkgs 的 "vimplugin-" 前缀
      # （vimplugin-nvim-autopairs → nvim-autopairs）。少数没有 pname 的（treesitter 的
      # queries 那批）退回目录名，并把开头的 32 位 store 哈希剪掉。
      luaName =
        p:
        let
          raw = p.pname or (baseNameOf (toString p));
        in
        lib.removePrefix "vimplugin-" (
          if builtins.match "[0-9a-z]{32}-.*" raw != null then
            lib.removePrefix "${builtins.head (lib.splitString "-" raw)}-" raw
          else
            raw
        );

      entry =
        p:
        let
          name = luaName p;
        in
        ''
          {
            name = "${name}",
            dir = "${toString p}",
            lazy = false,${
              lib.optionalString (name == "catppuccin-nvim") " -- 主题要最先加载\n            priority = 1000,"
            }
          },'';
    in
    ''
      -- ⚠️ 本文件由 home.nix 生成，不要手改：改 home.nix 顶部的 nvimPlugins 列表后 rebuild。
      -- 每个字段的含义见 home.nix 里生成这一段的那段注释。
      return {
      ${lib.concatMapStrings entry (builtins.foldl' add [] nvimPlugins)}
      }
    '';

  # ═══════════════════ 终端文件管理器：yazi / superfile ═══════════════════
  # 两个都声明「默认显示 dotfile」，但机制不一样（原因写在各段注释里）。
  #
  # yazi：上游有正式配置项，段名是 `[mgr]`（25.x 起由 `[manager]` 改名而来；
  # 写成 `[manager]` 不会报错、会被静默忽略 —— dotfile 依旧隐藏，2026-09-13 踩过）。
  # package = null =【不装第二份 yazi】：系统里那份来自 configuration.nix 的
  # environment.systemPackages，这个模块只负责生成 ~/.config/yazi/yazi.toml
  # （yazi 会把它和内置默认值合并，所以只写改动的那一项）。
  # enableZshIntegration 显式关掉：模块默认会往 zsh 里加一个 y 包装函数
  # （退出 yazi 后 cd 到最后浏览的目录），保持 shell 干净；想要就说一声。
  programs.yazi = {
    enable = true;
    package = null;
    enableZshIntegration = false;

    # 「默认打开的文本编辑器」= 上游 [opener] edit 那一条（打开文本/代码文件、空文件时用它）。
    # 上游默认 = `${EDITOR:-vi} %s` 且 block = true（把主屏让给终端里的 nvim）；
    # 2026-09-16 按用户要求改成 GUI 的 neovide：orphan = true（不阻塞 yazi，yazi 退出后
    # 窗口仍在），不用 block。
    # 为什么写一条就等于整条替换：yazi 的配置是 deserialize-over 混入，而 Opener 是 HashMap，
    # 同名键是整份覆盖而不是逐条追加（yazi-shim/src/toml/traits.rs 的
    # HashMap::deserialize_over_with 直接 insert）——所以这里只会剩下面这一条。
    # 注意 `*/` 那条文件夹规则用的第一个名字也是 edit（use = [ "edit", "open", "reveal" ]），
    # 所以「对文件夹按 Enter / 选编辑」也会走 neovide（和之前走 nvim 是同一个位置）。
    settings = {
      mgr.show_hidden = true;
      opener.edit = [
        {
          run = "neovide %s";
          desc = "Neovide";
          orphan = true;
          for = "unix";
        }
      ];
    };

    # 键位（2026-09-16）：
    #   h / j / k / l → 全部关掉（绑成 noop：yazi 的“空动作”，内部遇到它会直接把这条
    #                    chord 过滤掉，见 yazi-config/src/keymap/chord.rs 的 noop()）。
    #   后果：vim 那套字母导航全没了，导航改走这些（都是 yazi 预设、未被覆盖）：
    #     上/下移动 = <Up> / <Down>
    #     进目录     = <Enter> 或 <Right>      出目录 = <Left>
    #     历史前进/后退 = H / L（大写，与 hjkl 无关）
    #     翻页/首尾 = <PageUp>/<PageDown>、gg / G
    # 同一天还试过 n → 在当前目录开 neovide、k → 开 kitty，随后按用户要求撤掉 ——
    # 撤掉后 n 恢复 yazi 默认（跳到下一个搜索结果）；k 现在又被上面这条 noop 接管。
    # 想加回某个 shell 动作就在下面列表里补一条（prepend 会顶掉同键的默认绑定）：
    #   { on = "n"; run = "shell --orphan 'neovide .'"; desc = "Open Neovide here"; }
    # 顺带记着这种命令为什么不必自己拼路径：yazi 的 shell 命令跑在【当前标签页的 cwd】里
    # （yazi-actor/src/mgr/shell.rs: `let cwd = form.cwd.unwrap_or_else(|| cx.cwd().clone())`）。
    # 2026-10-24：`d` 默认是「移到回收站」。在 /mnt/truenas/* 这类 CIFS 挂载上，
    # trash-rs 会按 freedesktop 规范在对端文件系统根目录建 .Trash-1000 —— 那是真文件、
    # 真占 NAS 空间（只能靠快照/手删回收）。而 yazi 26.5.6 的按键规则结构体只有
    # on/run/desc/for（yazi-config/src/keymap/chord.rs），没有 `cond`，做不到「只对某个
    # 路径生效」⇒ 只能全局改：d = 永久删除（yazi 仍会弹确认框），回收站挪到 T。
    # 回滚：删掉下面两条 prepend（d/T），恢复默认 d=trash、D=remove --permanently。
    keymap.mgr.prepend_keymap = [
      {
        on = "d";
        run = "remove --permanently";
      }
      {
        on = "T";
        run = "remove";
      }
      {
        on = "h";
        run = "noop";
      }
      {
        on = "j";
        run = "noop";
      }
      {
        on = "k";
        run = "noop";
      }
      {
        on = "l";
        run = "noop";
      }
    ];
  };

  # superfile（1.3.3）：上游【没有】这个配置项 —— 配置模板里压根没有 hidden/dotfile
  # 相关键，只有一个热键（默认 `.`）用来切换；可见性状态记在数据目录的文件里，
  # 启动时按它决定：~/.local/share/superfile/toggleDotFile，内容就是 true / false。
  # 所以这里直接声明那个状态文件的初始值。
  # 实测：true 时列表里有 .zshrc/.config，false 时没有。
  # 代价：在 superfile 里按 `.` 切换时，这个文件是 /nix/store 只读软链、写不进去
  # （只在 ~/.local/state/superfile/superfile.log 记一条），下次启动仍按声明值
  # = 恒为显示 dotfile。想保留「切一次永久记住」的语义，就把下面这行删掉。
  xdg.dataFile."superfile/toggleDotFile".text = "true";

  # superfile 的配色（2026-09-16）：与 kitty / nvim 同一套链路 —— 模板交给 Caelestia
  # 用当前壁纸现算的配色渲染，渲染结果 ~/.local/state/caelestia/theme/superfile.toml 再
  # 通过一条【出库软链】接到 superfile 自己的主题目录里。为什么必须绕这一下：
  # superfile 只认「~/.config/superfile/theme/<config.toml 里 theme= 的那个名字>.toml」
  # （源码 src/internal/common/load_config.go 的 LoadThemeFile：把 Config.Theme + ".toml"
  # join 到 ThemeFolder 上，不支持绝对路径），而 Caelestia 的渲染输出目录写死在状态目录。
  # mkOutOfStoreSymlink = home-manager 建一条直接指向绝对路径的软链（不进 nix store）；
  # Caelestia 重渲染时是「临时文件 + rename」，路径本身还在，软链不会断。
  # 另一处改动在 superfile 自己生成的用户文件里（不在 Nix 管）：~/.config/superfile/config.toml
  # 的 `theme = 'caelestia'`（原来是 'catppuccin'）。
  # 回滚：删掉下面这条 + 把 config.toml 改回 'catppuccin' 即可（模板文件留着无害）。
  xdg.configFile."superfile/theme/caelestia.toml".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.local/state/caelestia/theme/superfile.toml";

  # ═══════════ 默认应用（XDG：文件管理器 / 终端 / 浏览器）＋ 隐藏条目 ═══════════
  # 生效层级：~/.config/mimeapps.list（XDG_CONFIG_HOME，由本文件生成）优先于
  # /etc/xdg/mimeapps.list 与各 XDG_DATA_DIRS 里的 mimeinfo.cache —— 所以「系统默认」
  # 在这里声明就够，不用动 NixOS 的 xdg.mime。
  #
  # 文件管理器 = yazi：nixpkgs 的 yazi 自带 yazi.desktop
  # （Exec=yazi %f, Terminal=true, MimeType=inode/directory），不必自己造 desktop 条目。
  # 改之前 inode/directory 落到了 kitty-open.desktop（kitty 的 desktop 文件也声明了这个 MIME）。
  # 浏览器 = librewolf.desktop（HM 装的那份，在 /etc/profiles/per-user/paan/share/applications）。
  # 终端另有专门约定 x-scheme-handler/terminal；更通用的那条见下面的 terminal-exec。
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "inode/directory" = [ "yazi.desktop" ];
      "text/html" = [ "librewolf.desktop" ];
      "x-scheme-handler/http" = [ "librewolf.desktop" ];
      "x-scheme-handler/https" = [ "librewolf.desktop" ];
      "x-scheme-handler/terminal" = [ "kitty.desktop" ];
    };
  };

  # 默认终端（xdg-terminal-exec，freedesktop 的 Default Terminal Execution 提案）：
  # HM 的官方模块会装 xdg-terminal-exec 本体 + 写 ~/.config/xdg-terminals.list。
  # Terminal=true 的 desktop 条目（比如上面的 yazi.desktop）在支持该规范的启动器里
  # 就靠这个列表决定「用哪个终端把它跑起来」。
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "kitty.desktop" ];
  };

  # 从启动器里藏掉两个系统自带条目 —— XDG 规范里「同 id 的文件取优先级最高的那份」，
  # ~/.local/share/applications/<id>.desktop 正好压过 /run/current-system/sw 里那份：
  #   uuctl              ← uwsm 自带（uwsm 本体是会话管理器，要继续留着，只是不要这个条目）
  #   kbd-layout-viewer5 ← fcitx5-configtool 自带（启动器里显示为 Keyboard layout viewer）
  # Hidden=true 是规范里「屏蔽下层同名条目」的写法（NoDisplay 只是「不在菜单里显示」）；
  # exec 给 `true`：条目本身不可用是刻意的，给个能解析的命令免得判成无效条目又被下层顶回来。
  # 不删包里的文件是因为要打 overlay 重建 uwsm / fcitx5 —— 见「能不用自造手段就不用」的约定。
  xdg.desktopEntries = {
    uuctl = {
      name = "uuctl";
      exec = "true";
      settings.Hidden = "true";
    };
    kbd-layout-viewer5 = {
      name = "Keyboard layout viewer";
      exec = "true";
      settings.Hidden = "true";
    };
    # 覆盖 nixpkgs 自带的 scrcpy.desktop（同名条目写在 ~/.local/share/applications，
    # 优先级高于 profile 里那份）：发行版那条跑裸 `scrcpy`，而这台 BlissOS 没有音频设备 →
    # scrcpy 的音频线程抛 UnsupportedOperationException，整个 server 被带走、窗口一闪就退
    # （表现就是「启动器里点了没反应」）。
    # 这里显式 --no-audio；--tcpip 让它自己先 adb connect（设备是 TCP 5555，重启后不用手工连）。
    #
    # 窗口尺寸（2026-09-29 定稿）：**窗口宽 = 编码宽 = 1:1** —— 画面零重采样，最清晰。
    #   * BlissOS 面板本身就是 408x900 ⇒ 窗口 408x900（`--window-width=408`）。
    #   * **只给宽度**，高度由 scrcpy 按画面比例自动算；**串流分辨率本身不受影响**（日志仍打 `Texture: 408x900`）。
    #   * 曾试 340x750（≈ 真机机身物理尺寸，本机显示器 122.7 ppi）：把 1080px 宽的 UI 压进 340px 必然丢细节，
    #     用户反馈"很糊"。**这不是显示器分辨率上限，是缩放本身** ⇒ 想清晰就 1:1，别指望"真机大小 + 清晰"兼得。
    #   * 等比拖动缩放靠 scrcpy 自带的窗口比例锁（默认开，反开关 `--no-window-aspect-ratio-lock`）+ hyprland.lua 的
    #     `scrcpy-keep-aspect` 规则 ⇒ 这里不写 `size` 规则（写了会压过「记住你拖过的尺寸」）。
    # 鼠标侧键（2026-09-29）：`--mouse-bind` 的四个字符依次是 **右键 / 中键 / 4号键 / 5号键**。
    #   * SDK 鼠标**送不出**「真」侧键 —— scrcpy 只能把它注入成一次触摸按下/抬起（带 BUTTON_BACK
    #     状态位），而绝大多数应用只看 touch、不看 button 状态 ⇒ 表现成**左键单击**（用户报的 bug）。
    #   * 真鼠标的 BTN_SIDE 在 BlissOS 上是**框架级返回**（2026-09-29 实测：往输入节点塞 BTN_SIDE
    #     后前台从 Settings 回到 Launcher；BTN_EXTRA 无反应）⇒ 用 `b` 触发 BACK 就等效原生行为，
    #     且不必把指针切到 UHID 的「捕获/相对」模式。
    #   * 故：右键/中键仍原样转发（`+`），**4号键 = BACK（`b`）**，**5号键 = 忽略（`-`）**。
    #     想要真 HID 侧键就用下面那个 console 条目（`--mouse=uhid`，代价：鼠标被捕获，LAlt/LSuper 释放）。
    scrcpy = {
      name = "scrcpy (BlissOS)";
      comment = "Stream and control BlissOS VM107 (audio off, auto-connects 192.168.2.197:5555)";
      exec = "${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=192.168.2.197:5555 --keyboard=uhid --mouse=sdk --mouse-bind=++b- --max-size=1280 --window-width=408";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = false;
      settings.StartupNotify = "false";
    };
    scrcpy-console = {
      name = "scrcpy (BlissOS, console)";
      comment = "Same as above, but runs in a terminal (shows logs) and uses a real HID mouse (captured/relative mode - for games)";
      exec = "${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=192.168.2.197:5555 --keyboard=uhid --mouse=uhid --max-size=1280 --window-width=408 --pause-on-exit=if-error";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = true;
      settings.StartupNotify = "false";
    };

    # ── LineageOS 23.2 virtio_x86_64（PVE VM111，官方 virtio 目标的现成 VM 镜像）的串流目标 ──
    # 2026-10-02 实装：**这是第一台视频编码器正常的 x86 安卓**（0xCAFE 的 Generic_x86_64 构建编码器坏，
    #   screenrecord 与 scrcpy 全挂）。差别在图形栈：virtio 目标 = `ro.hardware.egl=mesa` + `vulkan=lvp_mesa3d`
    #   （无 gralloc/minigbm 覆写），而 0xCAFE = ANGLE + SwiftShader + minigbm_upstream。
    #   * 面板 400x900 竖屏（QEMU `-global virtio-vga.xres=405/yres=900` 被取整成 400）；窗口宽 = 面板宽 ⇒ 1:1 零重采样。
    #   * adb insecure（往 persist 分区 grubenv 写了 `android_insecure_adb=1`）⇒ scrcpy 直接 `--tcpip` 自动连。
    #   * **IP 是 DHCP 来的 192.168.2.178**（MAC 变了就改这一行）。
    #   * `--no-audio`：这台 VM 没有声卡（不关音频 scrcpy server 会直接退出）。
    #   * 键鼠走 **SDK 模式**：本构建 `/dev/uhid` 权限未知，SDK 模式无依赖、最稳；键位沿用 `++b-`。
    #   * ⚠️ 已知缺陷：**进「开发者选项」会闪退**（Settings 写 `persist.logd.logpersistd.buffer` 被 sepolicy 拒）。
    scrcpy-lineage111 = {
      name = "scrcpy (LineageOS 111 virtio)";
      comment = "Stream and control LineageOS 23.2 virtio_x86_64 on PVE VM111 (auto-connects 192.168.2.178:5555)";
      exec = "${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=192.168.2.178:5555 --keyboard=sdk --mouse=sdk --mouse-bind=++b- --window-width=400";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = false;
      settings.StartupNotify = "false";
    };

    # ── BassOS「Bass: Lineout」23.2（PVE VM110 上的 x86_64 持久系统）的串流目标 ──
    # 2026-10-02 全新重装：Android 16 的 DesktopUI 构建，面板 1280x800（横向）。
    #   * adb 是 insecure 模式（`androidboot.insecure_adb=1` ⇒ `ro.adb.secure=0`，adb shell 直接是 root）
    #     ⇒ scrcpy 用 `--tcpip=` 自动连；**IP 是 DHCP 来的 192.168.2.189**（MAC 变了就会变，届时改这里）。
    #   * `--no-audio`：这台 VM 没有声卡 —— 不关掉音频会让 scrcpy server 直接退出（与 BlissOS/Waydroid 相同的坑）。
    #   * 鼠标/键盘走 **SDK 模式**：guest 的 `/dev/uhid` 是 `0660 uhid:uhid`，scrcpy 的 server 以 shell 身份跑会
    #     EACCES ⇒ 想用 uhid（真右键 + 相对模式）得先在 guest 里 `chmod 666 /dev/uhid` 并做成开机持久。
    #     键位沿用 107 上验证过的那套：`--mouse-bind=++b-`（右键/中键转发，4 号键=BACK，5 号键=忽略）。
    #   * `--max-size=1280`：面板原生宽度、不降采样（文字最清晰）；哪天掉帧再往下调（如 1024/800）。
    scrcpy-bassos = {
      name = "scrcpy (BassOS 110)";
      comment = "Stream and control BassOS (Bass: Lineout) on PVE VM110 (auto-connects 192.168.2.189:5555)";
      exec = "${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=192.168.2.189:5555 --keyboard=sdk --mouse=sdk --mouse-bind=++b- --max-size=1280 --window-width=1024";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = false;
      settings.StartupNotify = "false";
    };
    # Waydroid（Android 容器，跑在同一台 NixOS 上）的串流目标：adb 走 waydroid0 网桥
    # 192.168.240.112:5555（= `waydroid adb connect` 给的地址），宿主直接可达。
    #   * 尺寸定稿（2026-09-29 用户要求「比真机稍微大一点点、不要太糊」）= **405x900**，与原生 Waydroid 窗口同尺寸：
    #     `--window-width=405` + `--max-size=900`（较长边 2400→900 ⇒ 宽取偶 404，实测 `Texture: 404x900`）⇒ **1:1 零重采样**。
    #     Android 侧保持 1080x2400 @345 ⇒ **手机端串流对齐真机 1080p 不受影响**（那条链路是 Android 的
    #     Physical size 决定的，且每个客户端各自建自己的镜像显示）。
    #   * **`--max-size` 是掉帧的解药（2026-09-29 实测）**：Waydroid 镜像**没有硬件 H.264 编码器**
    #     （`logcat -s scrcpy` 打 `HW encoders: []`），1080x2400 全靠软件编码 —— 实测持续拖动时
    #     `media.swcodec` 吃 **264% CPU**（4 核剩 8% idle）、客户端只有 **23~48 fps**；
    #     编码降到 540x1200（`--max-size=1200`）后 CPU **138%**、**96~135 fps**；404x900 只会更轻。
    #     ⚠️ **`--max-size` 限的是「较长边」**：竖屏 1080x2400 上写 `540` 只会得到 **242x540**，塞进 540 宽的窗口
    #     里被放大 2.2 倍 ⇒ 又糊。写「想要尺寸的较长边」：要 405x900 就写 `900`。
    #     （同理，手机端那 ~17fps 也是这个软件编码器的上限，不是链路问题。）
    #   * `--no-audio`：Waydroid 的音频本来就走宿主 PipeWire 出声，再让 scrcpy 抓一路会重复。
    #   * uhid 键鼠实测可用（容器内 `/dev/uhid` = `crw-rw---- uhid:uhid`，跑起来设备内出现
    #     `N: Name="scrcpy"` + `hid-generic … VIRTUAL HID Keyboard [scrcpy]`）。
    scrcpy-waydroid = {
      name = "scrcpy (Waydroid)";
      comment = "Stream and control Waydroid (Android container on this host, 192.168.240.112:5555)";
      exec = "${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=192.168.240.112:5555 --keyboard=uhid --mouse=sdk --mouse-bind=++b- --window-width=405 --max-size=900";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = false;
      settings.StartupNotify = "false";
    };

    # ── redroid（OCI Always Free A1 上的 Android 容器）的串流目标 ──
    # 拓扑：客户端 → `ssh -L 5556:127.0.0.1:5555 oci-a1-tail`（ProxyJump: OpenWrt → Tailscale）→
    #   VPS 上 docker 容器 redroid14-ksu（Android 14, arm64）的 adbd。
    # 为什么必须先建隧道：容器 ADB **只绑 VPS 的 127.0.0.1:5555**（官方明令不许暴露公网），
    #   所以 scrcpy 不能像 BlissOS/Waydroid 那样直接 `--tcpip=<IP>` 过去。
    #   `ssh -f -N` 后台建隧道（`-o ExitOnForwardFailure=yes`：若 5556 已被占用说明隧道已在，
    #   ssh 立刻退出、不留垃圾进程），随后 `--tcpip=127.0.0.1:5556` 会让 scrcpy 自己先 adb connect。
    # 三个关键参数（2026-09-28 排查定稿，详见 ~/Downloads/redroid-scrcpy-stutter-20260928.md）：
    #   * `--video-buffer=200` —— **卡顿的真正解药**。跨洋 RTT ~300ms，帧是**成团到达**的，
    #     scrcpy 默认把"到晚了"的帧成批丢弃 ⇒ 客户端显示帧率塌到个位数（日志里成片
    #     `N fps (+M frames skipped)`）。加 200ms 缓冲改为按帧时间戳平滑播放 ⇒ 同一负载实测
    #     14–27 fps。代价只有 +200ms 延迟（跨洋本身已 300ms，很划算）。嫌顿可调到 300。
    #   * `--max-fps=30 --video-bit-rate=4M` —— 该容器**无 GPU**（SwiftShader 软件渲染 + 软件编码），
    #     只有 2 vCPU；实测码率需求仅 65–162 kbps，4M 是上限而非负担。
    #   * `--window-width=400` —— 设备分辨率是 **400x896（宽高必须 16 对齐，否则 H.264 编码器
    #     直接 EINVAL、帧率掉到个位数）**，窗口 1:1 ⇒ 零重采样最清晰；等比拖动缩放靠 scrcpy
    #     自带的窗口比例锁 + hyprland.lua 的 `scrcpy-keep-aspect` 规则。
    #   注意：设备画面是**按需出帧**的，静止时 `--print-fps` 显示 0 fps 属正常（不是卡死）。
    scrcpy-redroid = {
      name = "scrcpy (redroid VPS)";
      comment = "Stream the redroid Android 14 container on the OCI VPS (auto-builds the SSH tunnel)";
      exec = "sh -c \"ssh -f -N -o ExitOnForwardFailure=yes -o ConnectTimeout=12 -o ServerAliveInterval=20 -L 5556:127.0.0.1:5555 oci-a1-tail; exec ${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=127.0.0.1:5556 --mouse=sdk --max-fps=30 --video-bit-rate=4M --video-buffer=200 --window-width=400\"";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = false;
      settings.StartupNotify = "false";
    };
    # 同上，但在终端里跑：能看日志、带 `--print-fps`（每秒钟打一次实际帧率，排查卡顿时用）。
    scrcpy-redroid-console = {
      name = "scrcpy (redroid VPS, console)";
      comment = "Same as above but in a terminal (shows logs + live fps counter)";
      exec = "sh -c \"ssh -f -N -o ExitOnForwardFailure=yes -o ConnectTimeout=12 -o ServerAliveInterval=20 -L 5556:127.0.0.1:5555 oci-a1-tail; exec ${pkgs.scrcpy}/bin/scrcpy --no-audio --tcpip=127.0.0.1:5556 --mouse=sdk --max-fps=30 --video-bit-rate=4M --video-buffer=200 --window-width=400 --print-fps --pause-on-exit=if-error\"";
      icon = "scrcpy";
      categories = [ "Utility" "RemoteAccess" ];
      terminal = true;
      settings.StartupNotify = "false";
    };

    # 覆盖包自带的 `Waydroid.desktop`（同名 + HM 的 applications 目录优先级更高 ⇒ 盖住系统那份）。
    # 包自带那条的 Exec 是**裸 `waydroid`**（点了基本等于没反应）；而 Android 应用那些
    # `waydroid.<包名>.desktop` 是 Waydroid 运行时生成在 ~/.local/share/applications 里的，改不了 ——
    # 所以这条是唯一能控的入口，必须让它走 systemd。
    # 为什么必须走 systemd：`waydroid app launch <包名>` / `waydroid show-full-ui` 这类命令会
    # **在调用者的环境里**按需拉起一个 session —— 从 launcher 点就是在宿主
    # `WAYLAND_DISPLAY=wayland-1` 下拉起来 ⇒ container 的 wayland socket 绑到宿主 ⇒
    # 画面变成 HWC 原生窗口（640x400 这种"显示器比例的小窗 + 放大的左上角"，因为窗口比
    # Android 的 1080 窄，只能 1:1 显示左上角一块）。2026-09-29 用户实测。
    # 【2026-10-01 改为 restart】原设计用 `start`（对已在跑的单元是 no-op，窗口本来就在）。
    # 2026-10-01 踩到它漏掉的第三种状态：宿主 Hyprland 因 explicit-sync 协议错误
    # （`wp_linux_drm_syncobj_surface_v1 … Missing buffer`）**单方面断开** gamescope 的
    # Wayland 连接，而 gamescope 打完 `Wayland display connection closed by server (fatal)`
    # 后**没有退出** ⇒ systemd 仍认为 unit active、宿主上窗口却已消失。此时点图标 = `start`
    # = 空操作 ⇒「waydroid 起不来」，而其实容器和 Android 都好好的。
    # 所以这里改用 `restart`：unit 活着也重启（= 唯一的自救入口），unit 已停则等同于启动。
    # 代价（已知并接受）：正常运行时误点会重启整条链，Android 重新 boot、窗口约 1~2 分钟才回来。
    Waydroid = {
      name = "Waydroid";
      genericName = "Android Container";
      comment = "Show/restore the Waydroid UI (restarts waydroid-gamescope.service)";
      exec = "systemctl --user restart waydroid-gamescope";
      icon = "waydroid";
      categories = [ "X-WayDroid-App" "Utility" ];
      terminal = false;
    };
  };

  # ═══════════════════ 浏览器：LibreWolf ═══════════════════
  # 包从 configuration.nix 挪到这里，跟 profile / 自定义 CSS / 设置一起由 home-manager 管。
  #
  # 这个 profile 分两层，别混淆：
  #   * 声明层（进 /nix/store，随 generation 回滚）：settings → profile 的 user.js、
  #     userChrome → chrome/userChrome.css、profiles.ini 与 profile 名，全由本文件生成。
  #     代价：settings 里的项每次启动强制生效（about:config 改不动），要改就改这里再 rebuild。
  #   * 数据层（不可声明、不随回滚、要自己备份）：cookies、登录态、tab/session、
  #     扩展本体与扩展数据、书签密码等，是 ~/.librewolf/default/ 里的普通文件，
  #     2026-09-11 从 Windows 侧 LibreWolf 155 挑选后搬来（只搬数据，没搬缓存/遥测）。
  #     备份做法：tar 一份 ~/.librewolf/default 即可（没有 nix 层面的自动回滚兜底）。
  #
  # 用 nixpkgs-unstable 的包：26.05 稳定版是 154，而 Windows 那份 profile 是 155 写的，
  # 版本降级会触发 places/cookies 的「数据库来自更新版本」保护（书签历史直接不可用、
  # cookies 有被弃用的风险），所以直接对齐 Windows 的 155.0.1-1。
  programs.librewolf = {
    enable = true;
    package = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system}.librewolf;

    profiles.default = {
      id = 0;
      isDefault = true;

      settings = {
        "toolkit.legacyUserProfileCustomizations.stylesheets" = true; # 让下面的 userChrome 生效
        "browser.startup.homepage" = "https://google.com";
        "browser.startup.page" = 3; # 启动恢复上次会话（tab 全靠这条）
        # 崩溃/异常退出（VM 重启、被 kill）后也自动恢复会话，而不是默默丢掉。
        # 原 profile 里这条是 false（Firefox/LibreWolf 默认），后果是：只要上次不是"点关闭
        # 正常退出"，recovery.jsonlz4 就一直躺在那儿没人用，打开就是空窗口。
        "browser.sessionstore.resume_from_crash" = true;
        "browser.sessionstore.max_tabs_undo" = 9999;
        "browser.sessionstore.restore_on_demand" = true;
        "browser.sessionstore.restore_tabs_lazily" = true;
        "browser.tabs.warnOnClose" = true;
        "browser.sessionstore.warnOnQuit" = true;
        "browser.warnOnQuit" = true;
        "browser.warnOnQuitShortcut" = true;
        # 顶部工具栏的自定义布局（Firefox 的 browser.uiCustomization.state）。
        # 2026-09-12 从 ~/.librewolf/default/prefs.js 读出后固化在这里。
        # 代价（和别的 settings 一样）：以后在界面上拖按钮/加弹簧，下次启动会被这条声明覆盖回去；
        # 想改布局就改完告我一声（或自己改这里）再 rebuild。
        "browser.uiCustomization.state" = ''
          {
            "currentVersion": 26,
            "dirtyAreaCache": [
              "nav-bar",
              "vertical-tabs",
              "PersonalToolbar",
              "TabsToolbar",
              "widget-overflow-fixed-list",
              "unified-extensions-area",
              "toolbar-menubar"
            ],
            "newElementCount": 135,
            "placements": {
              "PersonalToolbar": [],
              "TabsToolbar": [
                "tabbrowser-tabs",
                "new-tab-button"
              ],
              "nav-bar": [
                "sidebar-button",
                "personal-bookmarks",
                "customizableui-special-spring123",
                "customizableui-special-spring124",
                "customizableui-special-spring130",
                "customizableui-special-spring132",
                "customizableui-special-spring133",
                "urlbar-container",
                "customizableui-special-spring131",
                "customizableui-special-spring129",
                "customizableui-special-spring128",
                "customizableui-special-spring127",
                "customizableui-special-spring126",
                "customizableui-special-spring125",
                "_testpilot-containers-browser-action",
                "developer-button",
                "unified-extensions-button",
                "vertical-spacer",
                "forward-button",
                "back-button"
              ],
              "toolbar-menubar": [
                "menubar-items"
              ],
              "unified-extensions-area": [
                "mozilla_cc3_internetdownloadmanager_com-browser-action",
                "chrome-mask_overengineer_dev-browser-action",
                "firefox_ghostery_com-browser-action",
                "_3c078156-979c-498b-8990-85f7987dd929_-browser-action",
                "gemini-voyager_nagi-ovo-browser-action",
                "_74145f27-f039-47ce-a470-a662b129930a_-browser-action",
                "adguardadblocker_adguard_com-browser-action",
                "_3c6bf0cc-3ae2-42fb-9993-0d33104fdcaf_-browser-action",
                "sponsorblocker_ajay_app-browser-action",
                "_5efceaa7-f3a2-4e59-a54b-85319448e305_-browser-action",
                "ublock0_raymondhill_net-browser-action",
                "firefox_tampermonkey_net-browser-action",
                "_a6c4a591-f1b2-4f03-b3ff-767e5bedf4e7_-browser-action",
                "canvasblocker_kkapsner_de-browser-action",
                "jid1-5fs7itlscuazbgwr_jetpack-browser-action",
                "_9ce99d37-4a5e-409a-a04b-0f3f50491bc7_-browser-action",
                "newtaboverride_agenedia_com-browser-action",
                "_36bdf805-c6f2-4f41-94d2-9b646342c1dc_-browser-action",
                "_c3c10168-4186-445c-9c5b-63f12b8e2c87_-browser-action",
                "_a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad_-browser-action",
                "_762f9885-5a13-4abd-9c77-433dcd38b8fd_-browser-action",
                "_b9acf540-acba-11e1-8ccb-001fd0e08bd4_-browser-action",
                "_62e31096-34e6-4503-8806-3d7a6004a1f4_-browser-action",
                "treestyletab_piro_sakura_ne_jp-browser-action",
                "_446900e4-71c2-419f-a6a7-df9c091e268b_-browser-action",
                "minyt_example_org-browser-action",
                "danabok16_gmail_com-browser-action",
                "_5cce4ab5-3d47-41b9-af5e-8203eea05245_-browser-action",
                "_531906d3-e22f-4a6c-a102-8057b88a1a63_-browser-action",
                "_7a7a4a92-a2a0-41d1-9fd7-1e92480d612d_-browser-action",
                "_e58d3966-3d76-4cd9-8552-1582fbc800c1_-browser-action",
                "jid1-zadieub7xozojw_jetpack-browser-action",
                "tab-session-manager_sienori-browser-action",
                "_60f82f00-9ad5-4de5-b31c-b16a47c51558_-browser-action",
                "_a8f7e9c2-4d3b-4a1e-9f8c-7b6d5e4a3c2b_-browser-action"
              ],
              "vertical-tabs": [],
              "widget-overflow-fixed-list": [
                "firefox-view-button",
                "privatebrowsing-button",
                "save-page-button",
                "import-button",
                "downloads-button",
                "fxa-toolbar-menu-button"
              ]
            },
            "seen": [
              "developer-button",
              "screenshot-button",
              "fxms-bmb-button",
              "adguardadblocker_adguard_com-browser-action",
              "_9ce99d37-4a5e-409a-a04b-0f3f50491bc7_-browser-action",
              "mozilla_cc3_internetdownloadmanager_com-browser-action",
              "firefox_tampermonkey_net-browser-action",
              "jid1-5fs7itlscuazbgwr_jetpack-browser-action",
              "newtaboverride_agenedia_com-browser-action",
              "_5efceaa7-f3a2-4e59-a54b-85319448e305_-browser-action",
              "_a6c4a591-f1b2-4f03-b3ff-767e5bedf4e7_-browser-action",
              "canvasblocker_kkapsner_de-browser-action",
              "_36bdf805-c6f2-4f41-94d2-9b646342c1dc_-browser-action",
              "_c3c10168-4186-445c-9c5b-63f12b8e2c87_-browser-action",
              "_a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad_-browser-action",
              "_762f9885-5a13-4abd-9c77-433dcd38b8fd_-browser-action",
              "_b9acf540-acba-11e1-8ccb-001fd0e08bd4_-browser-action",
              "sponsorblocker_ajay_app-browser-action",
              "_3c6bf0cc-3ae2-42fb-9993-0d33104fdcaf_-browser-action",
              "_62e31096-34e6-4503-8806-3d7a6004a1f4_-browser-action",
              "minyt_example_org-browser-action",
              "danabok16_gmail_com-browser-action",
              "_5cce4ab5-3d47-41b9-af5e-8203eea05245_-browser-action",
              "_446900e4-71c2-419f-a6a7-df9c091e268b_-browser-action",
              "_f4961478-ac79-4a18-87e9-d2fb8c0442c4_-browser-action",
              "gemini-voyager_nagi-ovo-browser-action",
              "_74145f27-f039-47ce-a470-a662b129930a_-browser-action",
              "_testpilot-containers-browser-action",
              "treestyletab_piro_sakura_ne_jp-browser-action",
              "_3c078156-979c-498b-8990-85f7987dd929_-browser-action",
              "ublock0_raymondhill_net-browser-action",
              "firefox_ghostery_com-browser-action",
              "_531906d3-e22f-4a6c-a102-8057b88a1a63_-browser-action",
              "_7a7a4a92-a2a0-41d1-9fd7-1e92480d612d_-browser-action",
              "_e58d3966-3d76-4cd9-8552-1582fbc800c1_-browser-action",
              "chrome-mask_overengineer_dev-browser-action",
              "jid1-zadieub7xozojw_jetpack-browser-action",
              "tab-session-manager_sienori-browser-action",
              "simple-tab-groups_drive4ik-browser-action",
              "reset-pbm-toolbar-button",
              "ai-window-toggle",
              "_60f82f00-9ad5-4de5-b31c-b16a47c51558_-browser-action",
              "_a8f7e9c2-4d3b-4a1e-9f8c-7b6d5e4a3c2b_-browser-action"
            ]
          }'';
        # LibreWolf 的 mozilla.cfg 里默认 dom.security.https_only_mode.upgrade_local=true：
        # HTTPS-Only 连「本地/私网地址」也升级成 https。内网服务（Hermes WebUI
        # http://192.168.2.120:30433、PVE 8006、OpenClash 面板 9090/3000…）全是明文 HTTP，
        # 被升级后只会拿到 SSL_ERROR_RX_RECORD_TOO_LONG。关掉「升级本地地址」，公网照旧保护。
        "dom.security.https_only_mode.upgrade_local" = false;
        # 2026-09-19 Web Push：LibreWolf 的硬化默认把 dom.push.connection.enabled 关掉（只留
        # 页面开着时的 SSE/WS），所以 ntfy 这类站点勾不了「后台通知」。打开推送传输层后，
        # 「浏览器在跑、标签页在后台/窗口最小化」也能收到系统通知；完全退出浏览器时消息会
        # 留在 Mozilla autopush（TTL 内），下次启动 LibreWolf 才弹 —— 桌面端没有系统级推送
        # 守护进程，这点和手机 App 不同。前提：能连 updates.push.services.mozilla.com。
        "dom.push.enabled" = true;            # 本来就是默认值，显式写出来免得被硬化配置改掉
        "dom.push.connection.enabled" = true; # ← 关键：LibreWolf 默认 false，推送连接就靠它
        "intl.locale.requested" = "en-US,zh-CN";
        "font.name.sans-serif.zh-CN" = "JetBrainsMono Nerd Font Propo";
        "font.size.variable.x-western" = 14;
      };

      # 从 Windows profile 原样搬来的自定义 CSS（放在 flake 里 → 改了就 rebuild）。
      userChrome = builtins.readFile ./librewolf/userChrome.css;
    };
  };

  # ═══════════════════ 用户级软件包 ═══════════════════
  home.packages = with pkgs; [
    scrcpy # Android 串流/远控客户端（scrcpy 4.x，连 BlissOS VM107）
    android-tools # 提供 adb（scrcpy 需要；也方便直接 adb shell）
    hyprpolkitagent # polkit 认证弹窗（Caelestia 不带）
    qt6Packages.fcitx5-configtool # 输入法设置界面
    # 注：早期自己拼 shell 时装的 networkmanagerapplet（托盘网络图标）已于 2026-09-16 删掉 ——
    # 竖栏的网络状态图标（statusIcons 里的 network）与 Wi-Fi 面板是 Caelestia 自己实现的。

    # Caelestia CLI 的外部依赖：这些在 Nix 里只是它构建时的 buildInputs，
    # 不会自动进用户 profile，必须显式装上，否则剪贴板/截图/录屏/重启外壳都会失效。
    quickshell # 提供 `qs`（外壳的 kill / ipc）
    fuzzel # 剪贴板、emoji 选择器
    cliphist # 剪贴板历史
    swappy # 截图编辑器
    libnotify # notify-send
    psmisc # killall
    grim
    slurp
    wl-clipboard
    hyprpicker # 取色器
    gpu-screen-recorder # caelestia record
    # 壁纸守护进程（原 swww，nixpkgs 里已改名为 awww），由 hyprland.lua 的 hyprland.start
    # 里 exec 拉起；外壳自己不再画壁纸，理由与过渡命令见上面 cli.settings.wallpaper.postHook。
    awww
    moonlight-qt # Moonlight 客户端：串流 Windows 主机上的 Sunshine
    ddcutil # 外接显示器亮度（DDC/CI）：Caelestia 亮度条/亮度键的后端；
            # 缺了它外壳会静默回退到 brightnessctl，而本机根本没有背光设备

    # 终端屏保（drift，https://github.com/phlx0/drift）：空闲若干秒后把终端变成
    # 动态壁纸，按任意键回到提示符。包定义在 ./pkgs/drift.nix —— 上游 flake 的
    # vendorHash 是占位符（作者自己让人 nix build 一次再回填），且钉了 unstable 的
    # nixpkgs，所以像 neominimap 那样 vendored 一份走我们自己的 nixpkgs。
    (pkgs.callPackage ./pkgs/drift.nix { })

    # 键盘 → 虚拟 Xbox 手柄（见下面 systemd.user.services.evsieve-pad）
    evsieve
  ];

  # ═══════════════════ 桌面配置（软链进 ~/.config）═══════════════════
  # Hyprland 0.55 起配置用 Lua：~/.config/hypr/hyprland.lua
  xdg.configFile."hypr/hyprland.lua".source = ./hypr/hyprland.lua;

  # niri 试用配置（见 configuration.nix 的 programs.niri 段）
  xdg.configFile."niri/config.kdl".source = ./niri/config.kdl;

  # driftwm 试用配置（配置本体写在这里，由 pkgs.formats.toml 生成 TOML；
  # 见 configuration.nix 的 driftwm 段）。目标：尽量贴 lilith 的手感。
  xdg.configFile."driftwm/config.toml".source = (pkgs.formats.toml { }).generate "driftwm-config.toml" {
    mod_key = "super";
    # 悬停即 focused ⇒ 边框按 border_color_focused 亮起。
    # lilith 也没有独立 hover 态（只有 focused / urgent / unfocused）。
    focus_follows_mouse = true;

    navigation = {
      drift = 0.8;        # 视角滑行惯性：0 = 松手即停，1 = 最飘
      camera_speed = 0.25; # 相机插值系数，越小越「软」
      mouse_speed = 1.0;
      trackpad_speed = 1.0;
      edge_pan = {
        zone = 100.0;
        speed_min = 4.0;
        speed_max = 10.0;
      };
    };

    zoom = {
      mouse_speed = 1.0;
      fit_padding = 80.0;
    };

    snap = {
      enabled = true;
      gap = 8.0;          # 吸附后窗口间距（canvas px）
      distance = 28.0;    # 距边缘多近开始吸（screen px）
      break_force = 40.0; # 拽开需要多大力（screen px）
      corners = true;
      centers = false;
    };

    decorations = {
      border_width = 3;
      border_color = "#333333";
      border_color_focused = "#66ccff";
    };
  };
  # Caelestia 的「用户模板」：~/.config/caelestia/templates/ 下的每个文件都会被
  # Caelestia 的 CLI 在换壁纸/换配色时用当前配色重渲染一遍，写到
  # ~/.local/state/caelestia/theme/<同名文件>。这里用 HM 声明这两份模板的副本
  # （真正的渲染是 Caelestia 自己做的，没有自造脚本；样式与颜色名见两个源文件里的注释）：
  #   kitty.conf                → kitty 的 include 目标（终端配色）
  #   catppuccin-overrides.lua  → nvim 的 color_overrides（编辑器配色）
  #   superfile.toml            → superfile 的主题文件（文件管理器配色，见上面 superfile 段）
  xdg.configFile."caelestia/templates/kitty.conf".source = ./caelestia/kitty.conf;
  xdg.configFile."caelestia/templates/catppuccin-overrides.lua".source = ./caelestia/catppuccin-overrides.lua;
  xdg.configFile."caelestia/templates/superfile.toml".source = ./caelestia/superfile.toml;
  # 注：fuzzel（Super+V 的剪贴板列表 / Super+. 的 emoji 列表）不需要我们自己接模板 ——
  # Caelestia CLI 的 utils/theme.py:apply_fuzzel() 每次换配色都会用它的内置模板重写
  # ~/.config/fuzzel/fuzzel.ini（颜色取自当前壁纸调色板）。自己再声明一份会跟它打架
  # （实测：CLI 的 atomic_write 会覆盖 HM 建的软链）。2026-09-16 试过后撤掉了。

  # ═══════════════════ 会话环境变量 ═══════════════════
  home.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD"; # Intel 核显 VA-API
    NIXOS_OZONE_WL = "1";
    ELECTRON_OZONE_PLATFORM_HINT = "auto";
    MOZ_ENABLE_WAYLAND = "1";
    QT_QPA_PLATFORM = "wayland;xcb";
    GDK_BACKEND = "wayland,x11";
  };

  # ═══════════════════ 光标主题（Windows 11 / Jepri，「candy」深色小号）═══════════════════
  # 主题本体**不进 nix store、不进这个公开仓库**：包自带的 Agreement.txt 明确禁止再分发
  # （"You're NOT allowed to Distribute the pack files in any way"），所以转换后的 xcursor
  # 主题以本机资产形式放在 ~/.local/share/icons/W11-dark-candy-small/，重建配方见 README
  # 「光标主题」一节（换机器/重装要照它重做一次）。
  # 被找到靠 XCURSOR_PATH（/etc/set-environment 里已含 $HOME/.local/share/icons）；
  # 用哪个名字由 hypr/hyprland.lua 的 hl.env("XCURSOR_THEME"/"HYPRCURSOR_THEME") 指定。
  # 这里补的是 GTK/X11 那一路：它们读 gsettings(dconf)，不看环境变量。
  # （HM 的开关叫 `dconf.enable`，默认就开；系统侧 `programs.dconf.enable` 已在 configuration.nix 打开。）
  dconf.settings."org/gnome/desktop/interface" = {
    cursor-theme = "W11-dark-candy-small";
    cursor-size = 32;
  };

  # ═══════════════════ zsh ═══════════════════
  programs.zsh = {
    enable = true;
    # compinit 现在由 home-manager 自己跑（zsh-autocomplete 那行是注释状态）。
    # ⚠️ 这两个开关要和下面 zinit 段里的 autocomplete 那行**一起**动：
    # 重新启用 zsh-autocomplete 时，要把它那行取消注释、并把这里改回
    # enableCompletion = false —— 它的 README 要求「删掉所有 compinit 调用」，
    # 其中 Nix 一节的原话就是 programs.zsh.enableCompletion = false
    # （那一关会连带丢掉 HM 夹带的 nix-zsh-completions，记得在 home.packages 里补回来）。
    enableCompletion = true;
    # 插件改由 zinit 统一管理（见下面 initContent 顶部的 zinit 段）。
    # HM 这两个开关各自会 source 一份插件，和 zinit 同时开就是重复加载
    # （autosuggestions 会叠两套 widget、syntax-highlighting 会重复包 zle）→ 关掉。
    autosuggestion.enable = false;
    syntaxHighlighting.enable = false;
    history = {
      size = 10000;
      save = 10000;
      share = true;
    };
    initContent = ''
      # ── zinit（zsh 插件管理器）＋ 插件 ──────────────────────────
      # 本体来自 nixpkgs（钉版本，不走官网那条 curl | sh 的在线引导脚本）；
      # 插件由 zinit 自己 clone 到 ~/.local/share/zinit/plugins/。
      # 以后加插件就是在下面加一行：zinit light <user>/<repo>。
      source ${pkgs.zinit}/share/zinit/zinit.zsh

      # 加载顺序有硬要求，别乱挪：
      # ① zsh-autocomplete：**2026-09-16 起暂时停用**（用户要先只用 autosuggestions +
      #    fzf-tab 跑一段时间看看）。它与 fzf-tab 抢同一套补全 UI —— 实测两者一起开时
      #    Tab 归 fzf-tab、但 autocomplete 自己的「边走边列」不生效，空行按 ↑ 还会报
      #    `command not found: _autocomplete__history_lines` / `_autocomplete__unambiguous`。
      #    想启用：取消下面这行注释，并把 programs.zsh.enableCompletion 改回 false
      #    （它要自己接管 compinit），且必须排在所有插件最前面加载。
      # zinit light marlonrichert/zsh-autocomplete
      # ② fzf-tab 要在 compinit 之后、在会包 widget 的插件（autosuggestions /
      #    syntax-highlighting）之前 —— 见它的 README 安装说明。
      zinit light Aloxaf/fzf-tab
      zinit light zsh-users/zsh-autosuggestions

      zsh-newuser-install() { :; }
      if command -v fastfetch >/dev/null 2>&1; then
        fastfetch
      fi
      if command -v zoxide >/dev/null 2>&1; then
        eval "$(zoxide init zsh)"
      fi
      source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
      [[ -r $HOME/.p10k.zsh ]] && source $HOME/.p10k.zsh

      # drift（终端屏保）：空闲 DRIFT_TIMEOUT 秒后自动开始播放，按任意键回到提示符。
      # 不想要就删掉这段（或直接 drift 手跑）。场景/主题：drift --showcase
      if command -v drift >/dev/null 2>&1; then
        export DRIFT_TIMEOUT=180
        eval "$(drift shell-init zsh)"
      fi

      # 语法高亮必须**最后**加载（zsh-syntax-highlighting FAQ：要在所有自定义 widget 之后）
      zinit light zsh-users/zsh-syntax-highlighting
    '';
  };

  home.file.".p10k.zsh".source = ./p10k.zsh;
}
