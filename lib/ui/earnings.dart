import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'export.dart';
import 'theme.dart';
import 'widgets.dart';

class EarningsTab extends StatefulWidget {
  const EarningsTab({super.key});
  @override
  State<EarningsTab> createState() => _EarningsTabState();
}

class _EarningsTabState extends State<EarningsTab> {
  Span _span = Span.week;
  DateTime? _at; // Bakılan geçmiş dönemden bir an; boşsa içinde bulunulan dönem. Gün dönünce ekran da ilerler.
  Period? _loaded;
  int _rev = -1, _load = 0;
  List<Offer> _offers = [], _recent = [];
  List<Shift> _shifts = [];
  List<Entry> _entries = [];

  Future<void> _read(AppState a, Period p) async {
    final n = ++_load;
    final r = await (a.store.offers(from: p.from, to: p.to), a.store.shifts(from: p.from, to: p.to), a.store.entries(from: p.from, to: p.to), a.store.offers(from: DateTime.now().subtract(const Duration(days: 60)))).wait;
    if (mounted && n == _load) setState(() { _offers = r.$1; _shifts = r.$2; _entries = r.$3; _recent = r.$4; });
  }

  String _title(BuildContext c, Period p) {
    final l = c.locale.toString(), last = DateTime(p.to.year, p.to.month, p.to.day - 1);
    return switch (_span) {
      Span.day => DateFormat.MMMEd(l).format(p.from),
      Span.week => '${DateFormat.MMMd(l).format(p.from)} – ${DateFormat.MMMd(l).format(last)}',
      Span.month => DateFormat.yMMMM(l).format(p.from),
      Span.year => DateFormat.y(l).format(p.from),
    };
  }

