import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_sangfor/flutter_sangfor.dart';

/// One loopback listener speaking the two proxy protocols the operating
/// system proxy settings expect: SOCKS5 and HTTP CONNECT/plain HTTP.
class SangforSplitProxyServer {
  SangforSplitProxyServer({
    required this.dialer,
    this.port = 0,
    this.dialTimeout = const Duration(seconds: 30),
  });

  final SangforTcpDialer dialer;
  final int port;
  final Duration dialTimeout;

  ServerSocket? _server;
  final Set<_ProxyClientSession> _sessions = <_ProxyClientSession>{};

  int? get boundPort => _server?.port;
  bool get isRunning => _server != null;

  Future<int> start() async {
    if (_server != null) {
      throw StateError('proxy server is already running');
    }
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    server.listen((socket) {
      final session = _ProxyClientSession(
        socket: socket,
        dialer: dialer,
        dialTimeout: dialTimeout,
        onFinished: _sessions.remove,
      );
      _sessions.add(session);
      session.start();
    });
    return server.port;
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close();
    final sessions = List<_ProxyClientSession>.of(_sessions);
    _sessions.clear();
    for (final session in sessions) {
      await session.close();
    }
  }
}

enum _Phase { detect, socksGreeting, socksRequest, http, tunnel }

class _ProxyClientSession {
  _ProxyClientSession({
    required this.socket,
    required this.dialer,
    required this.dialTimeout,
    required this.onFinished,
  });

  static const _handshakeLimit = 64 * 1024;
  static const _pipelineLimit = 512 * 1024;

  final Socket socket;
  final SangforTcpDialer dialer;
  final Duration dialTimeout;
  final void Function(_ProxyClientSession session) onFinished;

  final List<int> _buffer = <int>[];
  _Phase _phase = _Phase.detect;
  SangforTcpStream? _stream;
  Future<void> _sendChain = Future<void>.value();
  StreamSubscription<Uint8List>? _streamSubscription;
  StreamSubscription<List<int>>? _socketSubscription;
  bool _closed = false;

  void start() {
    _socketSubscription = socket.listen(
      _onData,
      onDone: _onClientDone,
      onError: (_) => close(),
    );
  }

  void _onData(List<int> chunk) {
    if (_closed) return;
    if (_phase == _Phase.tunnel) {
      final stream = _stream;
      if (stream == null) {
        if (_buffer.length + chunk.length > _pipelineLimit) {
          close();
          return;
        }
        _buffer.addAll(chunk);
      } else {
        _enqueueSend(Uint8List.fromList(chunk));
      }
      return;
    }
    _buffer.addAll(chunk);
    if (_buffer.length > _handshakeLimit) {
      close();
      return;
    }
    _process();
  }

  void _process() {
    switch (_phase) {
      case _Phase.detect:
        _detect();
      case _Phase.socksGreeting:
        _readSocksGreeting();
      case _Phase.socksRequest:
        _readSocksRequest();
      case _Phase.http:
        _readHttpRequest();
      case _Phase.tunnel:
        break;
    }
  }

  void _detect() {
    if (_buffer.isEmpty) return;
    if (_buffer.first == 0x05) {
      _phase = _Phase.socksGreeting;
      _readSocksGreeting();
      return;
    }
    _phase = _Phase.http;
    _readHttpRequest();
  }

  List<int> _take(int count) {
    final taken = _buffer.sublist(0, count);
    _buffer.removeRange(0, count);
    return taken;
  }

  void _readSocksGreeting() {
    if (_buffer.length < 2) return;
    final methodCount = _buffer[1];
    if (_buffer.length < 2 + methodCount) return;
    final methods = _take(2 + methodCount);
    if (!methods.skip(2).contains(0)) {
      socket.add(const [0x05, 0xff]);
      close();
      return;
    }
    socket.add(const [0x05, 0x00]);
    _phase = _Phase.socksRequest;
    if (_buffer.isNotEmpty) _readSocksRequest();
  }

  void _readSocksRequest() {
    if (_buffer.length < 4) return;
    final command = _buffer[1];
    final addressType = _buffer[3];
    String host;
    int port;
    var consumed = 0;
    switch (addressType) {
      case 0x01:
        if (_buffer.length < 10) return;
        host = _buffer.sublist(4, 8).join('.');
        port = (_buffer[8] << 8) | _buffer[9];
        consumed = 10;
      case 0x03:
        if (_buffer.length < 5) return;
        final length = _buffer[4];
        if (_buffer.length < 5 + length + 2) return;
        host = utf8.decode(_buffer.sublist(5, 5 + length));
        port = (_buffer[5 + length] << 8) | _buffer[6 + length];
        consumed = 5 + length + 2;
      case 0x04:
        if (_buffer.length < 22) return;
        final groups = <String>[];
        for (var index = 0; index < 16; index += 2) {
          groups.add(
            ((_buffer[4 + index] << 8) | _buffer[5 + index]).toRadixString(16),
          );
        }
        host = groups.join(':');
        port = (_buffer[20] << 8) | _buffer[21];
        consumed = 22;
      default:
        _replySocks(0x08);
        close();
        return;
    }
    _take(consumed);
    if (command != 0x01 || port <= 0) {
      _replySocks(command == 0x01 ? 0x01 : 0x07);
      close();
      return;
    }
    _phase = _Phase.tunnel;
    unawaited(_openTunnel(host, port, socks: true));
  }

