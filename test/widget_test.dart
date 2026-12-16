import 'package:flutter_test/flutter_test.dart';
import 'package:paday_kontak/logic.dart';
import 'package:paday_kontak/main.dart';

Contact c(int id, String name, List<String> numbers) =>
    Contact(id: id, name: name, numbers: numbers);

void main() {
  test('format nomor disamakan', () {
    for (final raw in ['0812-3456-7890', '+62 812 3456 7890', '6281234567890']) {
      expect(normalize(raw), '6281234567890');
    }
  });

  test('status WhatsApp', () {
    final wa = {'6281234567890'};
    expect(statusOf(c(1, 'A', ['081234567890']), wa), WaStatus.adaWa);
    expect(statusOf(c(2, 'B', ['089999999999']), wa), WaStatus.tanpaWa);
    expect(statusOf(c(3, 'PLN', ['123']), wa), WaStatus.belumPasti);
    expect(statusOf(c(4, 'Kantor', ['021-5551234']), wa), WaStatus.belumPasti);
    expect(statusOf(c(5, 'C', ['089999999999']), {}), WaStatus.belumPasti);
  });

  test('nomor ganda ditemukan', () {
    final groups = findDuplicates([
      c(1, 'Budi', ['081234567890']),
      c(2, 'Budi', ['+6281234567890']),
      c(3, 'Ani', ['089999999999']),
    ]);
    expect(groups.length, 1);
    expect(groups.single.sameName, isTrue);
  });

  testWidgets('layar awal tampil', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Pindai kontak'), findsOneWidget);
  });
}