  /// Seçili dönemi parçalara bölüp her parçanın kârını verir; gün görünümünde tek toplam yeter.
  List<({String label, double value, String text})> _bars(BuildContext c, Settings s, Period p, DateTime now, List<Shift> shifts, bool drove, bool measuring) {
    if (_span == Span.day) return [];
    final sub = _span == Span.year ? Span.month : Span.day, l = c.locale.toString();
    final out = <({String label, double value, String text})>[];
    for (var q = periodOf(sub, p.from, startDay: s.weekStartDay, startHour: s.weekStartHour); q.from.isBefore(p.to); q = shiftPeriod(sub, q, 1, startDay: s.weekStartDay, startHour: s.weekStartHour)) {
      final v = totals(_offers.where((o) => q.has(o.time)).toList(), shifts, _entries.where((e) => q.has(e.time)).toList(), miles: s.miles, vehicle: s.vehicle, now: now, measuring: measuring, within: q, drove: drove).profit;
      out.add((label: switch (_span) { Span.week => DateFormat.E(l).format(q.from), Span.year => DateFormat.MMM(l).format(q.from), _ => '${q.from.day}' }, value: v, text: money(v, s.currency)));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s, now = DateTime.now();
    final p = periodOf(_span, _at ?? now, startDay: s.weekStartDay, startHour: s.weekStartHour);
    if (_rev != a.revision || _loaded?.from != p.from || _loaded?.to != p.to) { _rev = a.revision; _loaded = p; _read(a, p); }
    void move(Period q) => setState(() => _at = q.has(now) ? null : q.from.add(const Duration(hours: 12)));
    final current = p.has(now), measuring = current && s.mileage && a.ok('location');
    final shifts = [if (a.shift != null && current) a.shift!, ..._shifts];
    final t = totals(_offers, shifts, _entries, miles: s.miles, vehicle: s.vehicle, mileRate: s.mileRate, now: now, measuring: measuring, within: p);
    final bars = _bars(context, s, p, now, shifts, t.drove, measuring);
    final irs = s.currency == r'$' && s.miles; // ABD mil indirimi
    final mine = _shifts.where((x) => !x.start.isBefore(p.from)).toList(); // Dönem sınırını aşan vardiya iki dosyaya birden yazılmasın.
    final cur = s.currency, goal = _span == Span.week ? s.goalWeek : 0.0;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      SegmentedButton<Span>(showSelectedIcon: false, style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [for (final x in Span.values) ButtonSegment(value: x, label: Text('span.${x.name}'.tr(), maxLines: 1))], selected: {_span},
        onSelectionChanged: (v) { _span = v.first; move(periodOf(_span, now, startDay: s.weekStartDay, startHour: s.weekStartHour)); }),
      Row(children: [
        IconButton(tooltip: 'earn.prev'.tr(), icon: const Icon(Icons.chevron_left), onPressed: () => move(shiftPeriod(_span, p, -1, startDay: s.weekStartDay, startHour: s.weekStartHour))),
        Expanded(child: Text(_title(context, p), textAlign: TextAlign.center, style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
        IconButton(tooltip: 'earn.next'.tr(), icon: const Icon(Icons.chevron_right), onPressed: current ? null : () => move(shiftPeriod(_span, p, 1, startDay: s.weekStartDay, startHour: s.weekStartHour))),
      ]),
      Section(note: 'earn.note'.tr(args: ['${money(s.costPerDist, cur)}/${s.unit}']), children: [
        Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('earn.profit'.tr(), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
          Text(money(t.profit, cur), style: context.t.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          Text('earn.formula'.tr(args: [money(t.income, cur), money(t.vehicleCost, cur), money(t.otherExpenses, cur)]), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
          if (goal > 0) ...[const SizedBox(height: 12), LinearProgressIndicator(value: (t.income / goal).clamp(0, 1), minHeight: 10, borderRadius: BorderRadius.circular(5)), const SizedBox(height: 4), Text('earn.goal'.tr(args: [money(t.income, cur, digits: 0), money(goal, cur, digits: 0)]), style: context.t.bodySmall)],
          if (bars.any((b) => b.value != 0)) ...[const SizedBox(height: 14), Bars(bars, labelEvery: _span == Span.month ? 5 : 1, semantics: 'earn.profit'.tr())],
        ])),
        StatGrid([
          Stat('earn.income'.tr(), money(t.income, cur), sub: t.extraIncome > 0 ? 'earn.extra'.tr(args: [money(t.extraIncome, cur)]) : null),
          Stat('earn.perHour'.tr(), rateHour(t.perHour, cur), sub: duration(t.online)),
          Stat('earn.distance'.tr(), '${num1(t.distance)} ${s.unit}', sub: rateDist(t.perDist, cur, s.unit)),
          Stat('home.taken'.tr(), '${t.taken} / ${t.seen}', sub: 'home.taken.b'.tr()),
        ]),
      ]),
      Section(title: 'earn.entries'.tr(), trailing: _entries.isEmpty ? null : Builder(builder: (c) => IconButton(tooltip: 'export.entries'.tr(), icon: const Icon(Icons.ios_share), onPressed: () => shareEntries(c, _entries, cur))), note: t.vehicleExpenses > 0 ? 'earn.vehicleNote'.tr(args: [money(t.vehicleExpenses, cur)]) : null, children: [
        for (final e in _entries.take(20)) ListTile(
          leading: Icon(entryIcon(e)), title: Text(entryName(e)),
          subtitle: Text([DateFormat.MMMd(context.locale.toString()).format(e.time), if (e.note.isNotEmpty) e.note].join(' · ')),
          trailing: Text(money(e.kind == 'income' ? e.amount : -e.amount, cur), style: context.t.titleSmall?.copyWith(fontWeight: FontWeight.w700)), onTap: () => editEntry(context, a, e),
        ),
        Row(children: [
          Expanded(child: TextButton.icon(onPressed: () => editEntry(context, a, null, kind: 'expense'), icon: const Icon(Icons.remove_circle_outline), label: Text('earn.addExpense'.tr()))),
          Expanded(child: TextButton.icon(onPressed: () => editEntry(context, a, null, kind: 'income'), icon: const Icon(Icons.add_circle_outline), label: Text('earn.addIncome'.tr()))),
        ]),
      ]),
      Section(title: 'tax.title'.tr(), trailing: mine.isEmpty ? null : Builder(builder: (c) => IconButton(tooltip: 'export.mileage'.tr(), icon: const Icon(Icons.ios_share), onPressed: () => shareMileage(c, mine, s.mileRate, irs))),
        note: [(irs ? 'tax.note' : 'tax.note.other').tr(), if (irs && s.mileRate <= 0 && p.from.year > irsLatestYear) 'tax.old'.tr(args: ['$irsLatestYear'])].join(' '), children: [
        if (irs) Padding(padding: const EdgeInsets.all(16), child: Row(children: [
          Expanded(child: Text('tax.deduction'.tr(), style: context.t.bodyLarge)),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(t.deduction, cur), style: context.t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Text('${((s.mileRate > 0 ? s.mileRate : irsRate(current ? now : p.from)) * 100).toStringAsFixed(1).replaceAll('.0', '')}¢/mi', style: context.t.bodySmall),
          ]),
        ])),
        for (final x in _shifts.take(20)) ListTile(
          dense: true, leading: const Icon(Icons.route_outlined),
          title: Text('${num1(x.meters / (s.miles ? metersPerMile : 1000))} ${s.unit}  ·  ${duration(x.duration(now))}'),
          subtitle: Text('${DateFormat.MMMEd(context.locale.toString()).add_Hm().format(x.start)}${x.end == null ? '' : ' – ${DateFormat.Hm(context.locale.toString()).format(x.end!)}'}'),
          trailing: const Icon(Icons.edit_outlined, size: 20), onTap: () => editShift(context, a, x),
        ),
        ListTile(leading: const Icon(Icons.add), title: Text('tax.add'.tr()), onTap: () => editShift(context, a, null)),
      ]),
      ..._insights(context, s),
    ]);
  }

  /// Son 60 günün teklifleri: hangi saat, gün ve uygulama daha iyi ödüyor.
  List<Widget> _insights(BuildContext context, Settings s) {
    final use = _recent.where((o) => o.netHour != null && o.verdict != 'unsure').toList();
    if (use.length < 10) return [Section(title: 'ins.title'.tr(), children: [Padding(padding: const EdgeInsets.all(16), child: Text('ins.few'.tr(args: ['${use.length}'])))])];
    final l = context.locale.toString(), cur = s.currency;
    final hours = {for (final b in groupBy(use, (o) => '${o.time.hour}')) int.parse(b.key): b};
    final days = {for (final b in groupBy(use, (o) => '${o.time.weekday}')) int.parse(b.key): b};
    final apps = groupBy(use, (o) => o.platform)..sort((a, b) => b.netHour!.compareTo(a.netHour!));
    final areas = groupBy(use, (o) => areaOf(o.pickup)).where((b) => b.count >= 5).toList()..sort((a, b) => b.netHour!.compareTo(a.netHour!));
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String hour(int h) => h24 ? '$h' : DateFormat('ha', 'en').format(DateTime(2024, 1, 1, h)).toLowerCase().replaceAll('m', '');
    Widget table(List<Bucket> list, String Function(String) name) => Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Column(children: [
      for (final b in list.take(6)) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
        Expanded(child: Text(name(b.key), overflow: TextOverflow.ellipsis)),
        Text('ins.offers'.tr(args: ['${b.count}']), style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)), const SizedBox(width: 12),
        Text(rateHour(b.netHour, cur), style: const TextStyle(fontWeight: FontWeight.w800)),
      ])),
    ]));
    Widget head(String k) => Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: Text(k.tr(), style: context.t.titleSmall?.copyWith(fontWeight: FontWeight.w700)));
    return [Section(title: 'ins.title'.tr(), note: 'ins.note'.tr(args: ['${use.length}']), children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head('ins.hours'), Padding(padding: const EdgeInsets.all(16), child: Bars([for (var h = 0; h < 24; h++) (label: hour(h), value: hours[h]?.netHour ?? 0, text: '${rateHour(hours[h]?.netHour, cur)} · ${'ins.offers'.tr(args: ['${hours[h]?.count ?? 0}'])}')], labelEvery: 4, semantics: 'ins.hours'.tr()))]),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head('ins.days'), Padding(padding: const EdgeInsets.all(16), child: Bars([for (var d = 1; d <= 7; d++) (label: DateFormat.E(l).format(DateTime(2024, 1, d)), value: days[d]?.netHour ?? 0, text: '${rateHour(days[d]?.netHour, cur)} · ${'ins.offers'.tr(args: ['${days[d]?.count ?? 0}'])}')], semantics: 'ins.days'.tr()))]),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head('ins.apps'), table(apps, platformName)]),
      if (areas.isNotEmpty) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head('ins.areas'), table(areas, (k) => k)]),
    ])];
  }
}

