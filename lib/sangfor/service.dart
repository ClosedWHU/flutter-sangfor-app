import 'dart:async';
import 'dart:io';

import 'package:flutter_sangfor/flutter_sangfor.dart';
import 'package:flutter_sangfor_atrust/flutter_sangfor_atrust.dart';
import 'package:flutter_sangfor_easy_connect/flutter_sangfor_easy_connect.dart';

import 'models.dart';
import 'proxy_server.dart';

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
  var _closed = false;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _close();
  }
}

/// Owns the product connector, the route table the server issued, and the
/// local split proxy behind one small connect/disconnect interface.
class SangforService {
  SangforActiveConnection? _active;

  SangforActiveConnection? get active => _active;

  Future<SangforActiveConnection> connect(
    SangforAccount account, {
    required SangforCodeProvider codeProvider,
  }) async {
    await disconnect();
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
    }

    final proxy = SangforSplitProxyServer(
      dialer: (host, port) => shouldRoute(host, port)
          ? tunnelDialer(host, port)
          : _directDial(host, port),
    );
    int proxyPort;
    try {
      proxyPort = await proxy.start();
    } on Object {
      await disconnectConnector();
      rethrow;
    }

    var closed = false;
    final active = SangforActiveConnection(
      account: account,
      session: session,
      proxyPort: proxyPort,
      routeCount: routeCount,
      close: () async {
        if (closed) return;
        closed = true;
        await proxy.close();
        await disconnectConnector();
      },
    );
    _active = active;
    return active;
  }

  Future<void> disconnect() async {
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
