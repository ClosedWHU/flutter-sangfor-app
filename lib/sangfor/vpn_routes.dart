import 'dart:io';

import 'package:fl_clash/common/cidr.dart';

class SangforVpnRoutes {
  const SangforVpnRoutes({required this.routes, required this.dialHosts});

  final List<String> routes;
  final Map<String, String> dialHosts;

  static Future<SangforVpnRoutes> resolve({
    required Iterable<String> resources,
    required Iterable<String> dnsServers,
    required Iterable<String> transportHosts,
  }) async {
    final included = <String>[];
    final excluded = <String>[];
    final dialHosts = <String, String>{};
    for (final host in {...resources, ...dnsServers}) {
      final blocks = addressBlocks(host);
      if (blocks.isNotEmpty) {
        included.addAll(blocks);
      } else if (!host.contains('*')) {
        final addresses = await InternetAddress.lookup(
          host,
          type: InternetAddressType.IPv4,
        );
        for (final address in addresses) {
          included.add('${address.address}/32');
          dialHosts[address.address] = host;
        }
      } else {
        throw UnsupportedError(
          'System VPN requires concrete resource addresses: $host',
        );
      }
    }
    for (final host in transportHosts.toSet()) {
      final addresses = await InternetAddress.lookup(
        host,
        type: InternetAddressType.IPv4,
      );
      excluded.addAll(addresses.map((address) => '${address.address}/32'));
    }
    final routes = subtractCidrs(included, excluded);
    if (routes.isEmpty) {
      throw StateError('The server supplied no usable system VPN routes');
    }
    return SangforVpnRoutes(routes: routes, dialHosts: dialHosts);
  }

  static List<String> addressBlocks(String host) {
    if (host.contains('/')) {
      return isCidr(host) && !host.contains(':') ? [host] : [];
    }
    final address = InternetAddress.tryParse(host);
    if (address != null && address.type == InternetAddressType.IPv4) {
      return ['${address.address}/32'];
    }
    final range = host.split('~');
    if (range.length != 2) return [];
    final first = InternetAddress.tryParse(range.first);
    final last = InternetAddress.tryParse(range.last);
    if (first?.type != InternetAddressType.IPv4 ||
        last?.type != InternetAddressType.IPv4) {
      throw FormatException('Invalid VPN resource range: $host');
    }
    var start = _number(first!);
    final end = _number(last!);
    if (start > end) throw FormatException('Invalid VPN resource range: $host');
    final blocks = <String>[];
    while (start <= end) {
      var size = start == 0 ? 1 << 32 : start & -start;
      while (size > end - start + 1) {
        size >>= 1;
      }
      final prefix = 32 - (size.bitLength - 1);
      final ip = InternetAddress.fromRawAddress(
        InternetAddress('0.0.0.0').rawAddress
          ..[0] = (start >> 24) & 255
          ..[1] = (start >> 16) & 255
          ..[2] = (start >> 8) & 255
          ..[3] = start & 255,
      );
      blocks.add('${ip.address}/$prefix');
      start += size;
    }
    return blocks;
  }

  static int _number(InternetAddress address) =>
      address.rawAddress.fold(0, (value, byte) => (value << 8) | byte);
}
