<p align="center">
  <img src="Tools/AppIcon-README.png" width="96" height="96" alt="">
</p>
<h1 align="center">MSI Control for macOS</h1>
<p align="center">
  在 MSI 笔记本上查看硬件状态、切换性能模式，调整风扇、键盘灯光和充电上限。
</p>
<p align="center">
  <a href="https://github.com/Amanyous/MSI-Control/releases/latest"><strong>下载最新版</strong></a> ·
  <a href="Drivers/MSIECBridge/PROFILE-SUPPORT.md">查看适配机型与固件</a> ·
  <a href="https://github.com/Amanyous/MSI-Control/releases">更新日志</a>
</p>

[![MSI Control 仪表盘：CPU 和 GPU 状态、双风扇转速、性能模式及设备信息](Design/Dashboard.png)](Design/Dashboard.png)

## 安装前

适用于运行 **macOS 14 或更高版本**的 **Intel MSI 笔记本**。本项目由个人开发，与 MSI 官方无关。

主要测试机型为 **MSI Crosshair 16 HX D14VFKG**，EC 固件为 `15P2EMS1.110`。即使机型相同，固件版本也可能不同。请在「仪表盘 → 设备状态」查看 **EC 身份**，对照[驱动适配说明](Drivers/MSIECBridge/PROFILE-SUPPORT.md)确认支持范围。

1. 从 [Releases](https://github.com/Amanyous/MSI-Control/releases/latest) 下载并解压，将 `MSI Control.app` 拖入「应用程序」。发布包使用本地签名，未经 Apple 公证。
2. 打开应用，查看「仪表盘」中的传感器读数和驱动状态。普通启动不会修改 EFI。
3. 需要控制风扇或设置充电上限时，先确认 `MSIECBridge.kext` 已加载。未安装或版本过旧时，按下方步骤操作。

## 主要功能

| 页面 | 可以做什么 |
| --- | --- |
| 仪表盘 | 查看 CPU、GPU、风扇和电源状态，切换性能模式。点击 CPU 频率可查看各核心读数。 |
| 风扇控制 | 分别校准 CPU 和 GPU 风扇的最大转速，按 RPM 设置固定转速或温度曲线，开启强冷。 |
| 灯光控制 | 调整 Mystic Light 键盘的亮度、动画和 24 区配色。编辑时原灯效继续播放，点击「应用」后切换。 |
| 电池设置 | 查看电量、容量、健康度和充放电功率，设置充电上限。降低上限不会主动放电。 |
| 硬件驱动 | 挂载 EFI，安装或更新驱动，配置 CPU 调度、性能管理和无线网卡。 |
| 设置 | 切换中英文、配置快捷键、检查更新。可自动下载新版，下载完成后再确认安装。 |

### 性能模式与风扇预设

**性能模式**决定整机偏向省电还是性能。启用 HybridPM 后，可以为每个档位设置能效偏好（EPP）。数值越低，处理器越倾向于提高频率。

| 性能模式 | 节能 | 安静 | 平衡 | 高性能 | 极致 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 默认 EPP | 255 | 192 | 128 | 64 | 0 |

在「硬件驱动 → CPU 调度与性能管理」中修改预设，五档数值须从高到低排列。极致模式恢复应用接管前的功耗设置，实际功耗仍受机型和散热条件限制。

**风扇预设**单独控制散热。切换到手动模式不会改变性能档位，切换性能档位也会保留手动风扇设置。

选择「静音」「均衡」或「性能」，调整曲线后点击「保存预设」。应用会写入风扇控制器并核对结果。每个预设分别保存 CPU 和 GPU 曲线；「恢复默认」只影响当前预设。

## 驱动与 EFI

> [!IMPORTANT]
> 修改 EFI 前，请准备一份能正常启动的备用 EFI。无法确认固件兼容性时，请勿安装 EC 驱动或写入 EC 设置。

1. 打开「硬件驱动 → 系统引导配置」，挂载当前使用的 EFI，核对 OpenCore 配置路径。
2. 展开「驱动安装」，按需安装或更新 MSI EC Bridge、IntelHybridCores 和 HybridPM。安装 EC 驱动时，应用会备份 `config.plist` 和已有的 `MSIECBridge.kext`。
3. 从该 EFI 重新启动，再查看驱动的**已加载版本**。仅更新应用不会替换正在运行的驱动。

<details>
<summary>CPU 调度、无线网卡与启动日志</summary>

- **CPU 调度**：在支持的处理器上，可通过 IntelHybridCores 选择调度模式，或按电池和外接电源自动切换。
- **无线网卡**：根据 Intel 或联发科网卡型号和 macOS 版本选择驱动。应用从对应项目下载驱动，替换时清理旧驱动，优先保留已有的蓝牙配置。AirDrop 还需配置 `BTLEAdvFixup`，具体支持情况取决于网卡和驱动。
- **启动日志**：在 NullMoth 中开启「显示启动日志」，下次从该 EFI 启动时会显示启动过程，便于排查卡在哪一步。

</details>

<details>
<summary>硬件限制与权限</summary>

- 各核心频率和 GPU 数据取决于系统及驱动支持。运行频率只统计核心工作时的频率，有效频率还计入空闲时间。
- 键盘灯效支持 MSI Mystic Light，不支持 SteelSeries。部分动画需要应用在后台运行。
- 电池功率表示电池正在充入或输出的功率，不是电源适配器的输入功率。
- 性能、风扇控制和 EFI 挂载需要批准后台助手。全局快捷键和蓝牙控制可能分别需要输入监控和蓝牙权限。
- 快捷键状态提示（OSD）无需录屏权限。Fn Lock、键盘背光和麦克风指示灯支持情况因机型而异。

</details>

<details>
<summary>从源码构建</summary>

使用 Swift 6 工具链和 macOS 26 SDK：

```sh
swift build -c release
```

主程序位于 `.build/release/MSIControl`。驱动构建说明见 [MSIECBridge](Drivers/MSIECBridge/README.md)。

后台助手会校验应用签名。自行构建时，请使用自己的持久签名身份，并同步调整 [PowerServiceProtocol.swift](Sources/PowerServiceProtocol/PowerServiceProtocol.swift) 中的签名要求。

</details>