IconData entryIcon(Entry e) => e.kind == 'income' ? Icons.add_circle_outline : switch (e.category) {
  'fuel' => Icons.local_gas_station_outlined, 'charging' => Icons.ev_station_outlined, 'maintenance' => Icons.build_outlined, 'insurance' => Icons.shield_outlined, 'carPayment' => Icons.directions_car_outlined,
  'toll' => Icons.toll_outlined, 'parking' => Icons.local_parking, 'wash' => Icons.local_car_wash_outlined, 'phone' => Icons.phone_iphone, 'food' => Icons.restaurant_outlined, _ => Icons.receipt_long_outlined,
};
String entryName(Entry e) => e.kind == 'income' ? 'inc.${e.category}'.tr() : 'exp.${e.category}'.tr();
const incomeCategories = ['cashTip', 'bonus', 'privateRide', 'other'];

Future<void> editEntry(BuildContext context, AppState a, Entry? e, {String kind = 'expense'}) async {
  final k = e?.kind ?? kind, cats = k == 'income' ? incomeCategories : expenseCategories;
  var cat = e?.category ?? cats.first;
  var time = e?.time ?? DateTime.now();
  String? bad;
  final amount = TextEditingController(text: e == null ? '' : plain(e.amount)), note = TextEditingController(text: e?.note ?? '');
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true, builder: (c) => StatefulBuilder(builder: (c, set) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
    child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text((k == 'income' ? 'earn.addIncome' : 'earn.addExpense').tr(), style: c.t.titleLarge?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 12),
      TextField(controller: amount, autofocus: e == null, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'earn.amount'.tr(), prefixText: '${a.s.currency} ', errorText: bad), onChanged: (_) { if (bad != null) set(() => bad = null); }), const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 4, children: [for (final x in cats) ChoiceChip(label: Text((k == 'income' ? 'inc.$x' : 'exp.$x').tr()), selected: x == cat, onSelected: (_) => set(() => cat = x))]), const SizedBox(height: 12),
      TextField(controller: note, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'earn.noteField'.tr())),
      ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event), title: Text(DateFormat.yMMMd(c.locale.toString()).format(time)), onTap: () async {
        final d = await showDatePicker(context: c, initialDate: time, firstDate: DateTime(2020), lastDate: DateTime.now());
        if (d != null) set(() => time = DateTime(d.year, d.month, d.day, 12));
      }),
      FilledButton(onPressed: () async {
        final v = parseNumber(amount.text);
        if (v == null || v <= 0) { set(() => bad = 'earn.badAmount'.tr()); return; }
        await a.store.saveEntry(Entry(e?.id ?? 'e${DateTime.now().microsecondsSinceEpoch}', k, cat, time, v, note.text.trim()));
        if (c.mounted) Navigator.pop(c);
        a.touch();
      }, child: Text('common.save'.tr())),
      if (e != null) TextButton(onPressed: () async { await a.store.deleteEntry(e.id); if (c.mounted) Navigator.pop(c); a.touch(); }, child: Text('common.delete'.tr(), style: const TextStyle(color: Tone.bad))),
    ])),
  )));
}

