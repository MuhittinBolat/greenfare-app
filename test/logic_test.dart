import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:greenfare/data/models.dart';
import 'package:greenfare/logic/stats.dart';
import 'package:greenfare/ui/vehicles.dart';

Offer offer({String id = 'o', required DateTime at, double fare = 20, double? net = 16, double? netHour = 30, double? netDist = 1.5, String status = 'accepted', String platform = 'uber', String verdict = 'good', double? dist = 10, String? pickup}) => Offer({
  'id': id, 'ts': at.millisecondsSinceEpoch, 'platform': platform, 'currency': r'$', 'fare': fare, 'net': net, 'netHour': netHour, 'grossHour': netHour, 'netDist': netDist, 'grossDist': netDist,
  'unit': 'mi', 'verdict': verdict, 'status': status, 'reasons': '[]', 'totalDist': dist, 'totalMin': 30.0, 'pickup': pickup,
});

void main() {
  test('iş haftası pazartesi 04.00, iş günü 04.00', () {
    final w = periodOf(Span.week, DateTime(2026, 12, 21, 3, 59));
    expect(w.from, DateTime(2026, 12, 14, 4));
    expect(w.to, DateTime(2026, 12, 21, 4));
    expect(periodOf(Span.week, DateTime(2026, 12, 21, 4)).from, DateTime(2026, 12, 21, 4));
    expect(periodOf(Span.day, DateTime(2026, 12, 25, 1)).from, DateTime(2026, 12, 24, 4));
    expect(periodOf(Span.month, DateTime(2026, 12, 1, 2)).from, DateTime(2026, 11, 1, 4));
    expect(periodOf(Span.year, DateTime(2027, 1, 1, 1)).from, DateTime(2026, 1, 1, 4));
    expect(periodOf(Span.week, DateTime(2026, 12, 25, 12), startDay: 7, startHour: 0).from, DateTime(2026, 12, 20));
    expect(shiftPeriod(Span.month, periodOf(Span.month, DateTime(2026, 1, 15)), -1).from, DateTime(2025, 12, 1, 4));
  });

  test('yaz saatine geçilen hafta 7 gün kalır, günler çakışmaz', () {
    var p = periodOf(Span.day, DateTime(2026, 3, 6, 12));
    for (var i = 0; i < 5; i++) {
      final n = shiftPeriod(Span.day, p, 1);
      expect(n.from, p.to);
      p = n;
    }
    expect(p.from, DateTime(2026, 3, 11, 4));
  });

  test('IRS oranı tarihe göre', () {
    expect(irsRate(DateTime(2026, 6, 30)), 0.725);
    expect(irsRate(DateTime(2026, 7)), 0.76);
    expect(irsRate(DateTime(2027, 2)), 0.76);
    expect(irsLatestYear, 2026);
  });

  test('kâr: yakıt gideri iki kez düşülmez, geçiş ücreti düşülür', () {
    final at = DateTime(2026, 12, 25, 12);
    final t = totals(
      [offer(at: at), offer(id: 'b', at: at, fare: 30, status: 'seen')],
      [Shift('s', at, at.add(const Duration(hours: 2)), 40 * metersPerMile)],
      [Entry('1', 'expense', 'fuel', at, 50, ''), Entry('2', 'expense', 'toll', at, 3, ''), Entry('3', 'income', 'cashTip', at, 5, '')],
      miles: true, costPerDist: 0.3, now: at,
    );
    expect(t.taken, 1); expect(t.seen, 2); expect(t.income, 25);
    expect(t.vehicleCost, closeTo(12, 1e-6)); expect(t.profit, closeTo(10, 1e-6)); expect(t.vehicleExpenses, 50);
    expect(t.perHour, closeTo(5, 1e-6)); expect(t.deduction, closeTo(40 * .76, 1e-6));
  });

  test('konum kapalıyken alınan işin yolu kullanılır', () {
    final at = DateTime(2026, 12, 25, 12);
    final t = totals([offer(at: at, dist: 10)], [], [], miles: false, costPerDist: .2, now: at);
    expect(t.distance, closeTo(16.09, .01));
    // Yol ölçülüyorsa teklifte yazan değil, gidilen yol sayılır.
    final live = Shift('s', at.subtract(const Duration(minutes: 5)), null, 800);
    expect(totals([offer(at: at)], [live], [], miles: false, costPerDist: .2, now: at).distance, closeTo(.8, 1e-9));
    final off = Shift('s', live.start, null, 0);
    expect(totals([offer(at: at)], [off], [], miles: true, costPerDist: .2, now: at).distance, 0);
    expect(totals([offer(at: at)], [off], [], miles: true, costPerDist: .2, now: at, measuring: false).distance, 10);
  });

  test('araç maliyeti: benzinli, elektrikli, sabit gider', () {
    final gas = Vehicle(id: 'a', name: 'a', economy: 25, energyPrice: 3.5, upkeep: .08, wear: .1);
    expect(gas.costPerDist(true), closeTo(.32, 1e-9));
    expect(Vehicle(id: 'a', name: 'a', kind: 'ev', economy: 4, energyPrice: .2, upkeep: 0, wear: 0).costPerDist(true), closeTo(.05, 1e-9));
    expect(Vehicle(id: 'a', name: 'a', economy: 8, energyPrice: 1.5, upkeep: 0, wear: 0).costPerDist(false), closeTo(.12, 1e-9));
    gas..monthly = 300..monthlyDist = 3000;
    expect(gas.costPerDist(true), closeTo(.42, 1e-9));
  });

  test('birim değişince hedef ve maliyet aynı kalır', () {
    final s = Settings.fromJson({'unit': 'mi', 'profiles': [Profile('p', 'p', Rules(distGood: 1.5, maxPickupDist: 5)).toJson()], 'vehicles': [Vehicle(id: 'v', name: 'v').toJson()]});
    final before = s.costPerDist;
    changeUnit(s, 'km');
    expect(s.profile.rules.distGood, closeTo(1.5 / 1.609344, .01));
    expect(s.profile.rules.maxPickupDist, closeTo(8, .1));
    expect(s.costPerDist, closeTo(before / 1.609344, .01));
    changeUnit(s, 'mi');
    expect(s.costPerDist, closeTo(before, .02));
  });

  test('hedef önerisi 30 tekliften az ise yok; varsa tekliflerin çoğu yeşil olmaz', () {
    final at = DateTime(2026, 12, 25);
    List<Offer> make(int n) => [for (var i = 0; i < n; i++) offer(id: '$i', at: at, netHour: 10.0 + i, netDist: .5 + i * .05)];
    expect(suggestTargets(make(29), net: true, unit: 'mi'), null);
    final g = suggestTargets(make(50), net: true, unit: 'mi')!;
    expect(make(50).where((o) => o.netHour! >= g.hourGood).length, inInclusiveRange(13, 17));
    expect(g.hourOk < g.hourGood, true);
  });

  test('CSV: formül ve ayraç güvenli', () {
    expect(csvCell('=1+1'), "'=1+1"); expect(csvCell('-5'), "'-5"); expect(csvCell(-5.5), '-5.5'); expect(csvCell('a,"b"'), '"a,""b"""');
  });
  test('adresten bölge', () {
    expect(areaOf('NW 40th Ave, Fort Lauderdale'), 'Fort Lauderdale'); expect(areaOf('Main St'), null); expect(areaOf('Main St, Miami, 33101'), 'Miami');
  });

  test('ayarlar kaydedilip aynı okunur', () {
    final s = Settings.fromJson({'profiles': [Profile('p', 'Gece', Rules(avoid: ['Oak'], platforms: {'lyft': {'hourGood': 30}}), Schedule([5, 6], 1320, 180)).toJson()], 'vehicles': [Vehicle(id: 'v', name: 'v').toJson()]});
    expect(jsonEncode(Settings.fromJson(jsonDecode(jsonEncode(s.toJson()))).toJson()), jsonEncode(s.toJson()));
  });

  test('üç dilin anahtarları ve yer tutucuları aynı', () {
    Map read(String l) => jsonDecode(File('assets/i18n/$l.json').readAsStringSync());
    final en = read('en');
    int holes(String v) => RegExp(r'\{\w*\}').allMatches(v).length;
    for (final l in ['es', 'tr']) {
      final m = read(l);
      expect(m.keys.toSet(), en.keys.toSet());
      for (final k in en.keys) { expect(holes(m[k]), holes(en[k]), reason: '$l $k'); expect((m[k] as String).trim(), isNotEmpty); }
    }
  });
}
