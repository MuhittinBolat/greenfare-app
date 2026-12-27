import 'package:easy_localization/easy_localization.dart';
import '../data/models.dart';
import 'stats.dart' show metersPerMile;

/// Hazır ayarlar. Değerler ABD için dolar ve mil üzerinden; km seçilirse mesafe hedefi çevrilir.
const presets = {
  'relaxed': (hourGood: 20.0, hourOk: 14.0, distGood: 1.2, distOk: 0.8, minFare: 4.0),
  'balanced': (hourGood: 25.0, hourOk: 18.0, distGood: 1.5, distOk: 1.0, minFare: 5.0),
  'picky': (hourGood: 32.0, hourOk: 24.0, distGood: 2.0, distOk: 1.4, minFare: 8.0),
};

/// Adı değiştirilmemiş hazır profil ve ilk araç, dil değişince yeni dilde görünür.
extension ProfileLabel on Profile { String get label => name.isEmpty ? 'preset.$id'.tr() : name; }
extension VehicleLabel on Vehicle { String get label => name.isEmpty ? 'vehicle.mine'.tr() : name; }

/// Dolar hedeflerinin öbür paralardaki kabaca karşılığı; yalnız başlangıç değerleri için. Sürücü hepsini değiştirebilir.
const _scale = {'CHF': 1.2, r'R$': 1.6, 'zł': 2.2, 'R': 6.0, 'kr': 9.0, '₹': 9.0, '₺': 15.0};
double moneyScale(String currency) => _scale[currency] ?? 1;

/// Litre ve kWh başına başlangıç fiyatları.
const _fuel = {r'$': 1.6, '€': 1.7, '£': 1.4, 'CHF': 1.75, r'R$': 6.2, 'zł': 6.0, 'kr': 16.0, '₹': 100.0, 'R': 22.0, '₺': 60.0};
const _power = {r'$': .25, '€': .3, '£': .3, 'CHF': .3, r'R$': .9, 'zł': 1.1, 'kr': 2.5, '₹': 10.0, 'R': 3.5, '₺': 8.0};
const litersPerGallon = 3.785412;
double defaultEnergyPrice(String currency, bool miles, {bool ev = false}) {
  if (ev) return _power[currency] ?? .25;
  if (miles && currency == r'$') return 3.3; // ABD; km kullanan dolar ülkelerinde yakıt daha pahalı
  final l = _fuel[currency] ?? 1.6;
  return miles ? (l * litersPerGallon * 100).round() / 100 : l;
}
double defaultEconomy(bool miles, {bool ev = false}) => ev ? (miles ? 3.5 : 18) : (miles ? 28 : 8.4);
Vehicle defaultVehicle(String id, String name, {required bool miles, required String currency}) {
  final k = moneyScale(currency);
  return Vehicle(id: id, name: name, economy: defaultEconomy(miles), energyPrice: defaultEnergyPrice(currency, miles), upkeep: _nice((miles ? .08 : .05) * k), wear: _nice((miles ? .1 : .06) * k));
}

/// Çevrilen tutar okunaklı kalsın: 374,6 → 375, 28,8 → 29.
double _nice(double v) {
  final step = v >= 100 ? 5.0 : v >= 10 ? .5 : v >= 1 ? .05 : .01;
  return ((v / step).round() * step * 100).round() / 100;
}

Rules presetRules(String id, bool miles, {double scale = 1}) {
  final p = presets[id]!;
  final k = miles ? 1.0 : 1 / 1.609344;
  double r(double v) => scale == 1 ? (v * 20).round() / 20 : _nice(v * scale);
  return Rules(hourGood: _nice(p.hourGood * scale), hourOk: _nice(p.hourOk * scale), distGood: r(p.distGood * k), distOk: r(p.distOk * k), minFare: _nice(p.minFare * scale));
}

