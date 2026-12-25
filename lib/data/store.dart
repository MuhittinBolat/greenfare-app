import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'models.dart';

/// Telefondaki veritabanı. Sunucu yoktur.
class Store {
  final Database db;
  Store(this.db);

  static const offerColumns = [
    'id', 'ts', 'platform', 'product', 'kind', 'currency', 'fare', 'tip', 'pickupMin', 'pickupDist', 'tripMin', 'tripDist', 'totalMin', 'totalDist', 'unit', 'rating',
    'multiStop', 'pickup', 'dropoff', 'cost', 'net', 'grossHour', 'grossDist', 'netHour', 'netDist', 'verdict', 'reasons', 'profile', 'source', 'text',
  ];

  static Future<Store> open([DatabaseFactory? factory, String? path]) async {
    final f = factory ?? databaseFactory;
    final db = await f.openDatabase(
      path ?? p.join(await getDatabasesPath(), 'greenfare.db'),
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE offers(id TEXT PRIMARY KEY, ts INTEGER NOT NULL, platform TEXT NOT NULL, product TEXT, kind TEXT, currency TEXT NOT NULL,
            fare REAL NOT NULL, tip REAL, pickupMin REAL, pickupDist REAL, tripMin REAL, tripDist REAL, totalMin REAL, totalDist REAL, unit TEXT NOT NULL, rating REAL,
            multiStop INTEGER, pickup TEXT, dropoff TEXT, cost REAL, net REAL, grossHour REAL, grossDist REAL, netHour REAL, netDist REAL, verdict TEXT NOT NULL,
            reasons TEXT, profile TEXT, source TEXT, status TEXT NOT NULL DEFAULT 'seen', earned REAL, shot TEXT, text TEXT)''');
          await db.execute('CREATE INDEX offers_ts ON offers(ts)');
          await db.execute('CREATE TABLE shifts(id TEXT PRIMARY KEY, start INTEGER NOT NULL, end INTEGER, meters REAL NOT NULL DEFAULT 0, cost REAL)');
          await db.execute('CREATE TABLE entries(id TEXT PRIMARY KEY, kind TEXT NOT NULL, category TEXT NOT NULL, ts INTEGER NOT NULL, amount REAL NOT NULL, note TEXT)');
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) await db.execute('ALTER TABLE shifts ADD COLUMN cost REAL');
          if (from < 3) await db.execute('ALTER TABLE offers ADD COLUMN text TEXT');
        },
      ),
    );
    return Store(db);
  }

  static Map<String, dynamic> _offerRow(Map m) => {
    for (final c in offerColumns)
      c: switch (c) {
        'dropoff' => m['drop'],
        'multiStop' => m['multiStop'] == true ? 1 : 0,
        'reasons' => jsonEncode(m['reasons'] ?? []),
        _ => m[c],
      },
  };

  /// Yerel tarafın biriktirdiği kayıtları işler. Aynı kutu iki kez gelse de sonuç değişmez. Deneme teklifleri geçmişe yazılmaz; döndürülür.
  /// `cost`: bugünkü araç masrafı, metre başına; biten vardiyayla birlikte saklanır.
  Future<({int added, Map? practice})> importInbox(String text, {double? cost}) async {
    var added = 0;
    Map? practice;
    final trials = <String>{};
    await db.transaction((t) async {
      for (final line in const LineSplitter().convert(text)) {
        if (line.trim().isEmpty) continue;
        Map m;
        try { m = jsonDecode(line) as Map; } catch (_) { continue; } // Yazılırken yarım kalmış satır
        if (m['source'] == 'practice') { practice = m; trials.add('${m['id']}'); continue; }
        if (trials.contains(m['id'])) continue;
        // Bozuk tek kayıt bütün kutuyu durdurmasın.
        try {
          switch (m['type']) {
            case 'offer':
              final n = await t.insert('offers', _offerRow(m), conflictAlgorithm: ConflictAlgorithm.ignore);
              if (n > 0) added++;
            case 'update':
              final row = _offerRow(m)..remove('id')..remove('ts');
              await t.update('offers', row, where: 'id = ?', whereArgs: [m['id']]);
            case 'accepted':
              await t.update('offers', {'status': 'auto'}, where: "id = ? AND status = 'seen'", whereArgs: [m['id']]);
            case 'shot':
              await t.update('offers', {'shot': m['path']}, where: 'id = ?', whereArgs: [m['id']]);
            case 'shift':
              // Bir dakikadan kısa, yol gidilmemiş vardiya deneme ya da yanlış basıştır.
              if ((m['end'] ?? 0) - m['start'] < 60000 && (m['meters'] ?? 0) < 100) continue;
              await t.insert('shifts', {'id': m['id'], 'start': m['start'], 'end': m['end'], 'meters': m['meters'] ?? 0, 'cost': cost}, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        } catch (_) {}
      }
    });
    return (added: added, practice: practice);
  }

  Future<List<Offer>> offers({DateTime? from, DateTime? to, int? limit}) async {
    final where = [if (from != null) 'ts >= ${from.millisecondsSinceEpoch}', if (to != null) 'ts < ${to.millisecondsSinceEpoch}'].join(' AND ');
    return (await db.query('offers', where: where.isEmpty ? null : where, orderBy: 'ts DESC', limit: limit)).map(Offer.new).toList();
  }

  /// Geçmişte teklifi olan uygulamalar; süzgeçteki düğmeler dönem değişince kaybolmasın diye bütün kayıtlardan çıkarılır.
  Future<List<String>> platforms() async => [for (final r in await db.rawQuery('SELECT platform FROM offers GROUP BY platform ORDER BY COUNT(*) DESC, platform')) '${r['platform']}'];

  /// Döneme bir ucundan giren vardiyalar da gelir; totals yalnız dönemin içindeki payı sayar.
  Future<List<Shift>> shifts({DateTime? from, DateTime? to}) async {
    final where = [if (from != null) '(end IS NULL OR end > ${from.millisecondsSinceEpoch})', if (to != null) 'start < ${to.millisecondsSinceEpoch}'].join(' AND ');
    return (await db.query('shifts', where: where.isEmpty ? null : where, orderBy: 'start DESC')).map(Shift.fromRow).toList();
  }
  Future<List<Entry>> entries({DateTime? from, DateTime? to}) async {
    final where = [if (from != null) 'ts >= ${from.millisecondsSinceEpoch}', if (to != null) 'ts < ${to.millisecondsSinceEpoch}'].join(' AND ');
    return (await db.query('entries', where: where.isEmpty ? null : where, orderBy: 'ts DESC')).map(Entry.fromRow).toList();
  }

  Future<void> addOffer(Map<String, Object?> row) => db.insert('offers', row);
  Future<void> setStatus(String id, String status) => db.update('offers', {'status': status}, where: 'id = ?', whereArgs: [id]);
  Future<void> setEarned(String id, double? v) => db.update('offers', {'earned': v, 'status': 'accepted'}, where: 'id = ?', whereArgs: [id]);
  Future<void> saveEntry(Entry e) => db.insert('entries', e.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> deleteEntry(String id) => db.delete('entries', where: 'id = ?', whereArgs: [id]);
  Future<void> saveShift(Shift s) => db.insert('shifts', {'id': s.id, 'start': s.start.millisecondsSinceEpoch, 'end': s.end?.millisecondsSinceEpoch, 'meters': s.meters, 'cost': s.cost}, conflictAlgorithm: ConflictAlgorithm.replace);
  Future<void> deleteShift(String id) => db.delete('shifts', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteOffers(Iterable<Offer> list) async {
    final b = db.batch();
    for (final o in list) {
      b.delete('offers', where: 'id = ?', whereArgs: [o.id]);
    }
    await b.commit(noResult: true);
    for (final o in list) {
      final f = await shotFile(o.shot);
      if (f != null && await f.exists()) await f.delete();
    }
  }

  /// Süresi dolan kayıtları siler; alınan işler vergi ve kazanç için kalır.
  Future<void> purge(int keepDays, DateTime now) async {
    if (keepDays <= 0) return;
    final old = await db.query('offers', where: "ts < ? AND status NOT IN ('accepted','auto')", whereArgs: [now.subtract(Duration(days: keepDays)).millisecondsSinceEpoch]);
    if (old.isNotEmpty) await deleteOffers(old.map(Offer.new));
  }

  /// iPhone'da uygulama klasörünün yolu her güncellemede değişir; orada yalnız dosya adı saklanır.
  static Future<File?> shotFile(String? shot) async {
    if (shot == null) return null;
    if (p.isAbsolute(shot)) return File(shot);
    return File(p.join((await getApplicationDocumentsDirectory()).path, 'shots', shot));
  }

  Future<Map<String, dynamic>> dump() async => {'offers': await db.query('offers'), 'shifts': await db.query('shifts'), 'entries': await db.query('entries')};

  /// Yedekteki eksik kayıtları ekler. Telefonda zaten olan kayıt daha yenidir; üstüne yazılmaz. Dönen sayı eklenenlerdir.
  Future<int> restore(Map data) async {
    var n = 0;
    await db.transaction((t) async {
      for (final table in ['offers', 'shifts', 'entries']) {
        final cols = (await t.rawQuery('PRAGMA table_info($table)')).map((c) => c['name']).toSet();
        for (final r in (data[table] as List? ?? [])) {
          if (await t.insert(table, {for (final e in (r as Map).entries) if (cols.contains(e.key)) '${e.key}': e.value}, conflictAlgorithm: ConflictAlgorithm.ignore) > 0) n++;
        }
      }
    });
    return n;
  }
}
