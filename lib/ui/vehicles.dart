import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import 'widgets.dart';

class LanguageRow extends StatelessWidget {
  const LanguageRow({super.key});
  static const names = {'en': 'English', 'es': 'Español', 'tr': 'Türkçe'};
  @override
  Widget build(BuildContext context) => ChoiceRow<String>(
    title: 'set.language'.tr(), value: context.locale.languageCode, options: names,
    onChanged: (v) => context.setLocale(Locale(v)),
  );
}

/// Birim değişince mesafeye bağlı bütün hedef ve maliyetler çevrilir; sürücü yeniden girmez.
void changeUnit(Settings s, String unit) {
  if (s.unit == unit) return;
  final toKm = unit == 'km';
  double per(double v) => ((toKm ? v / 1.609344 : v * 1.609344) * 100).round() / 100;
  double dist(double v) => ((toKm ? v * 1.609344 : v / 1.609344) * 10).round() / 10;
  for (final p in s.profiles) {
    final r = p.rules;
    r.distGood = per(r.distGood); r.distOk = per(r.distOk); r.maxPickupDist = dist(r.maxPickupDist);
    for (final o in r.platforms.values) { for (final k in ['distGood', 'distOk']) { if (o[k] != null) o[k] = per(o[k]!); } }
  }
  for (final v in s.vehicles) {
    // Benzinli: mpg ↔ L/100 km, galon ↔ litre. Elektrikli: mi/kWh ↔ kWh/100 km, kWh fiyatı aynı.
    if (v.economy > 0) v.economy = ((v.kind == 'ev' ? 62.1371 : 235.215) / v.economy * 10).round() / 10;
    if (v.kind == 'gas') v.energyPrice = ((toKm ? v.energyPrice / litersPerGallon : v.energyPrice * litersPerGallon) * 100).round() / 100;
    v.upkeep = per(v.upkeep); v.wear = per(v.wear); v.monthlyDist = (dist(v.monthlyDist) / 10).round() * 10;
  }
  s.unit = unit;
}

