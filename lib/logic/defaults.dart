import 'package:easy_localization/easy_localization.dart';
import '../data/models.dart';

/// Hazır ayarlar. Değerler ABD için dolar ve mil üzerinden; km seçilirse mesafe hedefi çevrilir.
const presets = {
  'relaxed': (hourGood: 20.0, hourOk: 14.0, distGood: 1.2, distOk: 0.8, minFare: 4.0),
  'balanced': (hourGood: 25.0, hourOk: 18.0, distGood: 1.5, distOk: 1.0, minFare: 5.0),
  'picky': (hourGood: 32.0, hourOk: 24.0, distGood: 2.0, distOk: 1.4, minFare: 8.0),
};

/// Adı değiştirilmemiş hazır profil ve ilk araç, dil değişince yeni dilde görünür.
extension ProfileLabel on Profile { String get label => name.isEmpty ? 'preset.$id'.tr() : name; }
extension VehicleLabel on Vehicle { String get label => name.isEmpty ? 'vehicle.mine'.tr() : name; }

double _r(double v) => (v * 20).round() / 20;
Rules presetRules(String id, bool miles) {
  final p = presets[id]!;
  final k = miles ? 1.0 : 1 / 1.609344;
  return Rules(hourGood: p.hourGood, hourOk: p.hourOk, distGood: _r(p.distGood * k), distOk: _r(p.distOk * k), minFare: p.minFare);
}

Settings defaultSettings({required String region}) {
  final miles = const {'US', 'GB', 'PR', 'LR', 'MM'}.contains(region) || region.isEmpty;
  final s = Settings.fromJson({'unit': miles ? 'mi' : 'km', 'currency': currencyOf(region)});
  s.profiles = [for (final id in presets.keys) Profile(id, '', presetRules(id, miles))];
  s.vehicles = [Vehicle(id: 'car', name: '', economy: miles ? 28 : 8.4, energyPrice: miles ? 3.3 : 1.6, upkeep: miles ? 0.08 : 0.05, wear: miles ? 0.1 : 0.06)];
  return s;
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
  for (final r in reasonCodes) 'r.$r': 'r.$r'.tr(),
  for (final k in ['stoppedTitle', 'stoppedBody', 'stoppedVoice', 'watching', 'broadcastEnded']) k: 'native.$k'.tr(),
};

String reasonText(String code) {
  final i = code.indexOf(':');
  return i < 0 ? 'r.$code'.tr() : 'r.${code.substring(0, i)}'.tr().replaceAll('{w}', code.substring(i + 1));
}

String money(double? v, String currency, {int digits = 2}) => v == null ? '–' : '${v < 0 ? '-' : ''}$currency${NumberFormat.decimalPatternDigits(decimalDigits: digits).format(v.abs())}';
String num1(double v) => NumberFormat('#,##0.#').format(v);
String duration(Duration d) => d.inHours > 0 ? '${d.inHours}${'unit.h'.tr()} ${d.inMinutes % 60}${'unit.m'.tr()}' : '${d.inMinutes}${'unit.m'.tr()}';

/// Deneme teklifi: kullanıcının kendi hedeflerine göre biri iyi, biri kötü çıkacak iki kart.
List<String> practiceCard({required bool good, required bool miles, required String currency}) {
  final u = miles ? 'mi' : 'km', k = miles ? 1 : 1.609344;
  final c = RegExp(r'^[\$£€₺]$').hasMatch(currency) ? currency : r'$';
  String d(double v) => (v * k).toStringAsFixed(1);
  return good
      ? ['UberX', '${c}38.40', '★ 4.95', '4 min (${d(1.2)} $u) away', 'Main St, Springfield', '24 min (${d(9.6)} $u) trip', 'Airport Rd, Springfield', 'Accept']
      : ['UberX', '${c}4.10', '★ 4.71', '14 min (${d(6.4)} $u) away', 'Oak Ave, Springfield', '11 min (${d(4.8)} $u) trip', 'Lake Dr, Springfield', 'Accept'];
}
