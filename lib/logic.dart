/// Logika murni (tanpa Android) supaya bisa diuji.

class Contact {
  Contact({required this.id, required this.name, required this.numbers});
  final int id;
  final String name;
  final List<String> numbers;
}

enum WaStatus { adaWa, tanpaWa, belumPasti }

/// "0812-345", "+62 812 345", "62812345" -> "62812345".
String normalize(String raw) {
  final trimmed = raw.trim();
  // Kode USSD seperti *123# bukan nomor telepon.
  if (trimmed.contains('*') || trimmed.contains('#')) return trimmed;
  var d = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  if (trimmed.startsWith('+')) return d;
  if (d.startsWith('00')) return d.substring(2);
  if (d.startsWith('0')) return '62${d.substring(1)}';
  if (d.startsWith('8') && d.length >= 9) return '62$d';
  return d;
}

/// Nomor pendek, USSD, dan telepon rumah Indonesia tidak bisa dipastikan.
bool canBeChecked(String n) {
  if (!RegExp(r'^[0-9]{10,15}$').hasMatch(n)) return false;
  if (n.startsWith('62')) return n.startsWith('628');
  return true;
}

WaStatus statusOf(Contact c, Set<String> waNumbers) {
  // Daftar WhatsApp kosong berarti belum tersinkron: jangan menuduh.
  if (waNumbers.isEmpty || c.numbers.isEmpty) return WaStatus.belumPasti;
  final numbers = c.numbers.map(normalize).toList();
  if (numbers.any(waNumbers.contains)) return WaStatus.adaWa;
  return numbers.every(canBeChecked) ? WaStatus.tanpaWa : WaStatus.belumPasti;
}

class DuplicateGroup {
  DuplicateGroup(this.number, this.contacts);
  final String number;
  final List<Contact> contacts;

  bool get sameName =>
      contacts.map((c) => c.name.trim().toLowerCase()).toSet().length == 1;
}

/// Kontak berbeda yang memakai nomor yang sama.
List<DuplicateGroup> findDuplicates(List<Contact> contacts) {
  final byNumber = <String, Map<int, Contact>>{};
  for (final c in contacts) {
    for (final raw in c.numbers) {
      final n = normalize(raw);
      if (n.isEmpty) continue;
      byNumber.putIfAbsent(n, () => {})[c.id] = c;
    }
  }
  final seen = <String>{};
  final result = <DuplicateGroup>[];
  byNumber.forEach((number, map) {
    if (map.length < 2) return;
    final key = (map.keys.toList()..sort()).join(',');
    if (seen.add(key)) {
      result.add(DuplicateGroup(number, map.values.toList()));
    }
  });
  return result;
}
