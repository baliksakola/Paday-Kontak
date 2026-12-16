import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'logic.dart';

const _channel = MethodChannel('paday/contacts');

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PaDay Kontak',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Contact> contacts = [];
  Set<String> waNumbers = {};
  final selected = <int>{};
  bool busy = false;
  bool scanned = false;
  bool backedUp = false;

  List<Contact> _withStatus(WaStatus s) =>
      contacts.where((c) => statusOf(c, waNumbers) == s).toList();

  void _say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } on PlatformException catch (e) {
      if (mounted) _say(e.message ?? e.code);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _load() async {
    final data = await _channel.invokeMapMethod<String, dynamic>('scan');
    contacts = [
      for (final m in data!['contacts'] as List)
        Contact(
          id: m['id'] as int,
          name: m['name'] as String,
          numbers: List<String>.from(m['numbers'] as List),
        ),
    ];
    waNumbers = {
      for (final n in data['whatsapp'] as List) normalize('+$n'),
    };
    selected.clear();
    scanned = true;
  }

  Future<void> _backup() => _run(() async {
        final ok = await _channel.invokeMethod<bool>('backup') ?? false;
        if (ok) {
          backedUp = true;
          if (mounted) _say('Cadangan tersimpan.');
        }
      });

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Lanjut'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _delete() async {
    final ids = selected.toList();
    final ok = await _confirm(
      'Hapus ${ids.length} kontak?',
      'Kontak juga bisa terhapus dari akun Google yang tersinkron.',
    );
    if (!ok) return;
    await _run(() async {
      final n = await _channel.invokeMethod<int>('delete', {'ids': ids});
      await _load();
      if (mounted) _say('$n kontak dihapus.');
    });
  }

  Future<void> _merge(DuplicateGroup g) async {
    final ok = await _confirm(
      'Gabung kontak?',
      g.contacts.map((c) => c.name).join('\n'),
    );
    if (!ok) return;
    await _run(() async {
      await _channel.invokeMethod('merge', {
        'ids': [for (final c in g.contacts) c.id],
      });
      await _load();
    });
  }

  Widget _list(List<Contact> items, {bool selectable = false}) {
    if (items.isEmpty) return const Center(child: Text('Tidak ada.'));
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final c = items[i];
        final title = Text(c.name);
        final subtitle = Text(c.numbers.join(', '));
        if (!selectable) return ListTile(title: title, subtitle: subtitle);
        return CheckboxListTile(
          title: title,
          subtitle: subtitle,
          value: selected.contains(c.id),
          onChanged: (v) => setState(
              () => v == true ? selected.add(c.id) : selected.remove(c.id)),
        );
      },
    );
  }

  Widget _noWaTab() {
    final items = _withStatus(WaStatus.tanpaWa);
    return Column(
      children: [
        if (waNumbers.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Data WhatsApp tidak terbaca. Buka WhatsApp, izinkan '
                'akses kontak, segarkan daftar kontaknya, lalu pindai lagi.'),
          ),
        if (items.isNotEmpty)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              TextButton(
                onPressed: () =>
                    setState(() => selected.addAll(items.map((c) => c.id))),
                child: const Text('Pilih semua'),
              ),
              TextButton(
                onPressed: () => setState(selected.clear),
                child: const Text('Batal pilih'),
              ),
            ],
          ),
        Expanded(child: _list(items, selectable: true)),
        if (selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: busy ? null : (backedUp ? _delete : _backup),
              child: Text(backedUp
                  ? 'Hapus ${selected.length} kontak'
                  : 'Cadangkan dulu sebelum menghapus'),
            ),
          ),
      ],
    );
  }

  Widget _duplicateTab() {
    final groups = findDuplicates(contacts);
    if (groups.isEmpty) return const Center(child: Text('Tidak ada.'));
    return ListView(
      children: [
        for (final g in groups)
          ListTile(
            title: Text(g.contacts.map((c) => c.name).join(' + ')),
            subtitle: Text(g.sameName
                ? '+${g.number}'
                : '+${g.number} (nama berbeda, periksa dulu)'),
            trailing: TextButton(
              onPressed: busy ? null : () => _merge(g),
              child: const Text('Gabung'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('PaDay Kontak'),
          actions: [
            IconButton(
              tooltip: 'Cadangkan',
              onPressed: busy || !scanned ? null : _backup,
              icon: const Icon(Icons.save_alt),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Tanpa WA (${_withStatus(WaStatus.tanpaWa).length})'),
              Tab(text: 'Ganda (${findDuplicates(contacts).length})'),
              Tab(
                  text:
                      'Belum pasti (${_withStatus(WaStatus.belumPasti).length})'),
              Tab(text: 'Ada WA (${_withStatus(WaStatus.adaWa).length})'),
            ],
          ),
        ),
        body: busy
            ? const Center(child: CircularProgressIndicator())
            : !scanned
                ? Center(
                    child: FilledButton.icon(
                      onPressed: () => _run(_load),
                      icon: const Icon(Icons.search),
                      label: const Text('Pindai kontak'),
                    ),
                  )
                : TabBarView(
                    children: [
                      _noWaTab(),
                      _duplicateTab(),
                      _list(_withStatus(WaStatus.belumPasti)),
                      _list(_withStatus(WaStatus.adaWa)),
                    ],
                  ),
      ),
    );
  }
}
