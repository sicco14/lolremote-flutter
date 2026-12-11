import 'package:shared_preferences/shared_preferences.dart';

/// The PC this phone is paired with, persisted across app restarts.
class SavedConnector {
  final String id; // connector id, used to re-find the PC after an IP change
  final String name; // PC name
  final String host;
  final int port;
  final String token; // secret from pairing

  const SavedConnector({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.token,
  });

  SavedConnector withHost(String newHost) =>
      SavedConnector(id: id, name: name, host: newHost, port: port, token: token);

  static const _prefix = 'connector.';

  static Future<SavedConnector?> load() async {
    final p = await SharedPreferences.getInstance();
    final token = p.getString('${_prefix}token');
    if (token == null) return null;
    return SavedConnector(
      id: p.getString('${_prefix}id') ?? '',
      name: p.getString('${_prefix}name') ?? 'PC',
      host: p.getString('${_prefix}host') ?? '',
      port: p.getInt('${_prefix}port') ?? 0,
      token: token,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('${_prefix}id', id);
    await p.setString('${_prefix}name', name);
    await p.setString('${_prefix}host', host);
    await p.setInt('${_prefix}port', port);
    await p.setString('${_prefix}token', token);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    for (final k in ['id', 'name', 'host', 'port', 'token']) {
      await p.remove('$_prefix$k');
    }
  }
}