Settings defaultSettings({required String region}) {
  final miles = const {'US', 'GB', 'PR', 'LR', 'MM'}.contains(region) || region.isEmpty;
  final cur = currencyOf(region), k = region == 'MX' ? 6.0 : moneyScale(cur); // Meksika pesosu da "$" ile yazılır
  final s = Settings.fromJson({'unit': miles ? 'mi' : 'km', 'currency': cur, 'goalDay': 200 * k, 'goalWeek': 1000 * k});
  s.profiles = [for (final id in presets.keys) Profile(id, '', presetRules(id, miles, scale: k))];
  s.vehicles = [defaultVehicle('car', '', miles: miles, currency: cur)];
  if (region == 'MX') s.vehicles.first..energyPrice = 24..upkeep = .3..wear = .35;
  return s;
}

/// Para birimi değişince eski tutarlar yeni parada anlamsız kalır; hedef ve masraflar kabaca çevrilir.
void changeCurrency(Settings s, String c) {
  if (s.currency == c) return;
  final k = moneyScale(c) / moneyScale(s.currency);
  double m(double v) => k == 1 ? v : _nice(v * k);
  for (final p in s.profiles) {
    final r = p.rules;
    r..hourGood = m(r.hourGood)..hourOk = m(r.hourOk)..distGood = m(r.distGood)..distOk = m(r.distOk)..minFare = m(r.minFare);
    for (final o in r.platforms.values) { o.updateAll((_, v) => m(v)); }
  }
  for (final v in s.vehicles) {
    final ev = v.kind == 'ev', was = defaultEnergyPrice(s.currency, s.miles, ev: ev);
    v.energyPrice = (v.energyPrice - was).abs() < .006 ? defaultEnergyPrice(c, s.miles, ev: ev) : m(v.energyPrice);
    v..upkeep = m(v.upkeep)..wear = m(v.wear)..monthly = m(v.monthly);
  }
  s..goalDay = m(s.goalDay)..goalWeek = m(s.goalWeek)..currency = c;
}

String currencyOf(String region) => switch (region) {
  'GB' => '£',
  'TR' => '₺',
  'BR' => r'R$',
  'DE' || 'FR' || 'ES' || 'IT' || 'NL' || 'PT' || 'IE' || 'BE' || 'AT' || 'FI' || 'GR' || 'HR' || 'EE' || 'LV' || 'LT' || 'SK' || 'SI' || 'CY' || 'MT' || 'LU' => '€',
  'PL' => 'zł',
  _ => r'$',
};
const currencies = [r'$', '€', '£', '₺', r'R$', 'zł', 'kr', 'CHF', '₹', 'R'];

const reasonCodes = ['doubt', 'lowFare', 'avoid', 'farPickup', 'longPickup', 'lowRating', 'tooLong', 'multiStop', 'lowHour', 'midHour', 'lowDist', 'midDist', 'noTime', 'noDist', 'prefer', 'stopsInfo'];
const verdicts = ['good', 'fair', 'bad', 'unsure'];

/// Yerel tarafın kart, bildirim ve seste kullandığı sözcükler.
Map<String, String> nativeStrings() => {
  for (final v in verdicts) 'v.$v': 'v.$v'.tr(),
  for (final v in verdicts) 'say.$v': 'say.$v'.tr(),
  'say.hour': 'say.hour'.tr(),
  for (final k in ['h', 'm', 'net']) 'u.$k': 'unit.$k'.tr(), 'u.dec': NumberFormat().symbols.DECIMAL_SEP,
  for (final r in reasonCodes) 'r.$r': 'r.$r'.tr(),
  for (final k in ['stoppedTitle', 'stoppedBody', 'stoppedVoice', 'watching', 'broadcastEnded', 'idleTitle', 'idleBody', 'shiftOn', 'endShift', 'map']) k: 'native.$k'.tr(),
};

String reasonText(String code) {
  final i = code.indexOf(':');
  return i < 0 ? 'r.$code'.tr() : 'r.${code.substring(0, i)}'.tr().replaceAll('{w}', code.substring(i + 1));
}

