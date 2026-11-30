<div align="center">

<img src="assets/images/icon.png" alt="Sangfor Connect" width="88">

# Sangfor Connect

A multi-platform aTrust and EasyConnect client with the polished interface of FlClash.

**English** · [简体中文](README_zh_CN.md)

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="Sangfor Connect dashboard" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## Features

- **aTrust and EasyConnect accounts**: add, edit, select and switch multiple gateway accounts.
- **Pure Dart Sangfor protocol integration** through [flutter_sangfor](https://github.com/TsinbeiLabs/flutter_sangfor),
  without vendor SDK binaries.
- **Server resource routing**: resources in the list issued by the Sangfor server go through the VPN tunnel, while
  other traffic connects directly. This keeps the campus or enterprise gateway limited to the resources it authorizes.
- **One local proxy endpoint**: the app listens on loopback and accepts both HTTP and SOCKS5 clients, then applies the
  server resource list before choosing the tunnel or a direct connection.
- **The FlClash interface**: Material You color, light and dark themes, continuous corners, adaptive desktop and mobile
  layouts, sheets, tray integration and backup/restore.
- **Password and verification-code sign-in flows**, including the secondary authentication prompts exposed by the
  Dart connectors.

The original Clash subscription, proxy-group, node-selection and rule-editing workflow is intentionally removed. The
app is not a general-purpose Clash client.

## Usage

1. Open **Accounts** and add an aTrust or EasyConnect account.
2. Enter the HTTPS gateway address, username and password. aTrust also requires its login domain.
3. Select the account and connect from the dashboard.
4. If the server asks for SMS, TOTP or RADIUS verification, enter the code in the prompt.
5. On desktop, leave system proxy enabled to route applications through the local mixed HTTP/SOCKS listener automatically.

EasyConnect deployments often use private certificates. Certificate validation remains on unless
**Allow unverified certificates** is enabled for that account; enable it only for a gateway you trust.

## Build from source

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 (release builds use 3.50.1),
[Go](https://go.dev/dl/) 1.27 and [Rust](https://rustup.rs/) installed. Each desktop platform builds on its own host,
except Android, which builds anywhere.

```bash
git clone --recursive https://github.com/ClosedWHU/flutter-sangfor-app.git
cd flutter-sangfor-app
flutter pub get
dart run tool/package.dart android   # or windows, macos, linux
```

Packages land in `dist/`. Native helper libraries inherited from FlClash are compiled as part of the Flutter build.

## Status

The Sangfor protocol implementation is independent and experimental. Behavior can differ between gateway versions,
authentication policies and resource-list configurations. Desktop routing currently uses the local system proxy; the
mobile VPN-service integration inherited as a possibility from flutter_sangfor is not wired into this shell yet. Test it
against an authorized server before relying on it.

## Acknowledgements

This project combines and adapts work from the following projects:

- [chen08209/FlClash](https://github.com/chen08209/FlClash) — the application shell, interface system and platform
  integration on which this client is based.
- [TsinbeiLabs/flutter_sangfor](https://github.com/TsinbeiLabs/flutter_sangfor) — the Dart Sangfor protocol,
  authentication, tunnel and resource-routing implementation.
- [Mythologyli/zju-connect](https://github.com/Mythologyli/zju-connect) — aTrust L3 tunnel, per-flow authentication,
  conntrack and TCP tunnel reference.
- [GayStudio/EasierConnect](https://github.com/GayStudio/EasierConnect) — EasyConnect XML control-plane reference.
- [lyc8503/NJUConnect](https://github.com/lyc8503/NJUConnect) — EasyConnect control-plane reference.
- [Yan233th/SHIEP-Pipeline](https://github.com/Yan233th/SHIEP-Pipeline) — EasyConnect token, Query-IP, RX/TX stream
  and heartbeat reference.
- [WireGuard/wintun](https://www.wintun.net/) — Windows TUN adapter reference and runtime component.
- [xiaobaigroup/ClashBox](https://github.com/xiaobaigroup/ClashBox) — HarmonyOS NEXT VPN architecture reference.

## License

Sangfor Connect is released under the [GPL-3.0 license](LICENSE).
