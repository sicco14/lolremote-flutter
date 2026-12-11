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
  final Map<int, String> _spellNames = {};
  final List<int> _classicSpells = []; // spells usable on Summoner's Rift, for the picker
  final Map<int, ({String name, String icon})> _perks = {}; // rune id -> name/icon
  final Map<int, ({String name, String icon})> _styles = {}; // rune tree id -> name/icon
  bool _loading = false;

  bool get loaded => _styles.isNotEmpty; // loaded last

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
      _classicSpells.clear(); // in case an earlier attempt failed halfway
      for (final s in spells) {
        final id = s['id'] as int;
        _spellIcons[id] = _assetUrl(s['iconPath'] as String);
        _spellNames[id] = s['name'] as String;
        if ((s['gameModes'] as List? ?? const []).contains('CLASSIC')) _classicSpells.add(id);
      }
      for (final p in await _getJson('$_base/v1/perks.json') as List) {
        _perks[p['id'] as int] = (name: p['name'] as String, icon: _assetUrl(p['iconPath'] as String));
      }
      final styles = await _getJson('$_base/v1/perkstyles.json') as Map;
      for (final s in styles['styles'] as List) {
        _styles[s['id'] as int] = (name: s['name'] as String, icon: _assetUrl(s['iconPath'] as String));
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
  String spellName(int id) => _spellNames[id] ?? 'Spell $id';

  /// Summoner's Rift spells, sorted by name.
  List<int> get classicSpells => [..._classicSpells]..sort((a, b) => spellName(a).compareTo(spellName(b)));

  /// All champion ids sorted by name (for the picker).
  List<int> get championIdsByName =>
      _champions.keys.toList()..sort((a, b) => championName(a).compareTo(championName(b)));

  String? perkIcon(int id) => _perks[id]?.icon;
  String perkName(int id) => _perks[id]?.name ?? '';
  String? styleIcon(int id) => _styles[id]?.icon;
  String styleName(int id) => _styles[id]?.name ?? '';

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
