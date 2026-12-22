# KeyBattery

极简 macOS 原生菜单栏蓝牙键盘（外设）电量显示工具，纯 Swift + AppKit + IOKit，零第三方依赖。

## 效果预览

<p>
  <img src="assets/screenshot.jpg" width="352" alt="KeyBattery 菜单栏与下拉列表预览" />
</p>

## 特性
- **原生事件驱动**：通过 IOKit `IOPSCopyPowerSourcesByType` + 系统电源变更通知实时更新，不轮询起 `pmset` 子进程，无需额外蓝牙隐私授权。
- **精准识别键盘**：结合 IORegistry HID `PhysicalDeviceUniqueID` 与 `PrimaryUsagePage/PrimaryUsage`，即使键盘未上报 `Accessory Category`（如 Keychron Z11 Ultra 8K）也能正确识别。
- **清爽菜单栏显示**：默认 `⌨ 80%`（SF Symbols + 等宽数字，自动适配浅色/深色菜单栏）；默认模式下图标保持单色，仅电量字体随电量分档变色（`> 40%` 单色、`21% ~ 40%` 橙色、`≤ 20%` 红色、充电中绿色）；内置 3 种样式与彩色电量开关。
- **展开查看所有外设**：点击菜单栏图标可查看所有已连接蓝牙外设电量与进度条；点击任意设备可固定/取消常驻菜单栏。

## 构建与安装

```bash
./Scripts/build.sh
open /Applications/KeyBattery.app
```

## 卸载

```bash
./Scripts/uninstall.sh
```
