import 'package:fl_clash/sangfor/vpn_routes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('routes published ranges without capturing neighbouring addresses', () {
    expect(SangforVpnRoutes.addressBlocks('10.0.0.3~10.0.0.8'), [
      '10.0.0.3/32',
      '10.0.0.4/30',
      '10.0.0.8/32',
    ]);
  });

  test('supports a resource covering the entire IPv4 address space', () {
    expect(SangforVpnRoutes.addressBlocks('0.0.0.0~255.255.255.255'), [
      '0.0.0.0/0',
    ]);
  });

  test('rejects a reversed server resource range', () {
    expect(
      () => SangforVpnRoutes.addressBlocks('10.0.0.8~10.0.0.3'),
      throwsFormatException,
    );
  });

  test('keeps VPN transport outside published resource routes', () async {
    final plan = await SangforVpnRoutes.resolve(
      resources: ['192.0.2.0/30'],
      dnsServers: ['198.51.100.53'],
      transportHosts: ['192.0.2.1'],
    );
    expect(plan.routes, ['192.0.2.0/32', '192.0.2.2/31', '198.51.100.53/32']);
  });

  test('refuses an empty route plan instead of installing a default route', () {
    expect(
      SangforVpnRoutes.resolve(
        resources: [],
        dnsServers: [],
        transportHosts: [],
      ),
      throwsStateError,
    );
  });

  test('refuses wildcard resources that cannot form an OS address route', () {
    expect(
      SangforVpnRoutes.resolve(
        resources: ['*.example.com'],
        dnsServers: [],
        transportHosts: [],
      ),
      throwsUnsupportedError,
    );
  });
}
