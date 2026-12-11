import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../connection/connector_client.dart';
import '../lol/game_data.dart';
import '../lol/labels.dart';
import '../widgets/net_image.dart';
import 'champ_select/champion_picker.dart';
import 'champ_select/runes_sheet.dart';
import 'champ_select/spell_picker.dart';
import 'champ_select/swaps.dart';

// Palette for this screen.
const _gold = Color(0xFFC8AA6E);
const _goldDim = Color(0xFF785A28);
const _panel = Color(0xFF0F1E32);
const _teal = Color(0xFF0AC8B9);

/// Champ select: bans + timer on top, both teams, action bar at the bottom.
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
  bool _busy = false; // a command is running: disable buttons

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

  bool _anchored = false;

  void _anchor() {
    final newLeft = widget.view['timeLeftMs'] as int? ?? 0;
    // Every state push re-measures the time left with a few ms of network jitter.
    // Small corrections are ignored so the countdown doesn't stutter; real resets
    // (new turn or phase) are always several seconds apart.
    if (_anchored && (newLeft - _leftMs).abs() < 1000) return;
    _anchored = true;
    _anchorAt = DateTime.now();
    _anchorLeftMs = newLeft;
  }

  int get _leftMs => _leftMsAt(DateTime.now());

  int _leftMsAt(DateTime now) {
    final left = _anchorLeftMs - now.difference(_anchorAt).inMilliseconds;
    return left < 0 ? 0 : left;
  }

  /// Fraction of the phase left, read every frame by the timer bars.
  double _fractionLeft() {
    final total = widget.view['totalTimeMs'] as int? ?? 0;
    return total <= 0 ? 0.0 : (_leftMs / total).clamp(0.0, 1.0);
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

  // ---------------- data helpers ----------------

  Map<String, dynamic> get _v => widget.view;
  List<Map> get _myTeam => (_v['myTeam'] as List).cast<Map>();
  List<Map> get _theirTeam => (_v['theirTeam'] as List).cast<Map>();
  Map? get _myAction => _v['myAction'] as Map?;
  Map? get _me => _myTeam.cast<Map?>().firstWhere((p) => p!['isMe'] == true, orElse: () => null);

  /// The champion I'm on: locked > current hover > declared intent.
  int get _myChampion {
    final me = _me;
    final locked = me?['championId'] as int? ?? 0;
    if (locked > 0) return locked;
    final hover = _myAction?['type'] == 'pick' ? _myAction!['championId'] as int? ?? 0 : 0;
    return hover > 0 ? hover : me?['pickIntent'] as int? ?? 0;
  }

  String _playerLabel(Map p) {
    final name = p['name'] as String?;
    final pos = positionLabel(p['position'] as String? ?? '');
    return name ?? (pos.isEmpty ? 'A teammate' : 'Your $pos');
  }

  // ---------------- actions ----------------

  Future<bool> _run(String action, [Map<String, dynamic> args = const {}]) async {
    setState(() => _busy = true);
    final r = await widget.client.send(action, args);
    if (!mounted) return r.ok;
    setState(() => _busy = false);
    if (!r.ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'Failed')));
    }
    return r.ok;
  }

  Future<void> _openChampionPicker() async {
    final banning = _myAction?['type'] == 'ban';
    final locked = {
      for (final p in [..._myTeam, ..._theirTeam])
        if ((p['championId'] as int? ?? 0) > 0) p['championId'] as int,
    };
    final unavailable = {
      ...(_v['myBans'] as List).cast<int>(),
      ...(_v['theirBans'] as List).cast<int>(),
      ...locked,
      // the client refuses bans on what teammates want to play
      if (banning)
        for (final p in _myTeam)
          if (p['isMe'] != true && (p['pickIntent'] as int? ?? 0) > 0) p['pickIntent'] as int,
    };
    final id = await showChampionPicker(
      context,
      title: banning ? 'Ban a champion' : (_v['phase'] == 'PLANNING' ? 'Declare your champion' : 'Pick your champion'),
      available: ((banning ? _v['bannable'] : _v['pickable']) as List? ?? const []).cast<int>(),
      unavailable: unavailable,
    );
    if (id != null) await _run('hover', {'championId': id});
  }

  Future<void> _openSpellPicker(int slot) async {
    final me = _me;
    if (me == null) return;
    final s1 = me['spell1'] as int? ?? 0;
    final s2 = me['spell2'] as int? ?? 0;
    final picked = await showSpellPicker(context, current: slot == 1 ? s1 : s2);
    if (picked == null) return;
    // Choosing the other slot's spell swaps them, like in the client.
    final (n1, n2) = slot == 1 ? (picked, picked == s2 ? s1 : s2) : (picked == s1 ? s2 : s1, picked);
    if (n1 != s1 || n2 != s2) await _run('setSpells', {'spell1': n1, 'spell2': n2});
  }

  Future<void> _openRunes() => showRunesSheet(
        context,
        client: widget.client,
        championId: _myChampion,
        position: _me?['position'] as String? ?? '',
      );

  Future<void> _openSwap(Map player) async {
    final offers = offersFor(_v, player['cellId'] as int).where((o) => o.state == 'AVAILABLE' || o.state == 'SENT').toList();
    if (offers.isEmpty) return;
    final choice = await showSwapOptions(context, playerLabel: _playerLabel(player), offers: offers);
    if (choice == null) return;
    final (action, offer) = choice;
    await _run(action, {'kind': offer.kind, 'offerId': offer.id}); // 'id' is taken by the command id
  }

  // Incoming swap requests pop up once each.
  final Set<String> _shownRequests = {};

  void _checkIncomingRequests() {
    for (final p in _myTeam) {
      for (final o in offersFor(_v, p['cellId'] as int)) {
        final key = '${o.kind}:${o.id}';
        if (o.state != 'RECEIVED') {
          _shownRequests.remove(key); // may be asked again later
          continue;
        }
        if (!_shownRequests.add(key)) continue;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showDialog<void>(
            context: context,
            builder: (_) => IncomingSwapDialog(client: widget.client, offer: o, fromLabel: _playerLabel(p)),
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final myTeam = _myTeam;
    final theirTeam = _theirTeam;
    final myAction = _myAction;
    final me = _me;
    final rows = myTeam.length > theirTeam.length ? myTeam.length : theirTeam.length;
    _checkIncomingRequests();

    return ListenableBuilder(
      listenable: GameData.instance,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _Header(
                title: _title(),
                leftMs: _leftMs,
                fraction: _fractionLeft,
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
                                        swap: _swapIndicator(myTeam[i]),
                                        onSwap: () => _openSwap(myTeam[i]),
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
              _ActionBar(
                me: me,
                keystone: _currentKeystone(),
                busy: _busy,
                main: _mainButton(),
                onRunes: _openRunes,
                onSpell: _openSpellPicker,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ⇅ under a teammate's spells: sent request shows an hourglass.
  _SwapIndicator _swapIndicator(Map p) {
    if (p['isMe'] == true) return _SwapIndicator.none;
    final offers = offersFor(_v, p['cellId'] as int);
    if (offers.any((o) => o.state == 'SENT')) return _SwapIndicator.sent;
    if (offers.any((o) => o.state == 'AVAILABLE')) return _SwapIndicator.available;
    return _SwapIndicator.none;
  }

  int? _currentKeystone() {
    final runes = _v['runes'] as Map?;
    final page = (runes?['pages'] as List? ?? const []).cast<Map>().where((p) => p['id'] == runes?['currentId']).firstOrNull;
    final perks = (page?['perks'] as List? ?? const []);
    return perks.isEmpty ? null : perks.first as int;
  }

  /// Center of the action bar, depending on phase and whose turn it is.
  Widget _mainButton() {
    final action = _myAction;
    final phase = _v['phase'];
    final data = GameData.instance;
    if (action == null) {
      if (phase == 'PLANNING') {
        final intent = _me?['pickIntent'] as int? ?? 0;
        return _MainButton(
          label: intent > 0 ? '${data.championName(intent)} · change' : 'Declare champion',
          onTap: _busy ? null : _openChampionPicker,
        );
      }
      final locked = (_me?['championId'] as int? ?? 0) > 0;
      return _MainButton(label: locked ? 'Locked in' : 'Waiting …', onTap: null);
    }
    final banning = action['type'] == 'ban';
    final hover = action['championId'] as int? ?? 0;
    if (hover <= 0) {
      return _MainButton(label: banning ? 'Choose a ban' : 'Choose champion', onTap: _busy ? null : _openChampionPicker);
    }
    // Hovered: search again on the left, confirm on the right.
    return Row(
      children: [
        IconButton(
          onPressed: _busy ? null : _openChampionPicker,
          icon: const Icon(Icons.search, color: _gold),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
        ),
        Expanded(
          child: FilledButton(
            onPressed: _busy ? null : () => _run('lock'),
            style: FilledButton.styleFrom(
              backgroundColor: banning ? const Color(0xFFB0302A) : _gold,
              foregroundColor: banning ? Colors.white : Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              // full bar height, same corners as the other bar buttons
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 16),
            ),
            child: FittedBox(
              child: Text(
                banning ? 'BAN ${data.championName(hover).toUpperCase()}' : 'LOCK IN',
                style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _SwapIndicator { none, available, sent }

class _MainButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _MainButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _BarButton(
      onTap: onTap,
      child: FittedBox(
        child: Text(
          label,
          style: TextStyle(color: onTap == null ? Colors.white54 : _gold, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

// ---------------- header ----------------

class _Header extends StatelessWidget {
  final String title;
  final int leftMs;
  final double Function() fraction; // polled every frame by the bars
  final bool infinite;
  final List<int> myBans;
  final List<int> theirBans;
  final int numBans;

  const _Header({
    required this.title,
    required this.leftMs,
    required this.fraction,
    required this.infinite,
    required this.myBans,
    required this.theirBans,
    required this.numBans,
  });

  @override
  Widget build(BuildContext context) {
    final perTeam = numBans ~/ 2; // empty ban slots to show per side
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

/// Countdown bar that redraws every frame, so it drains smoothly instead of
/// stepping with the 250 ms screen refresh.
class _TimeBar extends StatefulWidget {
  final double Function() fraction;

  const _TimeBar({required this.fraction});

  @override
  State<_TimeBar> createState() => _TimeBarState();
}

class _TimeBarState extends State<_TimeBar> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => setState(() {}))..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: LinearProgressIndicator(
        value: widget.fraction(),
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
                    child: NetImage(GameData.instance.championIcon(ids[i])),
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
  final _SwapIndicator swap;
  final VoidCallback onSwap;

  const _AllyRow({required this.p, required this.myHover, required this.swap, required this.onSwap});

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
              if (swap != _SwapIndicator.none)
                // generous tap area: the icon itself is small
                InkWell(
                  onTap: onSwap,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      swap == _SwapIndicator.sent ? Icons.hourglass_top : Icons.swap_vert,
                      size: 20,
                      color: _gold,
                    ),
                  ),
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
          if (posIcon != null) SizedBox(width: 22, height: 22, child: NetImage(posIcon, fit: BoxFit.contain)),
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
            Opacity(opacity: 0.35, child: NetImage(tile, alignment: mirrored ? Alignment.centerRight : Alignment.centerLeft)),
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
                      child: NetImage(GameData.instance.championIcon(championId)),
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
      child: url == null ? Container(color: Colors.white10) : NetImage(url),
    );
  }
}

// ---------------- bottom action bar ----------------

class _ActionBar extends StatelessWidget {
  final Map? me;
  final int? keystone; // current rune page's keystone
  final bool busy;
  final Widget main; // center: search / lock in / ban
  final VoidCallback onRunes;
  final void Function(int slot) onSpell;

  const _ActionBar({
    required this.me,
    required this.keystone,
    required this.busy,
    required this.main,
    required this.onRunes,
    required this.onSpell,
  });

  @override
  Widget build(BuildContext context) {
    final keystoneIcon = keystone == null ? null : GameData.instance.perkIcon(keystone!);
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
            // current keystone, opens the rune pages
            _BarButton(
              onTap: busy ? null : onRunes,
              child: keystoneIcon == null
                  ? const Icon(Icons.blur_circular, color: _gold)
                  : SizedBox(width: 40, height: 40, child: NetImage(keystoneIcon)),
            ),
            const SizedBox(width: 6),
            Expanded(child: main),
            const SizedBox(width: 6),
            // spells kept small so the main button gets the room
            _BarButton(
              minWidth: 44,
              onTap: busy || me == null ? null : () => onSpell(1),
              child: _SpellIcon(me?['spell1'] as int? ?? 0, size: 32),
            ),
            const SizedBox(width: 4),
            _BarButton(
              minWidth: 44,
              onTap: busy || me == null ? null : () => onSpell(2),
              child: _SpellIcon(me?['spell2'] as int? ?? 0, size: 32),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double minWidth;

  const _BarButton({required this.child, required this.onTap, this.minWidth = 56});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF16263C),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth),
          child: Center(child: Padding(padding: const EdgeInsets.all(6), child: child)),
        ),
      ),
    );
  }
}
