import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lolremote/connection/connector_client.dart';
import 'package:lolremote/screens/champ_select_screen.dart';

/// Records commands instead of sending them.
class FakeClient extends ConnectorClient {
  final sent = <(String, Map<String, dynamic>)>[];

  @override
  Future<CmdResult> send(String action, [Map<String, dynamic> args = const {}]) async {
    sent.add((action, args));
    return const CmdResult(true);
  }
}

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

Map<String, dynamic> view({int hover = 0, List<Map<String, dynamic>> pickOrderSwaps = const []}) => {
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
        player(2, name: 'Mate#EUW'),
        player(3),
        player(4),
      ],
      'theirTeam': [for (var i = 5; i < 10; i++) player(i, champ: i == 5 ? 950 : 0)],
      'myAction': {'id': 3, 'type': 'pick', 'championId': hover},
      'pickOrderSwaps': pickOrderSwaps,
      'positionSwaps': [],
      'trades': [],
      'pickable': [1, 2, 103],
      'bannable': [1, 2, 103],
      'runes': {'currentId': null, 'pages': []},
    };

Future<FakeClient> pumpScreen(WidgetTester tester, Map<String, dynamic> v, {Size size = const Size(412, 915)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = FakeClient();
  client.state = {'champSelect': v};
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    home: ChampSelectScreen(client: client, view: v),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  return client;
}

// The countdown + spinner never settle, so pump fixed steps instead of pumpAndSettle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

// Dispose the screen so its ticker stops before the test ends.
Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  // Small and large phone sizes: any RenderFlex overflow fails the test.
  for (final size in const [Size(360, 640), Size(412, 915)]) {
    testWidgets('renders without overflow at $size', (tester) async {
      await pumpScreen(tester, view(pickOrderSwaps: [
        {'id': 1, 'cellId': 2, 'state': 'AVAILABLE'},
      ]), size: size);
      expect(find.text('PICK YOUR CHAMPION!'), findsOneWidget);
      expect(find.text('25'), findsOneWidget); // countdown
      expect(find.byIcon(Icons.swap_vert), findsOneWidget); // swap offer for cell 2
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  testWidgets('choose champion -> picker -> hover', (tester) async {
    final client = await pumpScreen(tester, view());
    await tester.tap(find.text('Choose champion'));
    await settle(tester);
    // Game data isn't loaded in tests, so names show as "#id". 103 is banned -> greyed, not tappable.
    await tester.tap(find.text('#103'));
    await settle(tester);
    expect(client.sent, isEmpty);
    await tester.tap(find.text('#2'));
    await settle(tester);
    expect(client.sent.single.$1, 'hover');
    expect(client.sent.single.$2, {'championId': 2});
    await unmount(tester);
  });

  testWidgets('hovered -> LOCK IN sends lock', (tester) async {
    final client = await pumpScreen(tester, view(hover: 2));
    await tester.tap(find.text('LOCK IN'));
    await tester.pump();
    expect(client.sent.single.$1, 'lock');
    await unmount(tester);
  });

  testWidgets('swap button requests a pick order swap', (tester) async {
    final client = await pumpScreen(tester, view(pickOrderSwaps: [
      {'id': 7, 'cellId': 2, 'state': 'AVAILABLE'},
    ]));
    await tester.tap(find.byIcon(Icons.swap_vert));
    await settle(tester);
    await tester.tap(find.text('Swap pick order'));
    await settle(tester);
    expect(client.sent.single.$1, 'swapRequest');
    expect(client.sent.single.$2, {'kind': 'pickOrderSwaps', 'offerId': 7});
    await unmount(tester);
  });

  testWidgets('incoming request shows a dialog, accept sends swapAccept', (tester) async {
    final client = await pumpScreen(tester, view(pickOrderSwaps: [
      {'id': 9, 'cellId': 2, 'state': 'RECEIVED'},
    ]));
    await settle(tester);
    expect(find.text('Mate#EUW wants to swap pick order with you.'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await settle(tester);
    expect(client.sent.single.$1, 'swapAccept');
    expect(client.sent.single.$2, {'kind': 'pickOrderSwaps', 'offerId': 9});
    await unmount(tester);
  });
}
