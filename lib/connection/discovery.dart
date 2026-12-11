import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A connector that answered our broadcast.
class FoundConnector {
  final String id; // stable connector id
  final String name; // PC name
  final String host; // IP it answered from
  final int port; // WebSocket port

  const FoundConnector({required this.id, required this.name, required this.host, required this.port});
}

const discoveryPort = 47124; // must match the connector
const defaultWsPort = 47123;
const _discoverMessage = 'lolremote-discover';

/// Broadcasts a discovery request on the Wi-Fi and collects answers for [timeout].
Future<List<FoundConnector>> discoverConnectors({Duration timeout = const Duration(seconds: 2)}) async {
  final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  sock.broadcastEnabled = true;
  final found = <String, FoundConnector>{};

  sock.listen((e) {
    if (e != RawSocketEvent.read) return;
    final dg = sock.receive();
    if (dg == null) return;
    try {
      final j = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
      if (j['service'] != 'lolremote') return;
      final id = j['id'] as String;
      found[id] = FoundConnector(
        id: id,
        name: j['name'] as String? ?? 'PC',
        host: dg.address.address,
        port: j['port'] as int? ?? defaultWsPort,
      );
    } catch (_) {
      // not ours
    }
  });

  final targets = await _broadcastTargets();
  final msg = utf8.encode(_discoverMessage);
  const rounds = 3; // UDP can drop packets: send a few times
  for (var i = 0; i < rounds; i++) {
    for (final t in targets) {
      try {
        sock.send(msg, t, discoveryPort);
      } catch (_) {
        // some networks refuse a target; try the others
      }
    }
    await Future<void>.delayed(timeout ~/ rounds);
  }
  sock.close();
  return found.values.toList();
}

// Global broadcast plus the /24 broadcast of each local address (some phones drop 255.255.255.255).
Future<List<InternetAddress>> _broadcastTargets() async {
  final targets = <String>{'255.255.255.255'};
  try {
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (a.isLoopback) continue;
        final parts = a.address.split('.');
        targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
  } catch (_) {}
  return targets.map(InternetAddress.new).toList();
}
