import 'dart:async';

import 'package:flutter/material.dart';

import '../connection/connector_client.dart';
import '../lol/game_data.dart';
import '../lol/labels.dart';

// Palette for this screen.
const _gold = Color(0xFFC8AA6E);
const _goldDim = Color(0xFF785A28);
const _panel = Color(0xFF0F1E32);
const _teal = Color(0xFF0AC8B9);

/// Champ select: bans + timer on top, both teams, action bar at the bottom.
/// Step 1: display only; actions follow.
class ChampSelectScreen extends StatefulWidget {
  final ConnectorClient client;
  final Map<String, dynamic> view; // "champSelect" from the connector state

  const ChampSelectScreen({super.key, required this.client, required this.view});

  @override
  State<ChampSelectScreen> createState() => _ChampSelectScreenState();
}

class _ChampSelectScreenState extends State<ChampSelectScreen> {
  // Countdown anchor: remaining ms at the moment the view arrived.
  late DateTime _anchorAt;
  late int _anchorLeftMs;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _anchor();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
    GameData.instance.load(); // no-op if already loaded
  }

  @override
  void didUpdateWidget(ChampSelectScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.view, widget.view)) _anchor();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _anchor() {
    _anchorAt = DateTime.now();
    _anchorLeftMs = widget.view['timeLeftMs'] as int? ?? 0;
  }

  int get _leftMs {
    final left = _anchorLeftMs - DateTime.now().difference(_anchorAt).inMilliseconds;
    return left < 0 ? 0 : left;
  }

  String _title() {
    final v = widget.view;
    final action = v['myAction'] as Map?;
    return switch (v['phase']) {
      'PLANNING' => 'DECLARE YOUR CHAMPION',
      'BAN_PICK' when action?['type'] == 'ban' => 'BAN A CHAMPION!',
      'BAN_PICK' when action?['type'] == 'pick' => 'PICK YOUR CHAMPION!',
      'BAN_PICK' => 'WAITING …',
      'FINALIZATION' => 'FINALIZE YOUR LOADOUT',
      'GAME_STARTING' => 'GAME STARTING',
      _ => 'CHAMP SELECT',
    };
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final myTeam = (v['myTeam'] as List).cast<Map>();
    final theirTeam = (v['theirTeam'] as List).cast<Map>();
    final swapCells = {
      for (final o in (v['pickOrderSwaps'] as List).cast<Map>())
        if (o['state'] == 'AVAILABLE') o['cellId'],
    };
    final myAction = v['myAction'] as Map?;
    final me = myTeam.cast<Map?>().firstWhere((p) => p!['isMe'] == true, orElse: () => null);
    final rows = myTeam.length > theirTeam.length ? myTeam.length : theirTeam.length;

    return ListenableBuilder(
      listenable: GameData.instance,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _Header(
                title: _title(),
                leftMs: _leftMs,
                totalMs: v['totalTimeMs'] as int? ?? 0,
                infinite: v['isInfinite'] == true,
                myBans: (v['myBans'] as List).cast<int>(),
                theirBans: (v['theirBans'] as List).cast<int>(),
                numBans: v['numBans'] as int? ?? 0,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    children: [
                      for (var i = 0; i < rows; i++)
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: i < myTeam.length
                                    ? _AllyRow(
                                        p: myTeam[i],
                                        myHover: myTeam[i]['isMe'] == true ? (myAction?['championId'] as int?) : null,
                                        canSwap: swapCells.contains(myTeam[i]['cellId']),
                                      )
                                    : const SizedBox(),
                              ),
                              const SizedBox(width: 6),
                              Expanded(child: i < theirTeam.length ? _EnemyRow(p: theirTeam[i]) : const SizedBox()),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _ActionBar(me: me, myAction: myAction),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- header ----------------

class _Header extends StatelessWidget {
  final String title;
  final int leftMs;
  final int totalMs;
  final bool infinite;
  final List<int> myBans;
  final List<int> theirBans;
  final int numBans;

  const _Header({
    required this.title,
    required this.leftMs,
    required this.totalMs,
    required this.infinite,
    required this.myBans,
    required this.theirBans,
    required this.numBans,
  });

  @override
  Widget build(BuildContext context) {
    final perTeam = numBans ~/ 2; // empty ban slots to show per side
    final fraction = totalMs <= 0 ? 0.0 : (leftMs / totalMs).clamp(0.0, 1.0);
    final seconds = (leftMs / 1000).ceil();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _BanRow(ids: myBans, slots: perTeam, alignEnd: false)),
              SizedBox(
                width: 120,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, height: 1.2),
                ),
              ),
              Expanded(child: _BanRow(ids: theirBans, slots: perTeam, alignEnd: true)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              // Left bar drains towards the timer, right bar mirrors it.
              Expanded(child: Transform.flip(flipX: true, child: _TimeBar(fraction: fraction))),
              SizedBox(
                width: 64,
                child: Text(
                  infinite ? '∞' : '$seconds',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(child: _TimeBar(fraction: fraction)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimeBar extends StatelessWidget {
  final double fraction;

  const _TimeBar({required this.fraction});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: fraction,
        minHeight: 8,
        color: _teal,
        backgroundColor: _panel,
      ),
    );
  }
}

class _BanRow extends StatelessWidget {
  final List<int> ids;
  final int slots;
  final bool alignEnd;

  const _BanRow({required this.ids, required this.slots, required this.alignEnd});

  @override
  Widget build(BuildContext context) {
    final count = slots > ids.length ? slots : ids.length;
    return Wrap(
      alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
      spacing: 2,
      runSpacing: 2,
      children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            width: 28,
            height: 28,
            child: i < ids.length
                ? ColorFiltered(
                    // banned = greyed out
                    colorFilter: const ColorFilter.matrix([
                      0.33, 0.33, 0.33, 0, 0, //
                      0.33, 0.33, 0.33, 0, 0,
                      0.33, 0.33, 0.33, 0, 0,
                      0, 0, 0, 1, 0,
                    ]),
                    child: _NetImage(GameData.instance.championIcon(ids[i])),
                  )
                : Container(decoration: BoxDecoration(border: Border.all(color: _goldDim), color: _panel)),
          ),
      ],
    );
  }
}

// ---------------- team rows ----------------

class _AllyRow extends StatelessWidget {
  final Map p;
  final int? myHover; // my current action's champion (hover before lock)
  final bool canSwap;

  const _AllyRow({required this.p, required this.myHover, required this.canSwap});

  @override
  Widget build(BuildContext context) {
    final data = GameData.instance;
    final locked = p['championId'] as int? ?? 0;
    final hover = (myHover ?? 0) > 0 ? myHover! : p['pickIntent'] as int? ?? 0;
    final shown = locked > 0 ? locked : hover;
    final isMe = p['isMe'] == true;
    final acting = p['acting'] != null;
    final position = p['position'] as String? ?? '';
    final posIcon = GameData.positionIcon(position);

    return _RowFrame(
      championId: shown,
      highlight: isMe,
      mirrored: false,
      child: Row(
        children: [
          // spells + swap button column
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _SpellIcon(p['spell1'] as int? ?? 0),
              const SizedBox(height: 2),
              _SpellIcon(p['spell2'] as int? ?? 0),
              if (canSwap && !isMe)
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.swap_vert, size: 18, color: _gold),
                ),
            ],
          ),
          const SizedBox(width: 6),
          _ChampCircle(championId: shown, locked: locked > 0, acting: acting),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shown > 0 ? data.championName(shown).toUpperCase() : positionLabel(position),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isMe ? _gold : Colors.white,
                  ),
                ),
                Text(
                  p['name'] as String? ?? 'Hidden',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: isMe ? _gold : Colors.white70),
                ),
              ],
            ),
          ),
          if (posIcon != null) SizedBox(width: 22, height: 22, child: _NetImage(posIcon, fit: BoxFit.contain)),
        ],
      ),
    );
  }
}

