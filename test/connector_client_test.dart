import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lolremote/connection/connector_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal stand-in for the PC connector, speaking the same protocol.
class FakeConnector {
  late HttpServer server;
  final hellos = <String>[];
  final commands = <String>[];

  int get port => server.port;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((raw) {
        final m = jsonDecode(raw as String) as Map<String, dynamic>;
        switch (m['type']) {
          case 'pair':
            if (m['code'] != '123456') {
              ws.add(jsonEncode({'type': 'error', 'message': 'Invalid or expired pairing code'}));
              ws.close();
              return;
            }
            ws.add(jsonEncode({'type': 'paired', 'token': 'tok', 'id': 'pc1', 'name': 'TEST-PC'}));
            ws.add(jsonEncode({'type': 'state', 'clientConnected': true, 'phase': 'None'}));
          case 'hello':
            hellos.add(m['token'] as String);
            ws.add(jsonEncode({'type': 'welcome', 'id': 'pc1', 'name': 'TEST-PC'}));
            ws.add(jsonEncode({'type': 'state', 'clientConnected': true, 'phase': 'Lobby'}));
          case 'cmd':
            commands.add(m['action'] as String);
            ws.add(jsonEncode({'type': 'result', 'id': m['id'], 'ok': true}));
        }
      });
    });
  }
}

Future<void> waitFor(bool Function() cond) async {
  for (var i = 0; i < 100 && !cond(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(cond(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('wrong code returns the connector error', () async {
    final pc = FakeConnector();
    await pc.start();
    final c = ConnectorClient();
    await c.init();
    expect(await c.pair('127.0.0.1', pc.port, '000000'), 'Invalid or expired pairing code');
    expect(c.saved, isNull);
    c.dispose();
  });

  test('pair, get state, send command, reconnect with token', () async {
    final pc = FakeConnector();
    await pc.start();
    final c = ConnectorClient();
    await c.init();

    expect(await c.pair('127.0.0.1', pc.port, '123456'), isNull);
    expect(c.saved?.name, 'TEST-PC');
    expect(c.link, LinkStatus.online);
    await waitFor(() => c.state?['phase'] == 'None');

    final r = await c.send('startQueue');
    expect(r.ok, isTrue);
    expect(pc.commands, ['startQueue']);
    c.dispose();

    // "App restart": new client loads the saved pairing and says hello with the token.
    final c2 = ConnectorClient();
    await c2.init();
    await waitFor(() => c2.link == LinkStatus.online && c2.state?['phase'] == 'Lobby');
    expect(pc.hellos, ['tok']);
    c2.dispose();
  });
}
