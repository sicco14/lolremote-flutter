import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lolremote/connection/connector_client.dart';
import 'package:lolremote/screens/champ_select_screen.dart';

Map<String, dynamic> player(int cell, {bool me = false, int champ = 0, String? name, String? acting}) => {
      'cellId': cell,
      'championId': champ,
      'pickIntent': 0,
      'position': ['top', 'jungle', 'middle', 'bottom', 'utility'][cell % 5],
      'spell1': 4,
      'spell2': 14,
      'name': name,
      'isMe': me,
      'acting': acting,
    };

Map<String, dynamic> view() => {
      'localCellId': 1,
      'phase': 'BAN_PICK',
      'timeLeftMs': 25000,
      'totalTimeMs': 30000,
      'isInfinite': false,
      'numBans': 10,
      'myBans': [103, 55, 64],
      'theirBans': [11],
      'myTeam': [
        player(0, champ: 80),
        player(1, me: true, name: 'averyveryverylongname#EUW1', acting: 'pick'),
        player(2),
        player(3),
        player(4),
      ],
      'theirTeam': [for (var i = 5; i < 10; i++) player(i, champ: i == 5 ? 950 : 0)],
      'myAction': {'id': 3, 'type': 'pick', 'championId': 0},
      'pickOrderSwaps': [
        {'id': 1, 'cellId': 2, 'state': 'AVAILABLE'},
      ],
      'positionSwaps': [],
      'trades': [],
    };

void main() {
  // Small and large phone sizes: any RenderFlex overflow fails the test.
  for (final size in const [Size(360, 640), Size(412, 915)]) {
    testWidgets('champ select renders without overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: ChampSelectScreen(client: ConnectorClient(), view: view()),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PICK YOUR CHAMPION!'), findsOneWidget);
      expect(find.text('25'), findsOneWidget); // countdown
      expect(find.byIcon(Icons.swap_vert), findsOneWidget); // swap offer for cell 2
      expect(tester.takeException(), isNull);

      // Dispose the screen so its ticker stops.
      await tester.pumpWidget(const SizedBox());
    });
  }
}
