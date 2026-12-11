<p align="center"><img src="docs/logo.png" width="128" alt="SoundStay icon"></p>

# SoundStay

[English](README.md) | **中文**

**声音不跑丢：选好的声音设备，不会被系统抢走。**

连上 AirPods、蓝牙耳机或无线麦克风（DJI Mic、Rode 这类），macOS 就把声音切过去，不管你要不要。无线麦甚至会抢走**输出**，可它根本没有喇叭。SoundStay 锁定你的输出和输入，系统一切走就立刻切回来。

它还能直接替代系统电池图标：菜单栏显示 Mac 电量，点开就能看到每个蓝牙设备还剩多少电，快没电前提醒你。

## 锁定声音设备

- **锁定声音输出 / 锁定声音输入**（默认都关，即 macOS 原本的行为；在「设置 → 声音」或菜单里直接开关）。锁定后，只有在 SoundStay 菜单里选的设备才会成为新的锁定；新设备连上、戴上 AirPods、在控制中心或系统设置里切换，都会被立刻切回来。
- 锁定的设备断开时，退回到你之前在菜单里选过、还连着的那个，而不是 macOS 随便挑的。比如：输入锁在麦克风上，戴上 AirPods 输入还是麦克风；拔掉麦克风，输入回到你之前用过的内建麦，AirPods 保持高音质。
- 在菜单里直接切换输入 / 输出设备。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-sound-zh-dark.png">
  <img src="docs/settings-sound-zh-light.png" alt="「声音」页：锁定输出和输入" width="480">
</picture>

## 电量提醒

- 列出所有已连接蓝牙设备：AirPods（左 / 右 / 盒）、会向 macOS 上报电量的耳机和麦克风（如 DJI Mic）、支持标准电池服务的第三方 BLE 鼠标键盘。
- 低电量提醒：提醒线可选 10 / 20 / 30%（默认 20%），到线提醒一次，降到一半再提醒一次；充上电后重新计。可以按设备关掉提醒。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-alerts-zh-dark.png">
  <img src="docs/settings-alerts-zh-light.png" alt="「提醒」页：什么时候提醒、提醒哪些设备" width="480">
</picture>

## 推荐用法：直接替代系统电池图标

SoundStay 默认就在菜单栏显示这台 Mac 的电量，系统自带的电池图标就重复了。把它关掉（系统设置 → 控制中心 → 电池 → 关闭「在菜单栏中显示」），让 SoundStay 常驻在那个位置：电量只占一个图标，声音锁定和设备电量随时点开就有。

<p><img src="docs/menubar.png" width="245" alt="SoundStay 常驻在菜单栏、替代系统电池图标的位置"></p>

- 8 种菜单栏样式。**经典**就是系统自带的电池图标：一样大、充电时一样的闪电，百分比也和系统一样放在图标前面；**经典无数字**是同一个图标、不显示数字。胶囊、数字用彩色显示百分比。4 种只用图形、看形状就知道还剩多少（见下图）：点阵、月相、天气、沙漏。除两种经典外都按电量变色（绿 → 黄 → 橙，到提醒线变红），充电时加一个闪电。
- 在菜单里点任意设备，菜单栏就改成显示它的电量。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/styles-zh-dark.png">
  <img src="docs/styles-zh-light.png" alt="4 种纯图形菜单栏样式在不同电量和充电时的样子">
</picture>

**设置**（菜单 → 设置…，⌘,）：4 个标签页——通用（开机启动、语言：跟随系统 / 中文 / English、隐藏系统电池图标）、外观（菜单栏样式，纯图形样式会预览各档电量）、提醒、声音。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-appearance-zh-dark.png">
  <img src="docs/settings-appearance-zh-light.png" alt="「外观」页：选样式，纯图形样式会预览各档电量" width="480">
</picture>

## 为什么蓝牙麦克风会被当成耳机？

经典蓝牙里没有「纯麦克风」这种音频协议。无线麦要把声音传给电脑，唯一的标准方式是免提协议（HFP），而 HFP 规定的就是耳机：麦克风**加**听筒。所以麦克风会向系统报告自己是耳机，macOS 就把它当成可以放声音的设备。这一层在 Mac 上改不了，SoundStay 只能在系统切错之后切回来。如果你的麦带 USB-C 接收器，插接收器用就完全没有这个问题，音质也更好。

## 安装

1. 在 [Releases](../../releases) 下载 `SoundStay-vX.Y.Z-macos.zip`，解压后把 **SoundStay.app** 拖进「应用程序」。
2. 打开它。这个版本没有经过苹果公证，第一次打开会被拦下：到 **系统设置 → 隐私与安全性**，点 **仍要打开**。（也可以在终端跑一次 `xattr -dr com.apple.quarantine /Applications/SoundStay.app`。）
3. 弹出**蓝牙**（读电量要用）和**通知**权限时，都点允许。

**从 DeviceBar 升级**（0.3.0 之前叫这个名字）：第一次打开会自动带上原来的设置。退出并删掉旧的 DeviceBar.app，再允许一次蓝牙和通知——app 的身份变了，macOS 会重新问。

需要 macOS 13 及以上；通用版本，Apple 芯片和 Intel 都能用。从「应用程序」里第一次运行时会自动加入登录项，可以在 系统设置 → 通用 → 登录项 里管理。

装好后建议关掉系统自带的电池图标，让 SoundStay 常驻在那个位置，见上面的「推荐用法：直接替代系统电池图标」。

## 限制

- **暂不支持**：通过 Unifying / Bolt 接收器连接的罗技设备、雷蛇等使用厂商私有协议的设备、游戏手柄，以及 iPhone / iPad / Apple Watch 的电量。
- 第三方耳机只有在向 macOS 上报电量时才能显示。
- AirPods 和耳机的电量来自 macOS 蓝牙框架里未公开的属性（和控制中心显示的是同一份数据）。以后的 macOS 如果去掉了它们，SoundStay 会显示「—」而不是数字。

## 从源码构建

只要 Command Line Tools，不需要 Xcode。

```bash
./scripts/bundle.sh                 # → build/SoundStay.app 和 build/SoundStay-v<版本>-macos.zip
swift run SoundStay --dump          # 打印它看到的电量和声音设备
swift run SoundStay --check         # 切换与提醒逻辑的自检
```

## 隐私

不联网，不上报任何数据。设置存在 app 自己的偏好设置里（`dev.popring.soundstay`）。锁定每次把设备切回来，都会在 `~/Library/Logs/SoundStay.log` 记一行，方便查声音为什么变了。

## 许可

MIT
