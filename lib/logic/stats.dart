import '../data/models.dart';

enum Span { day, week, month, year }

class Period {
  final DateTime from, to;
  const Period(this.from, this.to);
  bool has(DateTime t) => !t.isBefore(from) && t.isBefore(to);
}

/// Sürücünün iş günü ve haftası gece yarısı değil, ayarlanan saatte başlar (Uber haftası pazartesi 04.00).
Period periodOf(Span span, DateTime at, {int startDay = 1, int startHour = 4}) {
  // Süre çıkarmak yaz saati gecesinde bir saat kayar; duvar saatiyle hesaplanır.
  final a = DateTime(at.year, at.month, at.day, at.hour - startHour, at.minute);
  DateTime d(int y, int m, int day) => DateTime(y, m, day, startHour);
  switch (span) {
    case Span.day: return Period(d(a.year, a.month, a.day), d(a.year, a.month, a.day + 1));
    case Span.week:
      final back = (a.weekday - startDay + 7) % 7;
      return Period(d(a.year, a.month, a.day - back), d(a.year, a.month, a.day - back + 7));
    case Span.month: return Period(d(a.year, a.month, 1), d(a.year, a.month + 1, 1));
    case Span.year: return Period(d(a.year, 1, 1), d(a.year + 1, 1, 1));
  }
}
Period shiftPeriod(Span span, Period p, int by, {int startDay = 1, int startHour = 4}) {
  final f = p.from;
  final at = switch (span) {
    Span.day => DateTime(f.year, f.month, f.day + by, f.hour),
    Span.week => DateTime(f.year, f.month, f.day + 7 * by, f.hour),
    Span.month => DateTime(f.year, f.month + by, 1, f.hour),
    Span.year => DateTime(f.year + by, 1, 1, f.hour),
  };
  return periodOf(span, at, startDay: startDay, startHour: startHour);
}

/// IRS iş mili oranı ($/mil), yürürlük tarihiyle. Yeni oran açıklanınca buraya bir satır eklenir.
final irsRates = <(DateTime, double)>[(DateTime(2025), 0.70), (DateTime(2026), 0.725), (DateTime(2026, 7), 0.76)];

/// Son bilinen oranın hangi yıla ait olduğu; sonraki yıllar için ekranda uyarı gösterilir.
int get irsLatestYear => irsRates.last.$1.year;
double irsRate(DateTime at) => irsRates.lastWhere((r) => !at.isBefore(r.$1), orElse: () => irsRates.first).$2;

const metersPerMile = 1609.344;

/// Araç masrafı tahmininin gerçekten içerdiği giderler; yalnız bunlar kârdan ikinci kez düşülmez.
Set<String> coveredCategories(Vehicle v, bool miles) => {
  if (v.energyPerDist(miles) > 0) ...['fuel', 'charging'],
  if (v.upkeep > 0) 'maintenance',
  if (v.fixedPerDist() > 0) ...['insurance', 'carPayment'],
};

class Totals {
  double fares = 0, extraIncome = 0, vehicleCost = 0, otherExpenses = 0, vehicleExpenses = 0, distance = 0, deduction = 0;
  Duration online = Duration.zero;
  int seen = 0, taken = 0;

  /// Araç masrafı yoldan hesaplanıyor mu? Yol hiç ölçülmüyorsa yakıt gideri olduğu gibi düşülür.
  bool drove = false;
  double get income => fares + extraIncome;
  double get profit => income - vehicleCost - otherExpenses;
  double? get perHour => online.inMinutes >= 15 ? profit / (online.inSeconds / 3600) : null;
  double? get perDist => distance >= 0.5 ? profit / distance : null;
}

