import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_sangfor/flutter_sangfor.dart';
import 'package:flutter_sangfor_atrust/flutter_sangfor_atrust.dart';
import 'package:flutter_sangfor_easy_connect/flutter_sangfor_easy_connect.dart';

import 'models.dart';
import 'proxy_server.dart';
import 'system_vpn.dart';
import 'vpn_routes.dart';

typedef SangforCodeProvider = Future<String> Function();

class SangforActiveConnection {
  SangforActiveConnection({
    required this.account,
    required this.session,
    required this.proxyPort,
    required this.routeCount,
    required Future<void> Function() close,
  }) : _close = close;

  final SangforAccount account;
  final SangforSession session;
  final int proxyPort;
  final int routeCount;
  final Future<void> Function() _close;
  Future<void>? _closing;

  Future<void> close() => _closing ??= _close();
}

class SangforService {
  SangforActiveConnection? _active;
  Future<void> _operation = Future<void>.value();
  int _revision = 0;

  SangforActiveConnection? get active => _active;

  Future<SangforActiveConnection> connect(
    SangforAccount account, {
    required SangforCodeProvider codeProvider,
    required void Function(Object? error) onStopped,
  }) {
    final revision = ++_revision;
    final result = _operation.then(
      (_) => _connect(
        account,
        codeProvider: codeProvider,
        onStopped: onStopped,
        revision: revision,
      ),
    );
    _operation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<SangforActiveConnection> _connect(
    SangforAccount account, {
    required SangforCodeProvider codeProvider,
    required void Function(Object? error) onStopped,
    required int revision,
  }) async {
    await _disconnect();
    if (revision != _revision) throw StateError('VPN connection cancelled');
    final server = account.serverUri;
    if (server == null) {
      throw const SangforException(
        SangforErrorCode.invalidOptions,
        'server must be a valid HTTPS URL',
      );
    }
    final options = SangforConnectOptions(
      server: server,
      username: account.username.trim(),
      password: account.password,
      loginDomain: account.loginDomain.trim().isEmpty
          ? null
          : account.loginDomain.trim(),
      deviceId: 'flutter-sangfor-${account.id}',
    );

    late final Future<SangforTcpStream> Function(String, int) tunnelDialer;
    late final bool Function(String, int) shouldRoute;
    late final Future<void> Function() disconnectConnector;
    late final SangforSession session;
    late final Future<SangforPacketTunnel> Function(Map<String, String>)
    packets;
    late final Iterable<String> resourceHosts;
    late final Stream<Uint8List> transportPackets;
    final transportHosts = <String>{server.host};
    var routeCount = 0;

    switch (account.type) {
      case SangforAccountType.atrust:
        final connector = ATrustConnector(
          loginSession: ATrustLoginSession(),
          smsCodeProvider: (_) => codeProvider(),
          totpCodeProvider: (_) => codeProvider(),
          radiusCodeProvider: (_) => codeProvider(),
          customSmsCodeProvider: (_) => codeProvider(),
        );
        session = await connector.connect(options);
        final routes =
            connector.tunnel?.resource.routes ?? const <ATrustRoute>[];
        routeCount = routes.length;
        tunnelDialer = connector.dialTcp;
        shouldRoute = (host, port) =>
            matchTcpRoute(routes, host, port, includeL3Preferred: true) != null;
        disconnectConnector = connector.disconnect;
        resourceHosts = routes.map((route) => route.host);
        final tunnel = connector.tunnel!;
        transportPackets = tunnel.incoming;
        for (final node in tunnel.bestNodes.values) {
          transportHosts.add(Uri.parse('https://$node').host);
        }
        packets = (hosts) async => ATrustTcpTermination(
          resource: tunnel.resource,
          dialHosts: hosts,
          maximumSegmentSize: 1360,
        ).wrap(tunnel);
      case SangforAccountType.easyConnect:
        final loginSession = EasyConnectLoginSession();
        final connector = EasyConnectConnector(
          loginSession: loginSession,
          smsCodeProvider: codeProvider,
          totpCodeProvider: codeProvider,
          allowUnverifiedCertificates: account.allowUnverifiedCertificates,
        );
        session = await connector.connect(options);
        final List<EasyConnectResourceEntry> entries;
        try {
          entries = (await loginSession.fetchResourceList(server)).entries;
        } on Object {
          await connector.disconnect();
          rethrow;
        }
        routeCount = entries.length;
        tunnelDialer = connector.dialTcp;
        shouldRoute = (host, port) => _matchesEasyConnect(entries, host, port);
        disconnectConnector = connector.disconnect;
        resourceHosts = entries.map((entry) => entry.host);
        transportPackets = connector.tunnel!.incoming;
        packets = (hosts) async => SangforTerminatingTunnel(
          inner: _EasyConnectPackets(connector.tunnel!),
          terminator: SangforTcpTerminator(
            dialer: connector.dialTcp,
            shouldTerminate: (_, _) => true,
            dialHostResolver: (address, _) => hosts[address],
            maximumSegmentSize: 1360,
          ),
        );
    }

    final proxy = SangforSplitProxyServer(
      dialer: (host, port) => shouldRoute(host, port)
          ? tunnelDialer(host, port)
          : _directDial(host, port),
    );
    int proxyPort;
    SangforSystemVpn? vpn;
    SangforPacketTunnel? packetTunnel;
    final subscriptions = <StreamSubscription<dynamic>>[];
    var stopped = false;
    var closed = false;
    Future<void> stop(Object? error) async {
      if (stopped || closed || revision != _revision) return;
      stopped = true;
      try {
        await disconnect();
        onStopped(error);
      } on Object catch (failure) {
        onStopped(failure);
      }
    }

    Future<void> cleanup() async {
      closed = true;
      await Future.wait([
        ...subscriptions.map((subscription) => subscription.cancel()),
        (() async {
          try {
            await vpn?.close();
          } finally {
            try {
              await proxy.close();
            } finally {
              try {
                await packetTunnel?.close();
              } finally {
                await disconnectConnector();
              }
            }
          }
        })(),
      ]);
    }

    try {
      subscriptions.add(
        transportPackets.listen(
          (_) {},
          onError: (Object error) => unawaited(stop(error)),
          onDone: () => unawaited(stop(StateError('VPN transport closed'))),
        ),
      );
      proxyPort = await proxy.start();
      final routePlan = await SangforVpnRoutes.resolve(
        resources: resourceHosts,
        dnsServers: session.dnsServers,
        transportHosts: transportHosts,
      );
      packetTunnel = await packets(routePlan.dialHosts);
      if (Platform.isAndroid) {
        subscriptions.add(
          AndroidVpnDevice.disconnectRequests.listen(
            (_) => unawaited(stop(null)),
          ),
        );
        subscriptions.add(
          AndroidVpnDevice.revocations.listen((_) => unawaited(stop(null))),
        );
      }
      final address = session.virtualAddress;
      if (address == null || InternetAddress.tryParse(address) == null) {
        throw StateError('The server did not assign a VPN address');
      }
      vpn = await SangforSystemVpn.start(
        address: address,
        routes: routePlan.routes,
        dnsServers: session.dnsServers,
        tunnel: packetTunnel,
        onError: (error) => unawaited(stop(error)),
      );
      if (revision != _revision || stopped) {
        throw StateError('VPN connection cancelled');
      }
    } on Object {
      await cleanup();
      rethrow;
    }

    final active = SangforActiveConnection(
      account: account,
      session: session,
      proxyPort: proxyPort,
      routeCount: routeCount,
      close: cleanup,
    );
    _active = active;
    return active;
  }

  Future<void> disconnect() {
    ++_revision;
    final result = _operation.then((_) => _disconnect());
    _operation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _disconnect() async {
    final active = _active;
    _active = null;
    await active?.close();
  }

  static Future<SangforTcpStream> _directDial(String host, int port) async {
    // ignore: close_sinks
    final socket = await Socket.connect(host, port);
    return SocketTcpStream(socket);
  }

  static bool _matchesEasyConnect(
    List<EasyConnectResourceEntry> entries,
    String host,
    int port,
  ) {
    for (final entry in entries) {
      if (port < entry.portMin || port > entry.portMax) continue;
      if (entry.protocol > 0 && entry.protocol != 6) continue;
      final covered = _isIPv4(host)
          ? atrustRouteHostCovers(entry.host, host)
          : atrustRouteDomainCovers(entry.host, host);
      if (covered) return true;
    }
    return false;
  }

  static bool _isIPv4(String value) {
    final parts = value.split('.');
    if (parts.length != 4) return false;
    return parts.every((part) {
      final number = int.tryParse(part);
      return number != null && number >= 0 && number <= 255;
    });
  }
}

class _EasyConnectPackets implements SangforPacketTunnel {
  _EasyConnectPackets(this.tunnel);

  final EasyConnectTunnel tunnel;

  @override
  // TCP replies belong to the connector's userspace proxy; the terminator
  // synthesizes separate replies for the OS stack.
  Stream<Uint8List> get incoming =>
      tunnel.incoming.where((packet) => packet.length < 20 || packet[9] != 6);

  @override
  bool get isClosed => tunnel.isClosed;

  @override
  Future<bool> sendPacket(Uint8List packet) async {
    await tunnel.sendPacket(packet);
    return true;
  }

  @override
  Future<void> close() => tunnel.close();
}
