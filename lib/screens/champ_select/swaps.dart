import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../connection/connector_client.dart';

/// Swap kinds as named in the champ select session.
const swapKinds = ['pickOrderSwaps', 'positionSwaps', 'trades'];

String swapLabel(String kind) => switch (kind) {
      'pickOrderSwaps' => 'Swap pick order',
      'positionSwaps' => 'Swap position',
      'trades' => 'Trade champions',
      _ => kind,
    };

String _swapVerb(String kind) => switch (kind) {
      'pickOrderSwaps' => 'swap pick order',
      'positionSwaps' => 'swap positions',
      'trades' => 'trade champions',
      _ => 'swap',
    };

/// An offer for one player: kind + offer id + state.
typedef SwapOffer = ({String kind, int id, String state});

/// Offers for [cellId] across all swap kinds.
List<SwapOffer> offersFor(Map view, int cellId) => [
      for (final kind in swapKinds)
        for (final o in (view[kind] as List? ?? const []).cast<Map>())
          if (o['cellId'] == cellId) (kind: kind, id: o['id'] as int, state: o['state'] as String? ?? ''),
    ];

/// Swap options for a teammate (request or cancel). Returns (action, offer) or null.
Future<(String, SwapOffer)?> showSwapOptions(BuildContext context, {required String playerLabel, required List<SwapOffer> offers}) {
  return showModalBottomSheet<(String, SwapOffer)>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(playerLabel, style: Theme.of(context).textTheme.titleMedium)),
          for (final o in offers)
            if (o.state == 'AVAILABLE')
              ListTile(
                leading: const Icon(Icons.swap_vert),
                title: Text(swapLabel(o.kind)),
                onTap: () => Navigator.of(context).pop(('swapRequest', o)),
              )
            else if (o.state == 'SENT')
              ListTile(
                leading: const Icon(Icons.hourglass_top),
                title: Text('${swapLabel(o.kind)} – waiting'),
                subtitle: const Text('Tap to cancel the request'),
                onTap: () => Navigator.of(context).pop(('swapCancel', o)),
              ),
        ],
      ),
    ),
  );
}

/// Incoming request from a teammate. Closes itself if the request disappears
/// (accepted/declined in the client, expired, or phase change).
class IncomingSwapDialog extends StatefulWidget {
  final ConnectorClient client;
  final SwapOffer offer;
  final String fromLabel;

  const IncomingSwapDialog({super.key, required this.client, required this.offer, required this.fromLabel});

  @override
  State<IncomingSwapDialog> createState() => _IncomingSwapDialogState();
}

class _IncomingSwapDialogState extends State<IncomingSwapDialog> {
  bool _closed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HapticFeedback.vibrate();
    widget.client.addListener(_check);
  }

  @override
  void dispose() {
    widget.client.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final view = widget.client.state?['champSelect'] as Map?;
    final still = view != null &&
        (view[widget.offer.kind] as List? ?? const [])
            .cast<Map>()
            .any((o) => o['id'] == widget.offer.id && o['state'] == 'RECEIVED');
    if (!still) _close();
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  Future<void> _answer(bool accept) async {
    setState(() => _busy = true);
    final r = await widget.client.send(accept ? 'swapAccept' : 'swapDecline', {'kind': widget.offer.kind, 'offerId': widget.offer.id});
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'Failed')));
      return;
    }
    _close();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(swapLabel(widget.offer.kind)),
      content: Text('${widget.fromLabel} wants to ${_swapVerb(widget.offer.kind)} with you.'),
      actions: [
        TextButton(onPressed: _busy ? null : () => _answer(false), child: const Text('Decline')),
        FilledButton(onPressed: _busy ? null : () => _answer(true), child: const Text('Accept')),
      ],
    );
  }
}
