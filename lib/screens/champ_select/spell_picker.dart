import 'package:flutter/material.dart';

import '../../lol/game_data.dart';
import '../../widgets/net_image.dart';

/// Grid of Summoner's Rift spells. Returns the chosen spell id, or null.
Future<int?> showSpellPicker(BuildContext context, {required int current}) {
  final data = GameData.instance;
  return showModalBottomSheet<int>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Summoner spell', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final id in data.classicSpells)
                  InkWell(
                    onTap: () => Navigator.of(context).pop(id),
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 64,
                      child: Column(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              // current spell gets a gold frame
                              border: Border.all(color: id == current ? const Color(0xFFC8AA6E) : Colors.transparent, width: 2),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: NetImage(data.spellIcon(id)),
                          ),
                          const SizedBox(height: 2),
                          Text(data.spellName(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