  void _replySocks(int code) {
    socket.add(Uint8List.fromList([0x05, code, 0, 0x01, 0, 0, 0, 0, 0, 0]));
  }

  int? _headerEnd(List<int> bytes) {
    for (var index = 0; index + 3 < bytes.length; index++) {
      if (bytes[index] == 13 &&
          bytes[index + 1] == 10 &&
          bytes[index + 2] == 13 &&
          bytes[index + 3] == 10) {
        return index + 4;
      }
    }
    return null;
  }

  void _readHttpRequest() {
    final end = _headerEnd(_buffer);
    if (end == null) return;
    final headerBytes = _take(end);
    final header = ascii.decode(headerBytes, allowInvalid: true);
    final lines = header.split('\r\n');
    final requestLine = lines.first.split(' ');
    if (requestLine.length < 3) {
      close();
      return;
    }
    final method = requestLine[0].toUpperCase();
    final target = requestLine[1];
    final version = requestLine[2];
    String host;
    int port;
    String? rewrittenTarget;
    final connect = method == 'CONNECT';
    if (connect) {
      final split = target.lastIndexOf(':');
      if (split <= 0) {
        _replyHttp(400, 'Bad Request');
        close();
        return;
      }
      host = target.substring(0, split).replaceAll(RegExp(r'^\[|\]$'), '');
      port = int.tryParse(target.substring(split + 1)) ?? 0;
    } else {
      final uri = Uri.tryParse(target);
      final hostHeader = lines
          .skip(1)
          .where((line) => line.toLowerCase().startsWith('host:'))
          .map((line) => line.substring(5).trim())
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => null);
      if (uri != null && uri.scheme == 'http' && uri.host.isNotEmpty) {
        host = uri.host;
        port = uri.hasPort ? uri.port : 80;
        rewrittenTarget = uri.path.isEmpty ? '/' : uri.path;
        if (uri.hasQuery) rewrittenTarget = '$rewrittenTarget?${uri.query}';
      } else if (hostHeader != null && hostHeader.isNotEmpty) {
        final split = hostHeader.lastIndexOf(':');
        host = split > 0 ? hostHeader.substring(0, split) : hostHeader;
        port = split > 0
            ? int.tryParse(hostHeader.substring(split + 1)) ?? 80
            : 80;
        rewrittenTarget = target;
      } else {
        _replyHttp(400, 'Bad Request');
        close();
        return;
      }
      final rewritten = StringBuffer('$method $rewrittenTarget $version\r\n');
      for (final line in lines.skip(1)) {
        if (line.isEmpty) {
          continue;
        }
        final name = line.split(':').first.toLowerCase();
        if (name == 'proxy-connection' || name == 'proxy-authorization') {
          continue;
        }
        rewritten.write('$line\r\n');
      }
      rewritten.write('\r\n');
      _buffer.insertAll(0, utf8.encode(rewritten.toString()));
    }
    if (host.isEmpty || port <= 0) {
      _replyHttp(400, 'Bad Request');
      close();
      return;
    }
    _phase = _Phase.tunnel;
    unawaited(_openTunnel(host, port, socks: false, connect: connect));
  }

  void _replyHttp(int code, String reason) {
    socket.add(
      ascii.encode('HTTP/1.1 $code $reason\r\nConnection: close\r\n\r\n'),
    );
  }

  Future<void> _openTunnel(
    String host,
    int port, {
    required bool socks,
    bool connect = false,
  }) async {
    SangforTcpStream stream;
    try {
      stream = await dialer(host, port).timeout(dialTimeout);
    } on Object {
      if (_closed) return;
      if (socks) {
        _replySocks(0x01);
      } else {
        _replyHttp(502, 'Bad Gateway');
      }
      unawaited(close());
      return;
    }
    if (_closed) {
      await stream.close();
      return;
    }
    _stream = stream;
    if (socks) {
      _replySocks(0);
    } else if (connect) {
      socket.add(ascii.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
    }
    _pipeStream(stream);
    final leftover = Uint8List.fromList(_buffer);
    _buffer.clear();
    if (leftover.isNotEmpty) _enqueueSend(leftover);
  }

  void _pipeStream(SangforTcpStream stream) {
    _streamSubscription = stream.incoming.listen(
      socket.add,
      onDone: () async {
        try {
          await socket.flush();
          await socket.close();
        } on Object {
          // The client may already be gone.
        }
      },
      onError: (_) => close(),
    );
  }

  void _enqueueSend(Uint8List chunk) {
    final stream = _stream;
    if (stream == null) return;
    _sendChain = _sendChain
        .then((_) async {
          if (_closed || stream.isClosed) return;
          await stream.send(chunk);
        })
        .catchError((_) {
          close();
        });
  }

  Future<void> _onClientDone() async {
    final stream = _stream;
    if (stream == null) {
      await close();
      return;
    }
    try {
      await _sendChain;
      await stream.closeWrite();
    } on Object {
      await close();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _socketSubscription?.cancel();
    await _streamSubscription?.cancel();
    socket.destroy();
    await _stream?.close();
    onFinished(this);
  }
}