/// Unutulan ya da yanlış ölçülen yol elle düzeltilebilir; vergi kaydı eksik kalmaz.
Future<void> editShift(BuildContext context, AppState a, Shift? x) async {
  final miles = a.s.miles, k = miles ? metersPerMile : 1000.0;
  var start = x?.start ?? DateTime.now().subtract(const Duration(hours: 4)), end = x?.end ?? DateTime.now();
  String? bad;
  final dist = TextEditingController(text: x == null ? '' : plain(x.meters / k, digits: 1));
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true, builder: (c) => StatefulBuilder(builder: (c, set) {
    Future<DateTime?> pick(DateTime at) async {
      final d = await showDatePicker(context: c, initialDate: at, firstDate: DateTime(2020), lastDate: DateTime.now());
      if (d == null || !c.mounted) return null;
      final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(at));
      return t == null ? null : DateTime(d.year, d.month, d.day, t.hour, t.minute);
    }
    final f = DateFormat.yMMMd(c.locale.toString()).add_Hm();
    return Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom), child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('tax.shift'.tr(), style: c.t.titleLarge?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 12),
      TextField(controller: dist, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'earn.distance'.tr(), suffixText: a.s.unit, errorText: bad, errorMaxLines: 3)),
      ListTile(contentPadding: EdgeInsets.zero, title: Text('prof.from'.tr()), trailing: Text(f.format(start)), onTap: () async { final v = await pick(start); if (v != null) set(() => start = v); }),
      ListTile(contentPadding: EdgeInsets.zero, title: Text('prof.to'.tr()), trailing: Text(f.format(end)), onTap: () async { final v = await pick(end); if (v != null) set(() => end = v); }),
      FilledButton(onPressed: () async {
        final v = parseNumber(dist.text);
        if (v == null || v < 0 || !end.isAfter(start)) { set(() => bad = 'tax.bad'.tr()); return; }
        await a.store.saveShift(Shift(x?.id ?? 'm${DateTime.now().microsecondsSinceEpoch}', start, end, v * k, x == null ? a.s.costPerDist / k : x.cost));
        if (c.mounted) Navigator.pop(c);
        a.touch();
      }, child: Text('common.save'.tr())),
      if (x != null) TextButton(onPressed: () async { await a.store.deleteShift(x.id); if (c.mounted) Navigator.pop(c); a.touch(); }, child: Text('common.delete'.tr(), style: const TextStyle(color: Tone.bad))),
    ])));
  }));
}
