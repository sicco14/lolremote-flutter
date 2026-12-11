import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connection/connector_client.dart';
import '../connection/discovery.dart';

/// Shown while not paired: finds PCs on the Wi-Fi and pairs with a 4-digit code.
class ConnectScreen extends StatefulWidget {
  final ConnectorClient client;

  const ConnectScreen({super.key, required this.client});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  List<FoundConnector> _found = [];
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    List<FoundConnector> found = [];
    try {
      found = await discoverConnectors();
    } catch (_) {}
    // Emulator can't see LAN broadcasts, but reaches the host PC at 10.0.2.2.
    if (await _isEmulator()) {
      found.add(const FoundConnector(id: 'emulator-host', name: 'This PC (emulator)', host: '10.0.2.2', port: defaultWsPort));
    }
    if (!mounted) return;
    setState(() {
      _found = found;
      _scanning = false;
    });
  }

  static Future<bool> _isEmulator() async {
    try {
      return !(await DeviceInfoPlugin().androidInfo).isPhysicalDevice;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pairWith(String host, int port, String title) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _CodeDialog(title: title),
    );
    if (code == null || !mounted) return;
    final error = await widget.client.pair(host, port, code);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _manualEntry() async {
    final host = await showDialog<String>(context: context, builder: (_) => const _IpDialog());
    if (host != null && mounted) await _pairWith(host, defaultWsPort, host);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notice = widget.client.notice;
    return Scaffold(
      appBar: AppBar(title: const Text('lolremote')),
      body: RefreshIndicator(
        onRefresh: _scan,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (notice != null)
              Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(padding: const EdgeInsets.all(12), child: Text(notice)),
              ),
            Text('Connect to your PC', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              'Start the lolremote connector on your PC and click "Pair phone". '
              'Your phone must be on the same Wi-Fi.',
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Text('PCs on this network', style: theme.textTheme.titleSmall),
                const Spacer(),
                if (_scanning)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  IconButton(onPressed: _scan, icon: const Icon(Icons.refresh), tooltip: 'Search again'),
              ],
            ),
            if (_found.isEmpty && !_scanning)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No PC found yet.'),
              ),
            for (final f in _found)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.computer),
                  title: Text(f.name),
                  subtitle: Text(f.host),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pairWith(f.host, f.port, f.name),
                ),
              ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _manualEntry,
              icon: const Icon(Icons.edit),
              label: const Text('Enter IP address manually'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the 4-digit code shown on the PC.
class _CodeDialog extends StatefulWidget {
  final String title;

  const _CodeDialog({required this.title});

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _ctrl.text.replaceAll(' ', '');
    if (code.length == 4) Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pair with ${widget.title}'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 28, letterSpacing: 8),
        decoration: const InputDecoration(hintText: '0000', helperText: 'Code shown on your PC'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Pair')),
      ],
    );
  }
}

/// Manual IP entry when discovery doesn't work (e.g. router blocks broadcasts).
class _IpDialog extends StatefulWidget {
  const _IpDialog();

  @override
  State<_IpDialog> createState() => _IpDialogState();
}

class _IpDialogState extends State<_IpDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('PC IP address'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(hintText: '192.168.0.10', helperText: 'Shown in the pairing window on your PC'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final ip = _ctrl.text.trim();
            if (ip.isNotEmpty) Navigator.of(context).pop(ip);
          },
          child: const Text('Next'),
        ),
      ],
    );
  }
}