String money(double? v, String currency, {int digits = 2}) => v == null ? '–' : '${v < 0 ? '-' : ''}$currency${NumberFormat.decimalPatternDigits(decimalDigits: digits).format(v.abs())}';
/// Gizlilik ve yardım sayfaları (`site/`). Mağaza kayıtlarındaki adresle aynı olmalı.
const siteUrl = 'https://muhittinbolat.github.io/greenfare/';

String percent(double v) => NumberFormat.percentPattern().format(v / 100);
String platformName(String p) => p == 'other' ? 'app.other'.tr() : platformNames[p] ?? p;

/// Sayılar seçili dile göre yazılır. ABD ve Meksika İspanyolcasında ondalık ayırıcı noktadır.
void setNumberLocale(String lang, String region) => Intl.defaultLocale = lang == 'es' && const {'', 'US', 'PR', 'MX'}.contains(region) ? 'es_US' : lang;
String num1(double v) => NumberFormat('#,##0.#').format(v);
String duration(Duration d) => d.inHours > 0 ? '${d.inHours}${'unit.h'.tr()} ${d.inMinutes % 60}${'unit.m'.tr()}' : '${d.inMinutes}${'unit.m'.tr()}';

/// Deneme teklifi: tutarı kullanıcının kendi hedef ve masraflarından hesaplanır; biri iyi, biri kötü çıkar.
List<String> practiceCard({required bool good, required Settings s, required Rules rules}) {
  final o = rules.platforms['uber'] ?? const <String, double>{}; // Deneme Uber teklifi gibi işlenir.
  final hour = o[good ? 'hourGood' : 'hourOk'] ?? (good ? rules.hourGood : rules.hourOk), dist = o[good ? 'distGood' : 'distOk'] ?? (good ? rules.distGood : rules.distOk);
  final minFare = o['minFare'] ?? rules.minFare, scale = moneyScale(s.currency), k = s.miles ? 1.0 : metersPerMile / 1000;
  double cap(double v, double max) => max > 0 && max < v ? max : v;
  final pickMin = good ? cap(4, rules.maxPickupMin) : 14.0, pickDist = good ? cap(1.2 * k, rules.maxPickupDist) : 6.4 * k, tripDist = (good ? 9.6 : 4.8) * k;
  var tripMin = good ? 24.0 : 11.0;
  if (good && rules.maxTotalMin > 0 && pickMin + tripMin > rules.maxTotalMin) tripMin = rules.maxTotalMin - pickMin < 1 ? 1 : (rules.maxTotalMin - pickMin).floorToDouble();
  final mins = (pickMin + tripMin + s.extraMin + tripMin * s.deadheadPct / 100) / 60, way = pickDist + tripDist * (1 + s.deadheadPct / 100);
  final cost = rules.net ? way * s.costPerDist : 0.0;
  final need = [if (rules.useHour) hour * mins + cost, if (rules.useDist) dist * way + cost, if (good) minFare]..sort();
  var fare = (need.isEmpty ? 0.0 : good ? need.last * 1.15 : need.first * .6) / (1 + s.tipPct / 100);
  if (fare < .5 * scale) fare = (good ? 12 : .5) * scale;
  final t = fare.toStringAsFixed(2), c = s.currency, u = s.unit;
  final price = const {'zł', 'kr', 'CHF'}.contains(c) ? '$t $c' : '$c$t';
  String leg(double m, double d) => '${m.round()} min (${d.toStringAsFixed(1)} $u)';
  final star = good && rules.minRating > 4.95 ? rules.minRating : good ? 4.95 : 4.71;
  return ['UberX', price, '★ ${star.toStringAsFixed(2)}', '${leg(pickMin, pickDist)} away', good ? 'Main St, Springfield' : 'Oak Ave, Springfield', '${leg(tripMin, tripDist)} trip', good ? 'Airport Rd, Springfield' : 'Lake Dr, Springfield', 'Accept'];
}
