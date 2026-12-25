import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'export.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> toggleTaken(AppState a, Offer o) async { await a.store.setStatus(o.id, o.taken ? 'skipped' : 'accepted'); a.touch(); }

class OffersTab extends StatefulWidget {
  const OffersTab({super.key});
  @override
  State<OffersTab> createState() => _OffersTabState();
}

class _OffersTabState extends State<OffersTab> {
  String _range = 'week';
  String? _verdict, _platform;
  bool _taken = false;
  int _rev = -1, _show = 200, _load = 0;
  List<Offer> _all = [];
  List<String> _apps = [];
  final Set<String> _sel = {};
  bool _selecting = false;

  DateTime? _from;

  DateTime? _start(Settings s) => _range == 'all' ? null : periodOf(switch (_range) { 'day' => Span.day, 'week' => Span.week, _ => Span.month }, DateTime.now(), startDay: s.weekStartDay, startHour: s.weekStartHour).from;
  Future<void> _read(AppState a, DateTime? from) async {
    final n = ++_load;
    final (r, apps) = await (a.store.offers(from: from), a.store.platforms()).wait;
    if (mounted && n == _load) setState(() { _all = r; _apps = apps; });
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    final from = _start(a.s);
    if (_rev != a.revision || _from != from) { _rev = a.revision; _from = from; _read(a, from); }
    // Seçili uygulamanın bu dönemde teklifi yoksa süzgeç kendiliğinden kalkmaz; liste boş görünür ve nedeni bellidir.
    final platforms = [..._apps, if (_platform != null && !_apps.contains(_platform)) _platform!];
    final filtered = _verdict != null || _platform != null || _taken;
    final list = _all.where((o) => (_verdict == null || o.verdict == _verdict) && (_platform == null || o.platform == _platform) && (!_taken || o.taken)).toList();
    final day = DateFormat.MMMEd(context.locale.toString());
    void filter(VoidCallback f) => setState(() { f(); _show = 200; _sel.clear(); });
    void clear() => filter(() { _verdict = null; _platform = null; _taken = false; });
    final rows = <Object>[];
    String? last;
    for (final o in list.take(_show)) {
      final d = day.format(periodOf(Span.day, o.time, startHour: a.s.weekStartHour).from);
      if (d != last) { rows.add(d); last = d; }
      rows.add(o);
    }
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: SegmentedButton<String>(
        showSelectedIcon: false, style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [for (final r in ['day', 'week', 'month', 'all']) ButtonSegment(value: r, label: Text('range.$r'.tr(), maxLines: 1))],
        selected: {_range}, onSelectionChanged: (v) => filter(() => _range = v.first),
      )),
      // Uygulama ve karar ayrı satırlarda: tek satırda seçili düğme ekranın dışında kalıp listeyi gizlice daraltıyordu.
      if (platforms.length > 1 || _platform != null) SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Row(children: [
        ChoiceChip(label: Text('offers.allApps'.tr()), selected: _platform == null, onSelected: (_) => filter(() => _platform = null)),
        for (final p in platforms) Padding(padding: const EdgeInsets.only(left: 8), child: ChoiceChip(label: Text(platformName(p)), selected: _platform == p, onSelected: (on) => filter(() => _platform = on ? p : null))),
      ])),
      SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Row(children: [
        FilterChip(avatar: const Icon(Icons.local_taxi, size: 18), label: Text('offers.takenOnly'.tr()), selected: _taken, onSelected: (v) => filter(() => _taken = v)),
        for (final v in verdicts) Padding(padding: const EdgeInsets.only(left: 8), child: FilterChip(avatar: Icon(Tone.icon(v), size: 18, color: Tone.verdict(v)), label: Text('v.$v'.tr()), selected: _verdict == v, onSelected: (on) => filter(() => _verdict = on ? v : null))),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(20, 0, 8, 0), child: Row(children: [
        Expanded(child: Text(_selecting ? 'offers.selected'.tr(args: ['${_sel.length}']) : 'offers.count'.tr(args: ['${list.length}', '${list.where((o) => o.taken).length}']), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant))),
        if (_selecting) ...[
          IconButton(tooltip: 'offers.selectAll'.tr(), icon: const Icon(Icons.select_all), onPressed: () => setState(() => _sel.length == list.length ? _sel.clear() : _sel.addAll(list.map((o) => o.id)))),
          IconButton(tooltip: 'common.delete'.tr(), icon: const Icon(Icons.delete_outline), onPressed: _sel.isEmpty ? null : () async {
            if (!await confirm(context, 'offers.delete.t'.tr(args: ['${_sel.length}']), 'offers.delete.b'.tr(), 'common.delete'.tr())) return;
            await a.store.deleteOffers(_all.where((o) => _sel.contains(o.id)));
            setState(() { _sel.clear(); _selecting = false; });
            a.touch();
          }),
          IconButton(tooltip: 'common.cancel'.tr(), icon: const Icon(Icons.close), onPressed: () => setState(() { _selecting = false; _sel.clear(); })),
        ] else ...[
          if (filtered && list.isNotEmpty) IconButton(tooltip: 'offers.clear'.tr(), icon: const Icon(Icons.filter_alt_off_outlined), onPressed: clear),
          IconButton(tooltip: 'offers.add'.tr(), icon: const Icon(Icons.add), onPressed: () => addTrip(context, a)),
          IconButton(tooltip: 'offers.select'.tr(), icon: const Icon(Icons.checklist), onPressed: list.isEmpty ? null : () => setState(() => _selecting = true)),
          Builder(builder: (c) => IconButton(tooltip: 'export.offers'.tr(), icon: const Icon(Icons.ios_share), onPressed: list.isEmpty ? null : () => shareOffers(c, list))),
        ],
      ])),
      Expanded(child: list.isEmpty
          ? ListView(children: [
              Empty(Icons.list_alt, 'offers.empty'.tr(), 'offers.empty.b'.tr()),
              if (filtered) Center(child: OutlinedButton.icon(onPressed: clear, icon: const Icon(Icons.filter_alt_off_outlined), label: Text('offers.clear'.tr()))),
            ])
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 32), itemCount: rows.length + (list.length > _show ? 1 : 0),
              itemBuilder: (c, i) {
                if (i >= rows.length) return Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(onPressed: () => setState(() => _show += 200), child: Text('offers.more'.tr())));
                final r = rows[i];
                if (r is String) return Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 4), child: Text(r, style: context.t.titleSmall?.copyWith(fontWeight: FontWeight.w700)));
                final o = r as Offer;
                void pick() => setState(() => _sel.contains(o.id) ? _sel.remove(o.id) : _sel.add(o.id));
                return Padding(padding: const EdgeInsets.fromLTRB(16, 3, 16, 3), child: Card(child: OfferTile(o,
                  selected: _selecting ? _sel.contains(o.id) : null,
                  onTap: _selecting ? pick : () => context.go(OfferPage(o.id)),
                  onLongPress: () { setState(() => _selecting = true); if (!_sel.contains(o.id)) pick(); },
                  onToggle: () => toggleTaken(a, o),
                )));
              },
            )),
    ]);
  }
}

