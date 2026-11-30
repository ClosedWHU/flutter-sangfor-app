import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/sangfor/proxy_server.dart';
import 'package:flutter_sangfor/flutter_sangfor.dart';
import 'package:flutter_test/flutter_test.dart';

Future<SangforTcpStream> _directDial(String host, int port) async {
  // ignore: close_sinks
  final socket = await Socket.connect(host, port);
  return SocketTcpStream(socket);
}

class _SocketReader {
  _SocketReader(Socket socket) {
    _subscription = socket.listen((chunk) {
      _buffer.addAll(chunk);
      _check();
    });
  }

  final List<int> _buffer = [];
  final List<({int count, Completer<List<int>> completer})> _waiters = [];
  late final StreamSubscription<List<int>> _subscription;

  Future<List<int>> read(int count) {
    final completer = Completer<List<int>>();
    _waiters.add((count: count, completer: completer));
    _check();
    return completer.future.timeout(const Duration(seconds: 2));
  }

  void _check() {
    for (final waiter in List.of(_waiters)) {
      if (_buffer.length < waiter.count) continue;
      _waiters.remove(waiter);
      final value = _buffer.sublist(0, waiter.count);
      _buffer.removeRange(0, waiter.count);
      waiter.completer.complete(value);
    }
  }

  Future<void> close() => _subscription.cancel();
}

Future<ServerSocket> _startEchoServer() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    socket.listen(socket.add, onDone: socket.close);
  });
  return server;
}

void main() {
  late SangforSplitProxyServer proxy;
  late ServerSocket echo;

  setUp(() async {
    echo = await _startEchoServer();
    proxy = SangforSplitProxyServer(dialer: _directDial);
  });

  tearDown(() async {
    await proxy.close();
    await echo.close();
  });

  test('forwards a SOCKS5 connect through the selected dialer', () async {
    final port = await proxy.start();
    final client = await Socket.connect(InternetAddress.loopbackIPv4, port);
    final reader = _SocketReader(client);
    client.add(const [5, 1, 0]);
    expect(await reader.read(2), const [5, 0]);
    final high = echo.port >> 8;
    final low = echo.port & 0xff;
    client.add([5, 1, 0, 1, 127, 0, 0, 1, high, low]);
    final reply = await reader.read(10);
    expect(reply[1], 0);
    client.add(const [1, 2, 3, 4]);
    expect(await reader.read(4), const [1, 2, 3, 4]);
    await reader.close();
    client.destroy();
  });

  test('answers HTTP CONNECT and tunnels following bytes', () async {
    final port = await proxy.start();
    final client = await Socket.connect(InternetAddress.loopbackIPv4, port);
    final reader = _SocketReader(client);
    client.add(
      ascii.encode(
        'CONNECT 127.0.0.1:${echo.port} HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n',
      ),
    );
    final response = ascii.decode(await reader.read(39));
    expect(response, startsWith('HTTP/1.1 200'));
    client.add(const [9, 8, 7]);
    expect(await reader.read(3), const [9, 8, 7]);
    await reader.close();
    client.destroy();
  });

  test(
    'rewrites an absolute-form plain HTTP request before forwarding',
    () async {
      final echoPort = echo.port;
      await echo.close();
      final received = Completer<String>();
      final target = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        echoPort,
      );
      target.listen((socket) {
        socket.listen((data) {
          if (!received.isCompleted) {
            received.complete(ascii.decode(data, allowInvalid: true));
          }
        });
      });
      final port = await proxy.start();
      final client = await Socket.connect(InternetAddress.loopbackIPv4, port);
      client.add(
        ascii.encode(
          'GET http://127.0.0.1:$echoPort/library?tab=settings HTTP/1.1\r\n'
          'Host: 127.0.0.1:$echoPort\r\n'
          'Proxy-Connection: keep-alive\r\n'
          '\r\n',
        ),
      );
      final request = await received.future.timeout(const Duration(seconds: 2));
      expect(request, startsWith('GET /library?tab=settings HTTP/1.1'));
      expect(request, isNot(contains('proxy-connection')));
      client.destroy();
      await target.close();
    },
  );
}
