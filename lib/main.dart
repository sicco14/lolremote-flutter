import 'package:flutter/material.dart';

import 'connection/connector_client.dart';
import 'lol/game_data.dart';
import 'screens/connect_screen.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = ConnectorClient();
  await client.init(); // loads the paired PC, starts connecting
  GameData.instance.load(); // champion names/icons, in the background
  runApp(LolRemoteApp(client: client));
}

class LolRemoteApp extends StatelessWidget {
  final ConnectorClient client;

  const LolRemoteApp({super.key, required this.client});

  // Same palette as the connector: League-ish gold on dark blue.
  static const gold = Color(0xFFC8AA6E);
  static const background = Color(0xFF0A1428);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'lolremote',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark, surface: background),
        scaffoldBackgroundColor: background,
      ),
      // Paired -> home, otherwise connect screen. Switches automatically on pair/unpair.
      home: ListenableBuilder(
        listenable: client,
        builder: (context, _) =>
            client.saved == null ? ConnectScreen(client: client) : HomeScreen(client: client),
      ),
    );
  }
}