/// Okunamayan ya da telefonsuz alınan iş elle eklenir; kazanç ve saatlik kâr eksik kalmaz.
Future<void> addTrip(BuildContext context, AppState a) async {
  final s = a.s;
  var app = 'uber', time = DateTime.now().subtract(const Duration(minutes: 30));
  String? bad;
  final fare = TextEditingController(), mins = TextEditingController(), dist = TextEditingController();
  const number = TextInputType.numberWithOptions(decimal: true);
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true, builder: (c) => StatefulBuilder(builder: (c, set) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
    child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('offers.add'.tr(), style: c.t.titleLarge?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: app, isExpanded: true, decoration: InputDecoration(labelText: 'offers.app'.tr()), items: [for (final k in [...platformNames.keys, 'other']) DropdownMenuItem(value: k, child: Text(platformName(k)))], onChanged: (v) => app = v!), const SizedBox(height: 12),
      TextField(controller: fare, keyboardType: number, decoration: InputDecoration(labelText: 'offers.earned'.tr(), prefixText: '${s.currency} ', errorText: bad), onChanged: (_) { if (bad != null) set(() => bad = null); }), const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(controller: mins, keyboardType: number, decoration: InputDecoration(labelText: 'offers.time'.tr(), suffixText: 'unit.min'.tr()))), const SizedBox(width: 12),
        Expanded(child: TextField(controller: dist, keyboardType: number, decoration: InputDecoration(labelText: 'earn.distance'.tr(), suffixText: s.unit))),
      ]),
      ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event), title: Text(c.stamp(time, day: DateFormat.yMMMd(c.locale.toString()))), onTap: () async {
        final d = await showDatePicker(context: c, initialDate: time, firstDate: DateTime(2020), lastDate: DateTime.now());
        if (d == null || !c.mounted) return;
        final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(time));
        if (t != null) set(() => time = DateTime(d.year, d.month, d.day, t.hour, t.minute));
      }),
      FilledButton(onPressed: () async {
        final f = parseNumber(fare.text), m = parseNumber(mins.text), w = parseNumber(dist.text);
        if (f == null || f <= 0) { set(() => bad = 'earn.badAmount'.tr()); return; }
        final p = s.profileAt(time), cost = (w ?? 0) * s.costPerDist, net = f - cost;
        double? per(double v, double? by, [double k = 1]) => by == null || by <= 0 ? null : v / by * k;
        await a.store.addOffer({
          'id': 'h${DateTime.now().microsecondsSinceEpoch}', 'ts': time.millisecondsSinceEpoch, 'platform': app, 'kind': 'ride', 'currency': s.currency, 'fare': f, 'tip': 0, 'totalMin': m, 'totalDist': w, 'unit': s.unit, 'multiStop': 0,
          'cost': cost, 'net': net, 'grossHour': per(f, m, 60), 'grossDist': per(f, w), 'netHour': per(net, m, 60), 'netDist': per(net, w),
          'verdict': gradeOf(p.rules, hour: per(p.rules.net ? net : f, m, 60), dist: per(p.rules.net ? net : f, w)), 'reasons': '[]', 'profile': p.label, 'source': 'manual', 'status': 'accepted',
        });
        if (c.mounted) Navigator.pop(c);
        a.touch();
      }, child: Text('common.save'.tr())),
    ])),
  )));
}