class _EnemyRow extends StatelessWidget {
  final Map p;

  const _EnemyRow({required this.p});

  @override
  Widget build(BuildContext context) {
    final id = p['championId'] as int? ?? 0;
    return _RowFrame(
      championId: id,
      highlight: false,
      mirrored: true,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (id > 0)
                  Text(
                    GameData.instance.championName(id).toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                Text(
                  p['name'] as String? ?? 'Hidden Player',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
          ),
          _ChampCircle(championId: id, locked: id > 0, acting: p['acting'] != null),
        ],
      ),
    );
  }
}

/// Row background: champion splash crop fading into the panel color.
class _RowFrame extends StatelessWidget {
  final int championId;
  final bool highlight; // my own row
  final bool mirrored; // enemy side: splash on the right
  final Widget child;

  const _RowFrame({required this.championId, required this.highlight, required this.mirrored, required this.child});

  @override
  Widget build(BuildContext context) {
    final tile = championId > 0 ? GameData.instance.championTile(championId) : null;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFF1A2C45) : _panel,
        border: Border(
          left: BorderSide(color: highlight ? _gold : Colors.transparent, width: 3),
          bottom: BorderSide(color: highlight ? _gold : _goldDim.withValues(alpha: 0.4)),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (tile != null)
            Opacity(opacity: 0.35, child: _NetImage(tile, alignment: mirrored ? Alignment.centerRight : Alignment.centerLeft)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: child),
        ],
      ),
    );
  }
}

