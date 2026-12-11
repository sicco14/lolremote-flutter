import 'package:flutter/material.dart';

import '../../connection/connector_client.dart';
import '../../lol/game_data.dart';
import '../../widgets/net_image.dart';

/// Rune pages: pick one of your pages, or apply a recommended page for your champion.
Future<void> showRunesSheet(
  BuildContext context, {
  required ConnectorClient client,
  required int championId, // 0 = none chosen yet
  required String position,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RunesSheet(client: client, championId: championId, position: position),
  );
}

class _RunesSheet extends StatefulWidget {
  final ConnectorClient client;
  final int championId;
  final String position;

  const _RunesSheet({required this.client, required this.championId, required this.position});

  @override
  State<_RunesSheet> createState() => _RunesSheetState();
}

class _RunesSheetState extends State<_RunesSheet> {
  List<Map>? _recommended; // null = loading
  String? _recError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.championId > 0) {
      _loadRecommended();
    } else {
      _recommended = const [];
    }
  }

  Future<void> _loadRecommended() async {
    final r = await widget.client.send('recommendedRunes', {
      'championId': widget.championId,
      'position': widget.position,
    });
    if (!mounted) return;
    setState(() {
      _recommended = r.ok ? (r.data as List? ?? const []).cast<Map>() : const [];
      _recError = r.ok ? null : r.error;
    });
  }

  Future<void> _run(String action, Map<String, dynamic> args) async {
    setState(() => _busy = true);
    final r = await widget.client.send(action, args);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'Failed')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final champName = GameData.instance.championName(widget.championId);
    return ListenableBuilder(
      // Pages update live (e.g. after selecting one in the client).
      listenable: widget.client,
      builder: (context, _) {
        final runes = widget.client.state?['champSelect']?['runes'] as Map?;
        final pages = (runes?['pages'] as List? ?? const []).cast<Map>();
        final currentId = runes?['currentId'];
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.85,
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Runes', style: theme.textTheme.titleLarge)),
                      IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.championId > 0 ? 'Recommended for $champName' : 'Recommended',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  if (widget.championId <= 0)
                    const Text('Hover or pick a champion to see recommendations.')
                  else if (_recommended == null)
                    const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
                  else if (_recError != null)
                    Text(_recError!)
                  else if (_recommended!.isEmpty)
                    const Text('No recommendations available.')
                  else
                    for (final r in _recommended!)
                      _PageTile(
                        title: '${GameData.instance.perkName((r['perks'] as List).first as int)} · '
                            '${GameData.instance.styleName(r['primaryStyleId'] as int)} / '
                            '${GameData.instance.styleName(r['subStyleId'] as int)}',
                        perks: (r['perks'] as List).cast<int>(),
                        primary: r['primaryStyleId'] as int,
                        sub: r['subStyleId'] as int,
                        selected: false,
                        trailing: const Icon(Icons.download),
                        onTap: _busy
                            ? null
                            : () => _run('applyRunes', {
                                  'name': champName,
                                  'primaryStyleId': r['primaryStyleId'],
                                  'subStyleId': r['subStyleId'],
                                  'perks': r['perks'],
                                }),
                      ),
                  const SizedBox(height: 16),
                  Text('Your pages', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  if (pages.isEmpty) const Text('No rune pages found.'),
                  for (final p in pages)
                    _PageTile(
                      title: p['name'] as String? ?? '',
                      perks: (p['perks'] as List).cast<int>(),
                      primary: p['primaryStyleId'] as int? ?? 0,
                      sub: p['subStyleId'] as int? ?? 0,
                      selected: p['id'] == currentId,
                      onTap: _busy || p['id'] == currentId ? null : () => _run('selectRunePage', {'pageId': p['id']}),
                    ),
                ],
              ),
              if (_busy) const Positioned.fill(child: ColoredBox(color: Colors.black38, child: Center(child: CircularProgressIndicator()))),
            ],
          ),
        );
      },
    );
  }
}

/// One page: keystone + tree icons, name, and the remaining runes as small icons.
class _PageTile extends StatelessWidget {
  final String title;
  final List<int> perks;
  final int primary;
  final int sub;
  final bool selected;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _PageTile({
    required this.title,
    required this.perks,
    required this.primary,
    required this.sub,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final data = GameData.instance;
    const gold = Color(0xFFC8AA6E);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? gold : Colors.transparent, width: 2),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              SizedBox(width: 44, height: 44, child: NetImage(perks.isEmpty ? null : data.perkIcon(perks.first))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        SizedBox(width: 16, height: 16, child: NetImage(data.styleIcon(primary))),
                        const SizedBox(width: 2),
                        SizedBox(width: 16, height: 16, child: NetImage(data.styleIcon(sub))),
                        const SizedBox(width: 6),
                        // remaining runes (without keystone and stat shards)
                        for (final p in perks.skip(1).take(5))
                          Padding(
                            padding: const EdgeInsets.only(right: 2),
                            child: SizedBox(width: 18, height: 18, child: NetImage(data.perkIcon(p))),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (selected) const Icon(Icons.check_circle, color: gold) else ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
