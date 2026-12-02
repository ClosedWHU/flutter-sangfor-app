<div align="center">

<img src="assets/images/icon.png" alt="Sangfor Connect" width="88">

# Sangfor Connect

开源的多平台 aTrust / EasyConnect 客户端。

[English](README.md) · **简体中文**

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="Sangfor Connect 仪表盘" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## 功能

- **aTrust / EasyConnect 账号**：添加、编辑、选择并切换多个网关账号。
- **纯 Dart 深信服协议接入**：通过 [flutter_sangfor](https://github.com/TsinbeiLabs/flutter_sangfor) 实现，不依赖厂商 SDK 二进制。
- **服务器资源分流**：服务器下发名单内的资源走 VPN 隧道，其他流量直接连接，符合 Sangfor 网关只对授权资源提供代理的模型。
- **统一本地代理入口**：应用在本机回环地址同时兼容 HTTP 与 SOCKS5 客户端，并在转发前根据服务器资源名单选择隧道或直连。
- **系统 VPN**：Android VpnService 与桌面 TUN 转发服务器资源流量，并处理 aTrust 仅支持 TCP 隧道的资源。
- **自适应界面**：Material You 动态取色、明暗主题、连续圆角、桌面与移动端自适应布局、底部表单、托盘与备份恢复。
- **密码与验证码登录**：支持 Dart 连接器暴露的短信、TOTP、RADIUS 等二次认证输入流程。

原 Clash 的订阅、代理组、节点选择和复杂规则编辑流程已被有意移除。本应用不是通用 Clash 客户端。

## 使用

1. 打开 **账号**，添加 aTrust 或 EasyConnect 账号。
2. 填写 HTTPS 网关地址、用户名和密码；aTrust 还需要填写登录域。
3. 选择账号后回到仪表盘连接。
4. 如果服务器要求短信、TOTP 或 RADIUS 验证码，在弹窗中输入。
5. Android 端批准系统 VPN 授权；桌面端以管理员/root 权限运行，以创建隧道。
   Linux 的 DNS 配置需要 `ip` 与 systemd-resolved（`resolvectl`）；Windows 随包提供官方签名的 Wintun 驱动。

很多 EasyConnect 部署使用私有证书。除非明确信任该网关，不要为账号开启 **允许未验证的证书**。

## 从源码构建

需要 [Flutter](https://docs.flutter.dev/get-started/install) 3.50（发布构建使用 3.50.1）、[Go](https://go.dev/dl/) 1.27 和 [Rust](https://rustup.rs/)。除 Android 可跨平台构建外，各桌面平台需要在对应系统上构建。

```bash
git clone --recursive https://github.com/ClosedWHU/flutter-sangfor-app.git
cd flutter-sangfor-app
flutter pub get
dart run tool/package.dart android   # 或 windows、macos、linux
```

产物位于 `dist/`，命名为 `Sangfor-<version>-<os>-<arch>[-<form>].<ext>`。原生辅助库会随 Flutter 构建一起编译。

## 状态

深信服协议实现是独立且实验性的。不同网关版本、认证策略和资源下发配置之间可能存在差异。系统路由当前支持 IPv4 地址、CIDR、地址范围与连接前可解析的具体域名；通配域名资源会被拒绝。仓库尚无 iOS 和 HarmonyOS 应用工程，依赖提供适配器不等于应用已支持。桌面端尚未自动化提权与后台服务安装。请在获得授权的服务器上验证后再投入实际使用。

## 致谢

本项目组合并改进了以下项目的工作：

- [FlClash](https://github.com/chen08209/FlClash) —— 本客户端所基于的应用外壳、界面系统和平台集成。
- [TsinbeiLabs/flutter_sangfor](https://github.com/TsinbeiLabs/flutter_sangfor) —— Dart 深信服协议、认证、隧道和资源分流实现。
- [Mythologyli/zju-connect](https://github.com/Mythologyli/zju-connect) —— aTrust L3 隧道、逐流认证、连接跟踪和 TCP 隧道参考。
- [GayStudio/EasierConnect](https://github.com/GayStudio/EasierConnect) —— EasyConnect XML 控制面参考。
- [lyc8503/NJUConnect](https://github.com/lyc8503/NJUConnect) —— EasyConnect 控制面参考。
- [Yan233th/SHIEP-Pipeline](https://github.com/Yan233th/SHIEP-Pipeline) —— EasyConnect token、Query-IP、RX/TX 流和心跳参考。
- [WireGuard/wintun](https://www.wintun.net/) —— Windows TUN 适配器参考和运行时组件。
- [xiaobaigroup/ClashBox](https://github.com/xiaobaigroup/ClashBox) —— HarmonyOS NEXT VPN 架构参考。

## 许可证

Sangfor Connect 以 [GPL-3.0 license](LICENSE) 发布。
