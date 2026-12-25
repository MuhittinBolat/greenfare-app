import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:greenfare/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> msg(String id, {String type = 'offer', double fare = 12, String source = 'text'}) => {
  'type': type, 'id': id, 'ts': DateTime(2026, 12, 25, 10).millisecondsSinceEpoch, 'platform': 'uber', 'kind': 'ride', 'currency': r'$', 'fare': fare, 'tip': 0, 'pickupMin': 4, 'pickupDist': 1.2, 'totalMin': 20, 'totalDist': 8.1,
  'unit': 'mi', 'multiStop': false, 'pickup': 'A St, Town', 'drop': 'B St, Town', 'cost': 2.1, 'net': 9.9, 'netHour': 29.7, 'netDist': 1.22, 'grossHour': 36, 'grossDist': 1.48, 'verdict': 'good', 'reasons': ['prefer:Town'], 'profile': 'Balanced', 'source': source,
};

void main() {
  sqfliteFfiInit();
  late Store s;
  setUp(() async => s = await Store.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath));
  tearDown(() => s.db.close());
  String box(List<Map> l) => l.map(jsonEncode).join('\n');

  test('kutu iki kez gelse de kayıt çoğalmaz; güncelleme ve kabul işlenir', () async {
    final t = box([msg('a'), {'type': 'accepted', 'id': 'a'}, {'type': 'shot', 'id': 'a', 'path': '/x/a.jpg'}]);
    expect((await s.importInbox(t)).added, 1);
    expect((await s.importInbox(t)).added, 0);
    await s.importInbox(box([msg('a', type: 'update', fare: 15)]));
    final o = (await s.offers()).single;
    expect(o.fare, 15); expect(o.status, 'auto'); expect(o.shot, '/x/a.jpg'); expect(o.drop, 'B St, Town'); expect(o.reasons, ['prefer:Town']);
  });

  test('sürücünün düzeltmesi otomatik algıya yenilmez', () async {
    await s.importInbox(box([msg('a')]));
    await s.setStatus('a', 'skipped');
    await s.importInbox(box([{'type': 'accepted', 'id': 'a'}]));
    expect((await s.offers()).single.taken, false);
  });

  test('yarım satır ve deneme geçmişe yazılmaz', () async {
    final r = await s.importInbox('${jsonEncode(msg('p', source: 'practice'))}\n{"type":"accepted","id":"p"}\n{"type":"off');
    expect(r.practice!['id'], 'p'); expect(await s.offers(), isEmpty);
  });

  test('vardiya: kısa deneme atılır, gerçek vardiya kaydedilir', () async {
    final t0 = DateTime(2026, 12, 25, 8).millisecondsSinceEpoch;
    await s.importInbox(box([{'type': 'shift', 'id': 'x', 'start': t0, 'end': t0 + 8000, 'meters': 0}, {'type': 'shift', 'id': 'y', 'start': t0, 'end': t0 + 7200000, 'meters': 52000.5}]));
    final l = await s.shifts();
    expect(l.single.id, 'y'); expect(l.single.meters, 52000.5);
  });

  test('sınırı aşan vardiya iki dönemde de gelir; o günkü masraf saklanır', () async {
    final t0 = DateTime(2026, 12, 25, 1);
    await s.importInbox(box([{'type': 'shift', 'id': 'y', 'start': t0.millisecondsSinceEpoch, 'end': t0.add(const Duration(hours: 6)).millisecondsSinceEpoch, 'meters': 9000}]), cost: .0002);
    final cut = DateTime(2026, 12, 25, 4);
    expect((await s.shifts(from: DateTime(2026, 12, 24, 4), to: cut)).single.cost, .0002);
    expect((await s.shifts(from: cut, to: DateTime(2026, 12, 26, 4))).length, 1);
    expect(await s.shifts(from: DateTime(2026, 12, 26, 4)), isEmpty);
  });

  test('bozuk kayıt kutunun gerisini durdurmaz', () async {
    expect((await s.importInbox(box([{'type': 'offer', 'id': 'x'}, {'type': 'shift', 'id': 'z'}, msg('a')]))).added, 1);
  });

  test('eski sürümün veritabanı açılır', () async {
    final path = '${Directory.systemTemp.createTempSync('gf').path}/old.db';
    final old = await databaseFactoryFfiNoIsolate.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
      await db.execute('CREATE TABLE shifts(id TEXT PRIMARY KEY, start INTEGER NOT NULL, end INTEGER, meters REAL NOT NULL DEFAULT 0)');
      await db.execute('''CREATE TABLE offers(id TEXT PRIMARY KEY, ts INTEGER NOT NULL, platform TEXT NOT NULL, product TEXT, kind TEXT, currency TEXT NOT NULL,
        fare REAL NOT NULL, tip REAL, pickupMin REAL, pickupDist REAL, tripMin REAL, tripDist REAL, totalMin REAL, totalDist REAL, unit TEXT NOT NULL, rating REAL,
        multiStop INTEGER, pickup TEXT, dropoff TEXT, cost REAL, net REAL, grossHour REAL, grossDist REAL, netHour REAL, netDist REAL, verdict TEXT NOT NULL,
        reasons TEXT, profile TEXT, source TEXT, status TEXT NOT NULL DEFAULT 'seen', earned REAL, shot TEXT)''');
    }));
    await old.insert('shifts', {'id': 'a', 'start': 1000, 'end': 5000, 'meters': 7});
    await old.close();
    final n = await Store.open(databaseFactoryFfiNoIsolate, path);
    expect((await n.shifts()).single.cost, null); expect((await n.shifts()).single.meters, 7);
    await n.importInbox(box([{...msg('b'), 'text': r'$20 • 10 min'}])); expect((await n.offers()).single.row['text'], r'$20 • 10 min');
    await n.db.close();
    File(path).parent.deleteSync(recursive: true);
  });

  test('temizlik alınan işi silmez', () async {
    await s.importInbox(box([msg('a'), msg('b')]));
    await s.setStatus('a', 'accepted');
    await s.purge(30, DateTime(2027, 6));
    expect((await s.offers()).map((o) => o.id), ['a']);
  });

  test('yedek geri yüklenince kayıtlar aynı kalır', () async {
    await s.importInbox(box([msg('a')])); await s.setEarned('a', 18.5);
    final dump = jsonDecode(jsonEncode(await s.dump()));
    final n = await Store.open(databaseFactoryFfiNoIsolate, 'file:other?mode=memory');
    (dump['offers'] as List).first['bilinmeyen'] = 1; // Yeni sürümün yedeği eski sürümde de açılır
    expect(await n.restore(dump), 1);
    expect((await n.offers()).single.income, 18.5);
    // Eski yedek yeniden yüklenirse telefondaki yeni düzeltme kalır.
    await n.setEarned('a', 30);
    expect(await n.restore(dump), 0); expect((await n.offers()).single.income, 30);
    await n.db.close();
  });
}
