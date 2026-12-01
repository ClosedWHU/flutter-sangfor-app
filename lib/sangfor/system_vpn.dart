import 'dart:async';
import 'dart:io';

import 'package:flutter_sangfor/flutter_sangfor.dart';

class SangforSystemVpn {
  SangforSystemVpn._(this._device, this._router, this._resetDns);

  final SangforPacketDevice _device;
  final SangforTunnelRouter _router;
  final Future<void> Function()? _resetDns;
  Future<void>? _closing;

  static Future<SangforSystemVpn> start({
    required String address,
    required List<String> routes,
    required List<String> dnsServers,
    required SangforPacketTunnel tunnel,
    required void Function(Object error) onError,
  }) async {
    if (InternetAddress.tryParse(address)?.type != InternetAddressType.IPv4 ||
        dnsServers.any(
          (server) =>
              InternetAddress.tryParse(server)?.type !=
              InternetAddressType.IPv4,
        )) {
      throw const FormatException(
        'System VPN requires IPv4 interface and DNS addresses',
      );
    }
    SangforPacketDevice? device;
    Future<void> Function()? resetDns;
    final router = SangforTunnelRouter(onError: onError);
    try {
      if (Platform.isAndroid) {
        if (!await AndroidVpnDevice.requestPermission()) {
          throw StateError('System VPN permission was denied');
        }
        device = await AndroidVpnDevice.start(
          address: address,
          prefixLength: 32,
          routes: routes,
          dnsServers: dnsServers,
          mtu: 1400,
          sessionName: 'Sangfor Connect',
        );
        if (device == null) {
          throw StateError('System VPN permission was revoked');
        }
      } else if (Platform.isWindows) {
        final adapter = await WintunDevice.open(
          name: 'Sangfor Connect',
          dllPath:
              '${File(Platform.resolvedExecutable).parent.path}/wintun.dll',
        );
        device = adapter;
        await adapter.configureAddress(address, '255.255.255.255');
        for (final route in routes) {
          await _run('netsh', [
            'interface',
            'ip',
            'add',
            'route',
            route,
            'interface=${adapter.name}',
            'store=active',
          ]);
        }
        await _run('netsh', [
          'interface',
          'ipv4',
          'set',
          'subinterface',
          adapter.name,
          'mtu=1400',
          'store=active',
        ]);
        await adapter.setDnsServers(dnsServers);
      } else if (Platform.isLinux) {
        final adapter = await TunDevice.open(name: 'sangfor0');
        device = adapter;
        await _run('ip', [
          'address',
          'add',
          '$address/32',
          'dev',
          adapter.name,
        ]);
        await _run('ip', ['link', 'set', adapter.name, 'mtu', '1400', 'up']);
        for (final route in routes) {
          await _run('ip', ['route', 'add', route, 'dev', adapter.name]);
        }
        if (dnsServers.isNotEmpty) {
          await _run('resolvectl', ['dns', adapter.name, ...dnsServers]);
          await _run('resolvectl', ['domain', adapter.name, '~.']);
          await _run('resolvectl', ['default-route', adapter.name, 'no']);
        }
      } else if (Platform.isMacOS) {
        final adapter = await UtunDevice.open();
        device = adapter;
        await _run('/sbin/ifconfig', [
          adapter.name,
          'inet',
          address,
          address,
          'netmask',
          '255.255.255.255',
          'mtu',
          '1400',
          'up',
        ]);
        for (final route in routes) {
          await _run('/sbin/route', [
            '-n',
            'add',
            '-net',
            route,
            '-interface',
            adapter.name,
          ]);
        }
        if (dnsServers.isNotEmpty) {
          const key = 'State:/Network/Service/SangforConnect/DNS';
          resetDns = () => _scutil('remove $key\n');
          await _scutil(
            'd.init\n'
            'd.add ServerAddresses * ${dnsServers.join(' ')}\n'
            'd.add InterfaceName ${adapter.name}\n'
            'd.add SupplementalMatchDomains * ""\n'
            'set $key\n',
          );
        }
      } else if (Platform.isIOS) {
        device = await IosVpnDevice.start(
          address: address,
          prefixLength: 32,
          routes: routes,
          dnsServers: dnsServers,
          mtu: 1400,
          localizedDescription: 'Sangfor Connect',
        );
      } else {
        throw UnsupportedError('System VPN is unavailable on this platform');
      }
      router.start(device: device, tunnel: tunnel);
      return SangforSystemVpn._(device, router, resetDns);
    } on Object {
      try {
        await resetDns?.call();
      } finally {
        await router.stop();
        await device?.close();
      }
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await _resetDns?.call();
    } finally {
      try {
        await _router.stop();
      } finally {
        await _device.close();
      }
    }
  }

  static Future<void> _scutil(String commands) async {
    final process = await Process.start('/usr/sbin/scutil', []);
    final output = process.stdout.drain<void>();
    final errors = process.stderr.drain<void>();
    process.stdin.write('$commands quit\n');
    await process.stdin.close();
    final exitCode = await process.exitCode;
    await Future.wait([output, errors]);
    if (exitCode != 0) {
      throw ProcessException(
        '/usr/sbin/scutil',
        [],
        'VPN DNS setup failed',
        exitCode,
      );
    }
  }

  static Future<void> _run(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments);
    if (result.exitCode != 0) {
      throw ProcessException(
        executable,
        arguments,
        result.stderr.toString(),
        result.exitCode,
      );
    }
  }
}