/// Round portrait. Hovered = faded, locked = full; gold ring while this player is acting.
class _ChampCircle extends StatelessWidget {
  final int championId;
  final bool locked;
  final bool acting;

  const _ChampCircle({required this.championId, required this.locked, required this.acting});

  static const size = 52.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black26,
              border: Border.all(color: _goldDim, width: 2),
            ),
            child: ClipOval(
              child: championId > 0
                  ? Opacity(
                      opacity: locked ? 1 : 0.55,
                      child: _NetImage(GameData.instance.championIcon(championId)),
                    )
                  : const Center(child: Text('?', style: TextStyle(fontSize: 26, color: _gold))),
            ),
          ),
          if (acting) const CircularProgressIndicator(strokeWidth: 3, color: _gold),
        ],
      ),
    );
  }
}

class _SpellIcon extends StatelessWidget {
  final int id;
  final double size;

  const _SpellIcon(this.id, {this.size = 20});

  @override
  Widget build(BuildContext context) {
    final url = GameData.instance.spellIcon(id);
    return SizedBox(
      width: size,
      height: size,
      child: url == null ? Container(color: Colors.white10) : _NetImage(url),
    );
  }
}

// ---------------- bottom action bar ----------------

class _ActionBar extends StatelessWidget {
  final Map? me;
  final Map? myAction;

  const _ActionBar({required this.me, required this.myAction});

  @override
  Widget build(BuildContext context) {
    final type = myAction?['type'];
    final label = switch (type) {
      'ban' => 'Choose a ban',
      'pick' => 'Choose champion',
      _ => 'Waiting …',
    };
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _goldDim.withValues(alpha: 0.6)),
      ),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            const _BarButton(onTap: null, child: Icon(Icons.auto_awesome, color: _gold)), // runes (step 5)
            const SizedBox(width: 6),
            const _BarButton(onTap: null, child: Icon(Icons.blur_circular, color: _gold)), // keystone
            const SizedBox(width: 6),
            Expanded(
              child: _BarButton(
                onTap: null, // champion search (step 2)
                child: Text(label, style: const TextStyle(color: _gold, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 6),
            _BarButton(onTap: null, child: _SpellIcon(me?['spell1'] as int? ?? 0, size: 44)), // spells (step 3)
            const SizedBox(width: 6),
            _BarButton(onTap: null, child: _SpellIcon(me?['spell2'] as int? ?? 0, size: 44)),
          ],
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _BarButton({required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF16263C),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 56),
          child: Center(child: Padding(padding: const EdgeInsets.all(6), child: child)),
        ),
      ),
    );
  }
}

/// Network image with a neutral placeholder on error.
class _NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final Alignment alignment;

  const _NetImage(this.url, {this.fit = BoxFit.cover, this.alignment = Alignment.center});

  @override
  Widget build(BuildContext context) {
    return Image.network(
      url,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true, // no flicker when the row rebuilds
      errorBuilder: (_, _, _) => const SizedBox(),
    );
  }
}
