/// Human-readable label for an LCU gameflow phase, worded like the client's friend list.
/// Keep in sync with the connector's gameflow_phase.dart.
String gameflowLabel(String phase) => switch (phase) {
      'None' => 'Online',
      'Lobby' => 'In Lobby',
      'Matchmaking' => 'In Queue',
      'CheckedIntoTournament' => 'Checked In (Clash)',
      'ReadyCheck' => 'Match Found',
      'ChampSelect' => 'In Champ Select',
      'GameStart' => 'Loading Game',
      'FailedToLaunch' => 'Game Failed to Launch',
      'InProgress' => 'In Game',
      'Reconnect' => 'Reconnect Needed',
      'WaitingForStats' || 'PreEndOfGame' || 'EndOfGame' => 'Post Game',
      'TerminatedInError' => 'Error',
      _ => phase,
    };

/// LCU position -> label shown in champ select.
String positionLabel(String position) => switch (position.toLowerCase()) {
      'top' => 'TOP',
      'jungle' => 'JUNGLE',
      'middle' => 'MID',
      'bottom' => 'BOT',
      'utility' => 'SUPPORT',
      _ => '',
    };

/// Queues offered in the lobby picker (queue id -> name).
const pickableQueues = <int, String>{
  420: 'Ranked Solo/Duo',
  440: 'Ranked Flex',
  400: 'Normal Draft',
  480: 'Swiftplay',
  450: 'ARAM',
};

String queueName(int? id) => pickableQueues[id] ?? (id == null ? 'Lobby' : 'Queue $id');

/// Profile icon image from CommunityDragon (the phone can't reach the client's own assets).
String profileIconUrl(int id) =>
    'https://raw.communitydragon.org/latest/plugins/rcp-be-lol-game-data/global/default/v1/profile-icons/$id.jpg';

/// 75.4 -> "1:15"
String formatSeconds(num? s) {
  final total = (s ?? 0).round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
}
