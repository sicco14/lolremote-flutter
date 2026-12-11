import 'package:flutter/material.dart';

import '../../lol/game_data.dart';
import '../../widgets/net_image.dart';

/// Full-height champion search. Returns the chosen champion id, or null.
/// [available] = what the client allows (owned/free for picks, all for bans);
/// [unavailable] = banned or already locked, shown greyed out.
Future<int?> showChampionPicker(
  BuildContext context, {
  required String title,
  required List<int> available,
  required Set<int> unavailable,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ChampionPicker(title: title, available: available, unavailable: unavailable),
  );
}

class _ChampionPicker extends StatefulWidget {
  final String title;
  final List<int> available;
  final Set<int> unavailable;

  const _ChampionPicker({required this.title, required this.available, required this.unavailable});

  @override
  State<_ChampionPicker> createState() => _ChampionPickerState();
}

class _ChampionPickerState extends State<_ChampionPicker> {
  String _query = '';

  // "Kai'Sa", "kai sa" and "kaisa" all match.
  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]"), '');

  @override
  void initState() {
    super.initState();
    // Retries the CommunityDragon download if it failed at app start.
    GameData.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilds once game data arrives.
    return ListenableBuilder(listenable: GameData.instance, builder: (context, _) => _buildSheet(context));
  }

  Widget _buildSheet(BuildContext context) {
    final data = GameData.instance;
    // Before the lists arrive (or if the client sent none), offer every champion.
    final pool = widget.available.isEmpty ? data.championIdsByName : widget.available;
    final q = _norm(_query);
    final ids = pool.where((id) => q.isEmpty || _norm(data.championName(id)).contains(q)).toList()
      ..sort((a, b) => data.championName(a).compareTo(data.championName(b)));

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.9,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search champion',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: pool.isEmpty
                ? _EmptyPool(onRetry: () => GameData.instance.load())
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 80, // ~4-5 columns on a phone
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: ids.length,
                    itemBuilder: (_, i) {
                      final id = ids[i];
                      final blocked = widget.unavailable.contains(id);
                      return InkWell(
                        onTap: blocked ? null : () => Navigator.of(context).pop(id),
                        borderRadius: BorderRadius.circular(8),
                        child: Opacity(
                          opacity: blocked ? 0.3 : 1,
                          child: Column(
                            children: [
                              AspectRatio(
                                aspectRatio: 1,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: NetImage(data.championIcon(id)),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                data.championName(id),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Shown when neither the client's champion list nor the champion data is available yet.
class _EmptyPool extends StatelessWidget {
  final VoidCallback onRetry;

  const _EmptyPool({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Loading champions…'),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
