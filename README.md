# DeviceBar

macOS 菜单栏小工具：

1. **设备电量**：菜单栏默认显示这台 Mac 的电量（插电带闪电，可替代系统电池图标：系统设置 → 控制中心 → 电池 → 不在菜单栏显示），菜单里列出 Mac 和所有已连接蓝牙设备，点哪个菜单栏就显示哪个。外接设备低于 20%、10% 各发一次通知，充到 25% 以上重新计；Mac 自己的低电量交给系统提醒。
   - AirPods / 蓝牙耳机 / DJI Mic 这类 HFP 设备：读 IOBluetooth 的 `batteryPercent*`（控制中心用的同一份数据，私有属性）
   - 第三方 BLE 鼠标键盘：CoreBluetooth 标准电池服务（0x180F / 0x2A19）
2. **麦克风不抢声音输出**：「只当麦克风」名单里的设备成为默认输出时，自动切回上一个输出设备（不在了就切内建扬声器），另一半：耳机后连上时 macOS 会把输入也切到耳机，这时如果名单里的麦克风还连着，输入自动切回它（只管设备刚连上 10 秒内的切换，之后手动选别的麦不会被改回）。名单在菜单里勾选；新设备一连上就抢走输出、10 秒内又被你手动切回，会弹窗问要不要加进名单。

## 安装

```bash
./scripts/bundle.sh && cp -R build/DeviceBar.app ~/Applications/ && open ~/Applications/DeviceBar.app
```

首次打开会要蓝牙和通知权限，都点允许。装在 Applications 下首次运行会自动加开机启动。

## 调试

- `.build/release/DeviceBar --dump`：打印电量和声音设备
- `.build/release/DeviceBar --check`：跑判断逻辑的自检