class OfferPage extends StatefulWidget {
  final String id;
  const OfferPage(this.id, {super.key});
  @override
  State<OfferPage> createState() => _OfferPageState();
}

class _OfferPageState extends State<OfferPage> {
  Offer? _o;
  File? _shot;
  int _rev = -1;

  Future<void> _read(AppState a) async {
    final r = await a.store.db.query('offers', where: 'id = ?', whereArgs: [widget.id]);
    final o = r.isEmpty ? null : Offer(r.first);
    var f = await Store.shotFile(o?.shot);
    if (f != null && !await f.exists()) f = null;
    if (mounted) setState(() { _o = o; _shot = f; });
  }

  Future<void> _map(String address) async {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final q = Uri.encodeComponent(address);
    try {
      await launchUrl(Uri.parse(ios ? 'https://maps.apple.com/?q=$q' : 'geo:0,0?q=$q'), mode: LaunchMode.externalApplication);
    } catch (_) { if (mounted) context.toast('offers.noMap'.tr()); }
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    if (_rev != a.revision) { _rev = a.revision; _read(a); }
    final o = _o;
    if (o == null) return Scaffold(appBar: AppBar());
    Widget row(String k, String? v) => v == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Flexible(child: Text(k.tr(), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant))), const SizedBox(width: 12), Flexible(child: Text(v, textAlign: TextAlign.end, style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w700)))]));
    String? leg(double? m, double? d) { final p = [if (m != null) '${m.round()} ${'unit.min'.tr()}', if (d != null) '${num1(d)} ${o.unit}']; return p.isEmpty ? null : p.join(' · '); }
    return Page(
      title: '${platformName(o.platform)} · ${context.stamp(o.time)}',
      actions: [IconButton(tooltip: 'common.delete'.tr(), icon: const Icon(Icons.delete_outline), onPressed: () async {
        if (!await confirm(context, 'offers.delete.t'.tr(args: ['1']), 'offers.delete.b'.tr(), 'common.delete'.tr())) return;
        await a.store.deleteOffers([o]);
        if (context.mounted) Navigator.pop(context);
        a.touch();
      })],
      children: [
        Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          VerdictBadge(o.verdict, size: 18), const SizedBox(height: 10),
          Text(money(o.fare, o.currency), style: context.t.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          if (o.product != null) Text(o.product!, style: context.t.bodyLarge),
          for (final r in o.reasons) Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Icon(Icons.arrow_right, color: Tone.verdict(o.verdict)), Expanded(child: Text(reasonText(r)))])),
        ]))),
        const SizedBox(height: 16),
        Section(title: 'offers.work'.tr(), children: [
          SwitchListTile(title: Text('offers.taken'.tr()), subtitle: o.status == 'auto' ? Text('offers.auto'.tr()) : null, value: o.taken, onChanged: (_) => toggleTaken(a, o)),
          if (o.taken) ListTile(title: Text('offers.earned'.tr()), subtitle: Text('offers.earned.b'.tr()), trailing: Text(money(o.income, o.currency), style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w800)), onTap: () async {
            final v = await askNumber(context, 'offers.earned'.tr(), o.income);
            if (v != null && v >= 0) { await a.store.setEarned(o.id, v); a.touch(); }
          }),
        ]),
        Section(title: 'offers.math'.tr(), children: [
          row('offers.fare', money(o.fare, o.currency)),
          if (o.tip > 0) row('offers.tip', '+${money(o.tip, o.currency)}'),
          row('offers.cost', money(-o.cost, o.currency)),
          row('offers.net', money(o.net, o.currency)),
          row('offers.netHour', rateHour(o.netHour, o.currency)),
          row('offers.netDist', rateDist(o.netDist, o.currency, o.unit)),
          row('offers.grossHour', rateHour(o.grossHour, o.currency)),
          row('offers.grossDist', rateDist(o.grossDist, o.currency, o.unit)),
        ]),
        Section(title: 'offers.route'.tr(), children: [
          if (leg(o.pickupMin, o.pickupDist) != null) row('offers.toPickup', leg(o.pickupMin, o.pickupDist)),
          row('offers.total', leg(o.totalMin, o.totalDist) ?? '–'),
          if (o.rating != null) row('offers.rating', '★ ${o.rating!.toStringAsFixed(2)}'),
          if (o.multiStop) ListTile(leading: const Icon(Icons.alt_route), title: Text('r.stopsInfo'.tr())),
          for (final (icon, v) in [(Icons.trip_origin, o.pickup), (Icons.place, o.drop)]) if (v != null) ListTile(leading: Icon(icon), title: Text(v), trailing: const Icon(Icons.map_outlined), onTap: () => _map(v)),
        ]),
        if ((o.row['text'] as String? ?? '').isNotEmpty) Card(clipBehavior: Clip.antiAlias, margin: const EdgeInsets.only(bottom: 16), child: ExpansionTile(
          shape: const Border(), title: Text('offers.text'.tr()), subtitle: Text('offers.text.b'.tr()), childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16), expandedAlignment: Alignment.centerLeft,
          children: [SelectableText(o.row['text'] as String, style: context.t.bodyMedium)],
        )),
        if (_shot != null) Section(title: 'offers.shot'.tr(), children: [InkWell(
          onTap: () => context.go(Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white), body: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(_shot!))))),
          child: SizedBox(height: 260, child: Image.file(_shot!, fit: BoxFit.cover, alignment: Alignment.bottomCenter)),
        )]),
      ],
    );
  }
}
