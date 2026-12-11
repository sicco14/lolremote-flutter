import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connection/connector_client.dart';
import '../lol/labels.dart';
import 'champ_select_screen.dart';

/// Main screen once paired: summoner, queue controls, match found.
class HomeScreen extends StatefulWidget {
  final ConnectorClient client;

  const HomeScreen({super.key, required this.client});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _lastPhase;
  bool _busy = false; // a command is running: disable buttons

  ConnectorClient get client => widget.client;

  @override
  void initState() {
    super.initState();
    client.addListener(_onClientChanged);
  }

  @override
  void dispose() {
    client.removeListener(_onClientChanged);
    super.dispose();
  }

  // Buzz once when a match is found.
  void _onClientChanged() {
    final phase = client.state?['phase'] as String?;
    if (phase == 'ReadyCheck' && _lastPhase != 'ReadyCheck') _buzz();
    _lastPhase = phase;
  }

  Future<void> _buzz() async {
    for (var i = 0; i < 3; i++) {
      await HapticFeedback.vibrate();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  Future<void> _run(String action, [Map<String, dynamic> args = const {}]) async {
    setState(() => _busy = true);
    final r = await client.send(action, args);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'Failed')));
    }
  }

  Future<void> _confirmUnpair() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Unpair this PC?'),
        content: const Text('You will need a new pairing code to connect again.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Unpair')),
        ],
      ),
    );
    if (ok == true) await client.unpair();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) {
        final online = client.link == LinkStatus.online;
        // Champ select takes over the whole screen.
        final cs = client.state?['champSelect'] as Map<String, dynamic>?;
        if (online && client.state?['phase'] == 'ChampSelect' && cs != null) {
          return ChampSelectScreen(client: client, view: cs);
        }
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Icon(Icons.circle, size: 10, color: online ? Colors.green : Colors.orange),
                const SizedBox(width: 8),
                Expanded(child: Text(client.saved?.name ?? 'PC', overflow: TextOverflow.ellipsis)),
              ],
            ),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) => v == 'unpair' ? _confirmUnpair() : null,
                itemBuilder: (_) => const [PopupMenuItem(value: 'unpair', child: Text('Unpair PC'))],
              ),
            ],
          ),
          body: _body(),
        );
      },
    );
  }

  Widget _body() {
    final s = client.state;
    if (client.link != LinkStatus.online || s == null) {
      return const _Centered(
        icon: Icons.wifi_find,
        text: 'Connecting to your PC …\nMake sure the connector is running and you are on the same Wi-Fi.',
        spinner: true,
      );
    }
    if (s['clientConnected'] != true) {
      return const _Centered(icon: Icons.videogame_asset_off, text: 'League of Legends is not running on your PC.');
    }
    final phase = s['phase'] as String? ?? 'None';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SummonerCard(summoner: s['summoner'] as Map?, phase: phase),
        const SizedBox(height: 16),
        _phasePanel(phase, s),
      ],
    );
  }

  Widget _phasePanel(String phase, Map<String, dynamic> s) {
    final lobby = s['lobby'] as Map?;
    final search = s['search'] as Map?;
    final ready = s['readyCheck'] as Map?;

    if (phase == 'ReadyCheck' && ready != null) {
      return _ReadyCheckPanel(ready: ready, busy: _busy, onAccept: () => _run('accept'), onDecline: () => _run('decline'));
    }
    if (phase == 'Matchmaking' || search?['state'] == 'Searching') {
      return _QueuePanel(
        queue: queueName(lobby?['queueId'] as int?),
        search: search,
        busy: _busy,
        onCancel: () => _run('cancelQueue'),
      );
    }
    if (phase == 'Lobby' && lobby != null) {
      return _LobbyPanel(
        lobby: lobby,
        busy: _busy,
        onStart: () => _run('startQueue'),
        onLeave: () => _run('leaveLobby'),
        onChangeQueue: (q) => _run('createLobby', {'queueId': q}),
      );
    }
    if (phase == 'None') {
      return _QueuePicker(busy: _busy, onPick: (q) => _run('createLobby', {'queueId': q}));
    }
    if (phase == 'ChampSelect') {
      return const _InfoCard(icon: Icons.groups, text: 'Champ select on the phone is coming next.');
    }
    return _InfoCard(icon: Icons.sports_esports, text: gameflowLabel(phase));
  }
}

