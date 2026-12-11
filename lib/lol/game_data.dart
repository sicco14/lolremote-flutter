import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Champion + summoner spell data and image URLs from CommunityDragon.
/// Loaded once at app start; widgets rebuild when it arrives.
class GameData extends ChangeNotifier {
  GameData._();

  static final instance = GameData._();

  static const _base = 'https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default';
  static const _positionBase =
      'https://raw.communitydragon.org/latest/plugins/rcp-fe-lol-clash/global/default/assets/images/position-selector/positions';

  final Map<int, ({String name, String alias})> _champions = {};
  final Map<int, String> _spellIcons = {}; // spell id -> icon URL
  bool _loading = false;

  bool get loaded => _champions.isNotEmpty;

  Future<void> load() async {
    if (loaded || _loading) return;
    _loading = true;
    try {
      final champs = await _getJson('$_base/v1/champion-summary.json') as List;
      for (final c in champs) {
        final id = c['id'] as int;
        if (id > 0) _champions[id] = (name: c['name'] as String, alias: c['alias'] as String);
      }
      final spells = await _getJson('$_base/v1/summoner-spells.json') as List;
      for (final s in spells) {
        _spellIcons[s['id'] as int] = _assetUrl(s['iconPath'] as String);
      }
      notifyListeners();
    } catch (_) {
      // Offline: names fall back to ids, images show placeholders. Retried on next call.
    } finally {
      _loading = false;
    }
  }

  String championName(int id) => _champions[id]?.name ?? (id > 0 ? '#$id' : '');

  /// Square champion portrait.
  String championIcon(int id) => '$_base/v1/champion-icons/$id.png';

  /// Wide splash crop of the base skin, used as row background.
  String? championTile(int id) {
    final alias = _champions[id]?.alias.toLowerCase();
    return alias == null ? null : '$_base/assets/characters/$alias/skins/base/images/${alias}_splash_tile_0.jpg';
  }

  String? spellIcon(int id) => _spellIcons[id];

  /// top | jungle | middle | bottom | utility
  static String? positionIcon(String position) =>
      position.isEmpty ? null : '$_positionBase/icon-position-${position.toLowerCase()}.png';

  // "/lol-game-data/assets/DATA/Spells/x.png" -> CommunityDragon URL (paths are lowercase there).
  static String _assetUrl(String lcuPath) =>
      '$_base/${lcuPath.replaceFirst('/lol-game-data/assets/', '').toLowerCase()}';

  static Future<Object?> _getJson(String url) async {
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      return jsonDecode(await res.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }
}