class UnitRow extends StatelessWidget {
  const UnitRow({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return ChoiceRow<String>(title: 'set.unit'.tr(), value: a.s.unit, options: {'mi': 'set.miles'.tr(), 'km': 'set.km'.tr()}, onChanged: (v) => a.update((s) => changeUnit(s, v)));
  }
}
class CurrencyRow extends StatelessWidget {
  const CurrencyRow({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return ChoiceRow<String>(title: 'set.currency'.tr(), help: 'set.currency.b'.tr(), value: a.s.currency, options: {for (final c in {...currencies, a.s.currency}) c: c}, onChanged: (v) => a.update((s) => changeCurrency(s, v)));
  }
}

class VehicleForm extends StatelessWidget {
  final Vehicle v;
  final bool simple;
  final ValueChanged<Vehicle> onChanged;
  const VehicleForm(this.v, {super.key, this.simple = false, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>().s;
    final mi = s.miles, cur = s.currency, u = s.unit;
    String per(double x) => '${money(x, cur)}/$u';
    void set(void Function() f) { f(); onChanged(v); }
    final ev = v.kind == 'ev';
    final k = moneyScale(cur);
    // Birleşik Krallık: mil kullanılır ama yakıt litreyle satılır, mpg de İngiliz galonuyladır.
    final uk = mi && cur == '£', perGal = uk ? litersPerGallon : 1.0, mpg = uk ? 1.20095 : 1.0;
    double top(double base, double value) => (base * k > value ? base * k : value * 1.5).ceilToDouble();
    return Section(note: 'car.total'.tr(args: ['${money(v.costPerDist(mi), cur)}/$u']), children: [
      ChoiceRow<String>(title: 'car.kind'.tr(), value: v.kind, options: {for (final k in ['gas', 'ev', 'none']) k: 'car.$k'.tr()}, onChanged: (k) => set(() {
        if (k == v.kind) return;
        v.kind = k;
        if (k != 'none') { v.economy = defaultEconomy(mi, ev: k == 'ev'); v.energyPrice = defaultEnergyPrice(cur, mi, ev: k == 'ev'); }
      })),
      if (v.kind == 'gas') NumberRow(title: 'car.economy'.tr(), help: 'car.economy.b'.tr(), value: v.economy * mpg, min: mi ? 8 : 3, max: mi ? 70 : 25, step: mi ? 1 : .1, format: (x) => '${num1(x)} ${mi ? 'mpg' : 'L/100 km'}', onChanged: (x) => set(() => v.economy = x / mpg)),
      if (ev) NumberRow(title: 'car.evEconomy'.tr(), value: v.economy, min: mi ? 1.5 : 10, max: mi ? 6 : 35, step: mi ? .1 : .5, format: (x) => '${num1(x)} ${mi ? 'mi/kWh' : 'kWh/100 km'}', onChanged: (x) => set(() => v.economy = x)),
      if (v.kind != 'none') NumberRow(title: (ev ? 'car.electricity' : 'car.fuel').tr(), help: ev ? 'car.electricity.b'.tr() : null, value: v.energyPrice / (ev ? 1 : perGal), min: 0, max: top(ev ? 1 : (mi && !uk ? 7 : 3), v.energyPrice / (ev ? 1 : perGal)), step: k >= 5 ? .1 : .01, format: (x) => '${money(x, cur)}/${ev ? 'kWh' : (mi && !uk ? 'gal' : 'L')}', onChanged: (x) => set(() => v.energyPrice = x * (ev ? 1 : perGal))),
      if (!simple) ...[
        NumberRow(title: 'car.upkeep'.tr(), help: 'car.upkeep.b'.tr(), value: v.upkeep, min: 0, max: .4 * k, step: k >= 5 ? .1 : .01, format: per, onChanged: (x) => set(() => v.upkeep = x)),
        NumberRow(title: 'car.wear'.tr(), help: 'car.wear.b'.tr(), value: v.wear, min: 0, max: .5 * k, step: k >= 5 ? .1 : .01, format: per, onChanged: (x) => set(() => v.wear = x)),
        NumberRow(title: 'car.monthly'.tr(), help: 'car.monthly.b'.tr(), value: v.monthly, min: 0, max: 1500 * k, step: k >= 5 ? 100 : 10, format: (x) => money(x, cur, digits: 0), zero: 'common.off'.tr(), onChanged: (x) => set(() => v.monthly = x)),
        if (v.monthly > 0) NumberRow(title: 'car.monthlyDist'.tr(), value: v.monthlyDist, min: 200, max: 8000, step: 100, format: (x) => '${num1(x)} $u', onChanged: (x) => set(() => v.monthlyDist = x)),
      ],
    ]);
  }
}

class VehiclesPage extends StatelessWidget {
  const VehiclesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    return Page(title: 'set.vehicles'.tr(), children: [
      Section(note: 'car.note'.tr(), children: [
        for (final v in s.vehicles) ListTile(
          leading: IconButton(tooltip: 'car.use'.tr(), icon: Icon(v.id == s.vehicle.id ? Icons.radio_button_checked : Icons.radio_button_off), onPressed: () => a.update((s) => s.activeVehicle = v.id)),
          title: Text(v.label), subtitle: Text('${money(v.costPerDist(s.miles), s.currency)}/${s.unit}'), trailing: const Icon(Icons.chevron_right),
          onTap: () => context.go(_VehiclePage(v.id)),
        ),
        ListTile(leading: const Icon(Icons.add), title: Text('car.add'.tr()), onTap: () async {
          final n = await askText(context, 'car.name'.tr());
          if (n == null || n.isEmpty) return;
          final v = defaultVehicle('v${DateTime.now().millisecondsSinceEpoch}', n, miles: s.miles, currency: s.currency);
          await a.update((s) { s.vehicles.add(v); s.activeVehicle = v.id; });
          if (context.mounted) context.go(_VehiclePage(v.id));
        }),
      ]),
    ]);
  }
}

class _VehiclePage extends StatelessWidget {
  final String id;
  const _VehiclePage(this.id);
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    final v = a.s.vehicles.where((v) => v.id == id).firstOrNull;
    if (v == null) return const Scaffold();
    return Page(title: v.label, actions: [
      IconButton(tooltip: 'common.rename'.tr(), icon: const Icon(Icons.edit_outlined), onPressed: () async { final n = await askText(context, 'car.name'.tr(), value: v.label); if (n != null && n.isNotEmpty) a.update((_) => v.name = n); }),
      if (a.s.vehicles.length > 1) IconButton(tooltip: 'common.delete'.tr(), icon: const Icon(Icons.delete_outline), onPressed: () async {
        if (!await confirm(context, 'car.delete'.tr(), v.label, 'common.delete'.tr())) return;
        if (context.mounted) Navigator.pop(context);
        a.update((s) { s.vehicles.remove(v); if (s.activeVehicle == id) s.activeVehicle = s.vehicles.first.id; });
      }),
    ], children: [VehicleForm(v, onChanged: (_) => a.update((_) {}))]);
  }
}