class _SummonerCard extends StatelessWidget {
  final Map? summoner;
  final String phase;

  const _SummonerCard({required this.summoner, required this.phase});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = summoner;
    if (s == null) return const _InfoCard(icon: Icons.person, text: 'Waiting for login …');
    final details = [
      'Level ${s['level']}',
      ?s['region'] as String?,
      (s['rank'] as String?) ?? 'Unranked',
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                profileIconUrl(s['profileIconId'] as int? ?? 0),
                width: 56,
                height: 56,
                errorBuilder: (_, _, _) => Container(width: 56, height: 56, color: Colors.white10, child: const Icon(Icons.person)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s['riotId'] as String? ?? '', style: theme.textTheme.titleMedium),
                  Text(details, style: theme.textTheme.bodySmall),
                  Text(gameflowLabel(phase), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// No lobby yet: pick a queue to open one.
class _QueuePicker extends StatelessWidget {
  final bool busy;
  final void Function(int queueId) onPick;

  const _QueuePicker({required this.busy, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Play', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final e in pickableQueues.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: busy ? null : () => onPick(e.key),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              child: Text(e.value),
            ),
          ),
      ],
    );
  }
}

class _LobbyPanel extends StatelessWidget {
  final Map lobby;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onLeave;
  final void Function(int queueId) onChangeQueue;

  const _LobbyPanel({
    required this.lobby,
    required this.busy,
    required this.onStart,
    required this.onLeave,
    required this.onChangeQueue,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final queueId = lobby['queueId'] as int?;
    final isLeader = lobby['isLeader'] == true;
    final canStart = lobby['canStart'] == true;
    final members = lobby['members'] as int? ?? 1;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(queueName(queueId), style: theme.textTheme.titleLarge),
            Text('$members player${members == 1 ? '' : 's'} in lobby', style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy || !isLeader || !canStart ? null : onStart,
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
              child: const Text('FIND MATCH', style: TextStyle(fontSize: 18, letterSpacing: 1)),
            ),
            if (!isLeader)
              const Padding(padding: EdgeInsets.only(top: 8), child: Text('Only the party leader can start the queue.'))
            else if (!canStart)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Queue can\'t start yet (e.g. pick your positions in the client).'),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(onPressed: busy ? null : onLeave, child: const Text('Leave lobby')),
                const Spacer(),
                if (isLeader)
                  PopupMenuButton<int>(
                    enabled: !busy,
                    onSelected: onChangeQueue,
                    itemBuilder: (_) => [
                      for (final e in pickableQueues.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    child: const Padding(padding: EdgeInsets.all(8), child: Text('Change mode')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QueuePanel extends StatelessWidget {
  final String queue;
  final Map? search;
  final bool busy;
  final VoidCallback onCancel;

  const _QueuePanel({required this.queue, required this.search, required this.busy, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text('In Queue', style: theme.textTheme.titleMedium),
            Text(queue, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            Text(formatSeconds(search?['timeInQueue'] as num?), style: theme.textTheme.displayMedium),
            Text('Estimated ${formatSeconds(search?['estimatedQueueTime'] as num?)}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: busy ? null : onCancel, child: const Text('Cancel queue')),
          ],
        ),
      ),
    );
  }
}

class _ReadyCheckPanel extends StatelessWidget {
  final Map ready;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const _ReadyCheckPanel({required this.ready, required this.busy, required this.onAccept, required this.onDecline});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final response = ready['playerResponse'] as String?; // None | Accepted | Declined
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('MATCH FOUND', textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
            const SizedBox(height: 24),
            if (response == 'Accepted')
              const Text('Accepted – waiting for other players …', textAlign: TextAlign.center)
            else if (response == 'Declined')
              const Text('Declined', textAlign: TextAlign.center)
            else ...[
              FilledButton(
                onPressed: busy ? null : onAccept,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green,
                  padding: const EdgeInsets.symmetric(vertical: 22),
                ),
                child: const Text('ACCEPT', style: TextStyle(fontSize: 22, letterSpacing: 2)),
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: busy ? null : onDecline, child: const Text('Decline')),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoCard({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(leading: Icon(icon), title: Text(text)),
    );
  }
}

class _Centered extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool spinner;

  const _Centered({required this.icon, required this.text, this.spinner = false});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (spinner) ...[const SizedBox(height: 24), const CircularProgressIndicator()],
          ],
        ),
      ),
    );
  }
}
