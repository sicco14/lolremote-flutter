import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

import 'discovery.dart';
import 'saved_connector.dart';

enum LinkStatus { offline, connecting, online }

/// Result of a command sent to the connector.
class CmdResult {
  final bool ok;
  final String? error;
  final Object? data; // e.g. recommended rune pages

  const CmdResult(this.ok, [this.error, this.data]);
}

/// WebSocket link to the PC connector: pairing, auto-reconnect, state and commands.
class ConnectorClient extends ChangeNotifier {
  static const _reconnectInterval = Duration(seconds: 3);
  static const _connectTimeout = Duration(seconds: 4);
  static const _commandTimeout = Duration(seconds: 10);
  static const _rediscoverAfterFailures = 2; // then look for the PC under a new IP

  SavedConnector? saved; // null = not paired -> connect screen
  LinkStatus link = LinkStatus.offline;
  Map<String, dynamic>? state; // latest "state" message from the connector
  String? notice; // message for the connect screen, e.g. "PC removed this phone"

  WebSocket? _ws;
  Timer? _reconnectTimer;
  int _failures = 0;
  int _nextCmdId = 1;
  final _pending = <int, Completer<CmdResult>>{};

  Future<void> init() async {
    saved = await SavedConnector.load();
    if (saved != null) _startReconnectLoop();
    notifyListeners();
  }

  // ---------- pairing ----------

  /// Pairs with the connector at [host]. Returns an error message, or null on success.
  Future<String?> pair(String host, int port, String code) async {
    final WebSocket ws;
    try {
      ws = await WebSocket.connect('ws://$host:$port/ws').timeout(_connectTimeout);
    } catch (_) {
      return 'Could not reach $host. Is the connector running and on the same Wi-Fi?';
    }
    final first = _attach(ws);
    ws.add(jsonEncode({'type': 'pair', 'code': code, 'device': await _deviceName()}));
    final Map<String, dynamic> reply;
    try {
      reply = await first.timeout(_connectTimeout);
    } catch (_) {
      return 'No answer from the connector.';
    }
    if (reply['type'] != 'paired') {
      await ws.close();
      return reply['message'] as String? ?? 'Pairing failed.';
    }
    saved = SavedConnector(
      id: reply['id'] as String,
      name: reply['name'] as String? ?? 'PC',
      host: host,
      port: port,
      token: reply['token'] as String,
    );
    await saved!.save();
    notice = null;
    _online(ws);
    _startReconnectLoop();
    return null;
  }

  Future<void> unpair() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final ws = _ws;
    _ws = null;
    await ws?.close();
    await SavedConnector.clear();
    saved = null;
    state = null;
    link = LinkStatus.offline;
    notifyListeners();
  }

  // ---------- connection ----------

  void _startReconnectLoop() {
    _connect();
    _reconnectTimer ??= Timer.periodic(_reconnectInterval, (_) => _connect());
  }

  Future<void> _connect() async {
    final s = saved;
    if (s == null || link != LinkStatus.offline) return;
    link = LinkStatus.connecting;
    notifyListeners();
    try {
      final ws = await WebSocket.connect('ws://${s.host}:${s.port}/ws').timeout(_connectTimeout);
      final first = _attach(ws);
      ws.add(jsonEncode({'type': 'hello', 'token': s.token}));
      final reply = await first.timeout(_connectTimeout);
      if (reply['type'] == 'welcome') {
        _failures = 0;
        _online(ws);
        return;
      }
      // Token rejected: the PC unpaired this phone.
      await ws.close();
      await unpair();
      notice = 'The PC removed this phone. Pair again.';
      notifyListeners();
    } catch (_) {
      link = LinkStatus.offline;
      _failures++;
      if (_failures % _rediscoverAfterFailures == 0) _rediscover();
      notifyListeners();
    }
  }

  // DHCP may have given the PC a new IP: find it again by its id.
  Future<void> _rediscover() async {
    final s = saved;
    if (s == null) return;
    try {
      final found = await discoverConnectors();
      for (final f in found) {
        if (f.id == s.id && f.host != s.host) {
          saved = s.withHost(f.host);
          await saved!.save();
        }
      }
    } catch (_) {}
  }

  /// Listens to [ws]; the returned future completes with the first message (handshake reply).
  Future<Map<String, dynamic>> _attach(WebSocket ws) {
    final first = Completer<Map<String, dynamic>>();
    ws.listen(
      (raw) {
        final Map<String, dynamic> msg;
        try {
          msg = jsonDecode(raw as String) as Map<String, dynamic>;
        } catch (_) {
          return;
        }
        if (!first.isCompleted) {
          first.complete(msg);
        } else {
          _onMessage(msg);
        }
      },
      onDone: () {
        if (!first.isCompleted) first.completeError(StateError('closed'));
        _onClosed(ws);
      },
      cancelOnError: true,
    );
    return first.future;
  }

  void _online(WebSocket ws) {
    _ws = ws;
    link = LinkStatus.online;
    notifyListeners();
  }

  void _onMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'state':
        state = msg;
        notifyListeners();
      case 'result':
        _pending.remove(msg['id'])?.complete(CmdResult(msg['ok'] == true, msg['error'] as String?, msg['data']));
    }
  }

  void _onClosed(WebSocket ws) {
    if (!identical(ws, _ws)) return;
    _ws = null;
    link = LinkStatus.offline;
    state = null;
    for (final c in _pending.values) {
      c.complete(const CmdResult(false, 'Connection lost'));
    }
    _pending.clear();
    if (ws.closeCode == 4001) {
      // Connector pressed "Unpair".
      unpair();
      notice = 'The PC removed this phone. Pair again.';
    }
    notifyListeners();
  }

  // ---------- commands ----------

  /// Sends a command, e.g. send('createLobby', {'queueId': 420}).
  Future<CmdResult> send(String action, [Map<String, dynamic> args = const {}]) async {
    final ws = _ws;
    if (ws == null) return const CmdResult(false, 'Not connected to your PC');
    final id = _nextCmdId++;
    final done = Completer<CmdResult>();
    _pending[id] = done;
    ws.add(jsonEncode({...args, 'type': 'cmd', 'id': id, 'action': action}));
    return done.future.timeout(_commandTimeout, onTimeout: () {
      _pending.remove(id);
      return const CmdResult(false, 'No answer from your PC');
    });
  }

  // "Google Pixel 8" -> shown in the connector window.
  static Future<String> _deviceName() async {
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      final brand = a.manufacturer.isEmpty ? '' : a.manufacturer[0].toUpperCase() + a.manufacturer.substring(1);
      return a.model.toLowerCase().startsWith(brand.toLowerCase()) ? a.model : '$brand ${a.model}'.trim();
    } catch (_) {
      return 'Phone';
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    final ws = _ws;
    _ws = null; // so _onClosed ignores the close we trigger here
    ws?.close();
    super.dispose();
  }
}