/// `within` verilirse dönemin dışına taşan vardiyanın yalnız içerideki payı sayılır.
Totals totals(List<Offer> offers, List<Shift> shifts, List<Entry> entries, {required bool miles, required Vehicle vehicle, double mileRate = 0, required DateTime now, bool measuring = true, Period? within, bool? drove}) {
  final t = Totals(), costPerDist = vehicle.costPerDist(miles), metersPer = miles ? metersPerMile : 1000.0;
  t.seen = offers.length;
  for (final o in offers.where((o) => o.taken)) {
    t.taken++;
    t.fares += o.income;
    // Yol ölçülmüşse gerçek yol sayılır; konum kapalı geçen vardiyada teklifte yazan mesafe kullanılır.
    if (shifts.any((s) => !o.time.isBefore(s.start) && !o.time.isAfter(s.end ?? now) && (s.meters >= 500 || s.end == null && measuring))) continue;
    final d = (o.totalDist ?? 0) * (o.unit == 'mi' ? metersPerMile : 1000) / metersPer;
    t.distance += d;
    t.vehicleCost += o.hasCost ? o.cost : d * costPerDist;
  }
  for (final s in shifts) {
    final end = s.end ?? now;
    var part = end.difference(s.start), share = 1.0;
    if (within != null) {
      final a = s.start.isBefore(within.from) ? within.from : s.start, b = end.isAfter(within.to) ? within.to : end;
      final cut = b.isAfter(a) ? b.difference(a) : Duration.zero;
      share = part.inMilliseconds > 0 ? cut.inMilliseconds / part.inMilliseconds : (within.has(s.start) ? 1 : 0);
      part = cut;
    }
    final m = s.meters * share;
    t.online += part;
    t.distance += m / metersPer;
    t.vehicleCost += m * (s.cost ?? costPerDist / metersPer);
    t.deduction += m / metersPerMile * (mileRate > 0 ? mileRate : irsRate(s.start));
  }
  t.drove = drove ?? (t.distance > 0 || measuring);
  final covered = t.drove ? coveredCategories(vehicle, miles) : const <String>{};
  for (final e in entries) {
    if (e.kind == 'income') { t.extraIncome += e.amount; }
    else if (covered.contains(e.category)) { t.vehicleExpenses += e.amount; }
    else { t.otherExpenses += e.amount; }
  }
  return t;
}

/// Elle eklenen iş de aynı hedeflerle ölçülür.
String gradeOf(Rules r, {double? hour, double? dist}) {
  int level(double v, double good, double ok) => v >= good ? 2 : v >= ok ? 1 : 0;
  final l = [if (r.useHour && hour != null) level(hour, r.hourGood, r.hourOk), if (r.useDist && dist != null) level(dist, r.distGood, r.distOk)];
  if (l.isEmpty) return 'unsure';
  l.sort();
  return const ['bad', 'fair', 'good'][r.matchAll ? l.first : l.last];
}

class Bucket {
  final String key;
  int count = 0, good = 0;
  double _sum = 0;
  int _n = 0;
  Bucket(this.key);
  double? get netHour => _n == 0 ? null : _sum / _n;
  void add(Offer o) {
    count++;
    if (o.verdict == 'good') good++;
    if (o.netHour != null && o.verdict != 'unsure') { _sum += o.netHour!; _n++; }
  }
}

List<Bucket> groupBy(Iterable<Offer> offers, String? Function(Offer) key) {
  final m = <String, Bucket>{};
  for (final o in offers) {
    final k = key(o);
    if (k != null) m.putIfAbsent(k, () => Bucket(k)).add(o);
  }
  return m.values.toList();
}

/// "NW 40th Ave, Fort Lauderdale" → "Fort Lauderdale"
String? areaOf(String? address) {
  if (address == null) return null;
  final parts = address.split(',').map((s) => s.trim()).where((s) => s.length > 2 && !RegExp(r'^\d+$').hasMatch(s)).toList();
  return parts.length < 2 ? null : parts.last;
}

double? percentile(List<double> v, double p) {
  if (v.isEmpty) return null;
  final s = [...v]..sort();
  final i = (s.length - 1) * p, lo = i.floor(), hi = i.ceil();
  return s[lo] + (s[hi] - s[lo]) * (i - lo);
}

/// Sürücünün kendi bölgesinde gelen tekliflerden hedef önerisi: tekliflerin en iyi %30'u yeşil, en kötü %40'ı kırmızı olsun.
({double hourGood, double hourOk, double distGood, double distOk})? suggestTargets(List<Offer> offers, {required bool net, required String unit}) {
  final use = offers.where((o) => o.verdict != 'unsure' && o.unit == unit).toList();
  final h = [for (final o in use) ?(net ? o.netHour : o.grossHour)], d = [for (final o in use) ?(net ? o.netDist : o.grossDist)];
  if (h.length < 30 || d.length < 30) return null;
  double r(double v, double step) => (v / step).round() * step;
  return (hourGood: r(percentile(h, 0.7)!, 1), hourOk: r(percentile(h, 0.4)!, 1), distGood: r(percentile(d, 0.7)!, 0.05), distOk: r(percentile(d, 0.4)!, 0.05));
}

/// Hücre "=", "+", "-", "@" ile başlarsa tablo programı onu formül sanabilir; metin alanlarında başına kesme konur.
String csvCell(Object? v) {
  if (v == null) return '';
  if (v is num) return '$v';
  var s = '$v'.replaceAll('\n', ' ');
  if (s.startsWith(RegExp(r'[=+\-@]'))) s = "'$s";
  return s.contains(RegExp('[",;]')) ? '"${s.replaceAll('"', '""')}"' : s;
}
String csv(List<List<Object?>> rows) => '\uFEFF${rows.map((r) => r.map(csvCell).join(',')).join('\r\n')}\r\n';
