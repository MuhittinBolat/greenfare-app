import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'widgets.dart';

String clock(BuildContext c, int m) => MaterialLocalizations.of(c).formatTimeOfDay(TimeOfDay(hour: m ~/ 60 % 24, minute: m % 60), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(c));
String dayName(BuildContext c, int d) => DateFormat.E(c.locale.toString()).format(DateTime(2024, 1, d)); // 1 Ocak 2024 pazartesi
String scheduleText(BuildContext c, Schedule s) => '${s.days.length == 7 ? 'prof.everyDay'.tr() : s.days.map((d) => dayName(c, d)).join(', ')} · ${clock(c, s.from)}–${clock(c, s.to)}';

class ProfilesPage extends StatelessWidget {
  const ProfilesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    return Page(title: 'prof.title'.tr(), children: [
      Section(children: [
        for (final p in s.profiles) ListTile(
          leading: IconButton(tooltip: 'prof.use'.tr(), icon: Icon(p.id == s.activeProfile ? Icons.radio_button_checked : Icons.radio_button_off), onPressed: () => a.update((s) => s.activeProfile = p.id)),
          title: Text(p.label), trailing: const Icon(Icons.chevron_right),
          subtitle: Text(['ob.target.line'.tr(args: [rateHour(p.rules.hourGood, s.currency), rateDist(p.rules.distGood, s.currency, s.unit)]), if (p.schedule != null) scheduleText(context, p.schedule!)].join('\n')),
          onTap: () => context.go(ProfilePage(p.id)),
        ),
        ListTile(leading: const Icon(Icons.add), title: Text('prof.add'.tr()), subtitle: Text('prof.add.b'.tr()), onTap: () async {
          final n = await askText(context, 'prof.name'.tr(), hint: 'prof.name.hint'.tr());
          if (n == null || n.isEmpty) return;
          final p = Profile('p${DateTime.now().millisecondsSinceEpoch}', n, Rules.fromJson(jsonDecode(jsonEncode(s.profile.rules.toJson()))));
          await a.update((s) => s.profiles.add(p));
          if (context.mounted) context.go(ProfilePage(p.id));
        }),
      ]),
      Section(note: 'prof.auto.b'.tr(), children: [SwitchRow(title: 'prof.auto'.tr(), value: s.autoProfile, onChanged: (v) => a.update((s) => s.autoProfile = v))]),
    ]);
  }
}

class ProfilePage extends StatelessWidget {
  final String id;
  const ProfilePage(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    final p = s.profiles.where((p) => p.id == id).firstOrNull;
    if (p == null) return const Scaffold();
    final r = p.rules, cur = s.currency, u = s.unit, mi = s.miles;
    void set(void Function() f) => a.update((_) => f());
    String hour(double v) => rateHour(v, cur);
    String dist(double v) => rateDist(v, cur, u);
    final off = 'common.off'.tr(), k = moneyScale(cur), big = k >= 5;
    return Page(title: p.label, actions: [
      IconButton(tooltip: 'common.rename'.tr(), icon: const Icon(Icons.edit_outlined), onPressed: () async { final n = await askText(context, 'prof.name'.tr(), value: p.label); if (n != null && n.isNotEmpty) set(() => p.name = n); }),
      if (s.profiles.length > 1) IconButton(tooltip: 'common.delete'.tr(), icon: const Icon(Icons.delete_outline), onPressed: () async {
        if (!await confirm(context, 'prof.delete'.tr(), p.label, 'common.delete'.tr())) return;
        if (context.mounted) Navigator.pop(context);
        a.update((s) { s.profiles.remove(p); if (s.activeProfile == id) s.activeProfile = s.profiles.first.id; });
      }),
    ], children: [
      Section(title: 'rule.money'.tr(), note: (r.net ? 'rule.net.b' : 'rule.gross.b').tr(), children: [
        SwitchRow(title: 'rule.useHour'.tr(), value: r.useHour, onChanged: (v) => set(() { r.useHour = v; if (!v) r.useDist = true; })),
        if (r.useHour) NumberRow(title: 'rule.hourGood'.tr(), value: r.hourGood, min: 1, max: 80 * k, step: big ? 5 : 1, format: hour, onChanged: (v) => set(() { r.hourGood = v; if (r.hourOk > v) r.hourOk = v; })),
        if (r.useHour) NumberRow(title: 'rule.hourOk'.tr(), value: r.hourOk, min: 0, max: 80 * k, step: big ? 5 : 1, format: hour, onChanged: (v) => set(() { r.hourOk = v; if (r.hourGood < v) r.hourGood = v; })),
        SwitchRow(title: 'rule.useDist'.tr(args: [u]), value: r.useDist, onChanged: (v) => set(() { r.useDist = v; if (!v) r.useHour = true; })),
        if (r.useDist) NumberRow(title: 'rule.distGood'.tr(), value: r.distGood, min: .1, max: 5 * k, step: big ? .5 : .05, format: dist, onChanged: (v) => set(() { r.distGood = v; if (r.distOk > v) r.distOk = v; })),
        if (r.useDist) NumberRow(title: 'rule.distOk'.tr(), value: r.distOk, min: 0, max: 5 * k, step: big ? .5 : .05, format: dist, onChanged: (v) => set(() { r.distOk = v; if (r.distGood < v) r.distGood = v; })),
        if (r.useHour && r.useDist) ChoiceRow<bool>(title: 'rule.match'.tr(), help: 'rule.match.b'.tr(), value: r.matchAll, options: {true: 'rule.all'.tr(), false: 'rule.any'.tr()}, onChanged: (v) => set(() => r.matchAll = v)),
        ChoiceRow<bool>(title: 'rule.compare'.tr(), value: r.net, options: {true: 'rule.net'.tr(), false: 'rule.gross'.tr()}, onChanged: (v) => set(() => r.net = v)),
        ListTile(leading: const Icon(Icons.auto_awesome), title: Text('rule.suggest'.tr()), subtitle: Text('rule.suggest.b'.tr()), onTap: () => _suggest(context, a, p)),
      ]),
      Section(title: 'rule.limits'.tr(), note: 'rule.limits.b'.tr(), children: [
        NumberRow(title: 'rule.minFare'.tr(), value: r.minFare, min: 0, max: 30 * k, step: big ? 5 : .5, zero: off, format: (v) => money(v, cur), onChanged: (v) => set(() => r.minFare = v)),
        NumberRow(title: 'rule.maxPickupDist'.tr(), value: r.maxPickupDist, min: 0, max: mi ? 20 : 30, step: .5, zero: off, format: (v) => '${num1(v)} $u', onChanged: (v) => set(() => r.maxPickupDist = v)),
        NumberRow(title: 'rule.maxPickupMin'.tr(), value: r.maxPickupMin, min: 0, max: 40, step: 1, zero: off, format: (v) => '${num1(v)} ${'unit.min'.tr()}', onChanged: (v) => set(() => r.maxPickupMin = v)),
        NumberRow(title: 'rule.maxTotalMin'.tr(), value: r.maxTotalMin, min: 0, max: 180, step: 5, zero: off, format: (v) => '${num1(v)} ${'unit.min'.tr()}', onChanged: (v) => set(() => r.maxTotalMin = v)),
        NumberRow(title: 'rule.minRating'.tr(), value: r.minRating, min: 0, max: 5, step: .05, zero: off, format: (v) => '★ ${v.toStringAsFixed(2)}', onChanged: (v) => set(() => r.minRating = v < 3 ? (v > r.minRating ? 4 : 0) : v)),
        SwitchRow(title: 'rule.multi'.tr(), help: 'rule.multi.b'.tr(), value: r.rejectMultiStop, onChanged: (v) => set(() => r.rejectMultiStop = v)),
      ]),
      _Words('rule.avoid', r.avoid, (l) => set(() => r.avoid = l)),
      _Words('rule.prefer', r.prefer, (l) => set(() => r.prefer = l)),
      Section(title: 'rule.perApp'.tr(), note: 'rule.perApp.b'.tr(), children: [
        for (final e in r.platforms.entries) ListTile(
          title: Text(platformName(e.key)), trailing: const Icon(Icons.chevron_right),
          subtitle: Text([if (e.value['hourGood'] != null) hour(e.value['hourGood']!), if (e.value['distGood'] != null) dist(e.value['distGood']!), if (e.value['minFare'] != null) '${'rule.minFare'.tr()}: ${money(e.value['minFare']!, cur)}'].join(' · ')),
          onTap: () => context.go(_PlatformPage(id, e.key)),
        ),
        ListTile(leading: const Icon(Icons.add), title: Text('rule.perApp.add'.tr()), onTap: () async {
          final free = platformNames.keys.where((k) => !r.platforms.containsKey(k)).toList();
          final k = await showModalBottomSheet<String>(context: context, showDragHandle: true, isScrollControlled: true, builder: (c) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7), child: ListView(shrinkWrap: true, children: [for (final k in free) ListTile(title: Text(platformName(k)), onTap: () => Navigator.pop(c, k))])));
          if (k == null) return;
          set(() => r.platforms[k] = {'hourGood': r.hourGood, 'hourOk': r.hourOk, 'distGood': r.distGood, 'distOk': r.distOk, 'minFare': r.minFare});
          if (context.mounted) context.go(_PlatformPage(id, k));
        }),
      ]),
      Section(title: 'prof.schedule'.tr(), note: p.schedule != null && !s.autoProfile ? 'prof.schedule.off'.tr() : 'prof.schedule.b'.tr(), children: [
        SwitchRow(title: 'prof.schedule.on'.tr(), value: p.schedule != null, onChanged: (v) => a.update((s) { p.schedule = v ? Schedule([1, 2, 3, 4, 5], 7 * 60, 10 * 60) : null; if (v) s.autoProfile = true; })),
        if (p.schedule != null) ...[
          Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 6, runSpacing: 4, children: [for (var d = 1; d <= 7; d++) FilterChip(label: Text(dayName(context, d)), selected: p.schedule!.days.contains(d), onSelected: (on) => set(() { final l = p.schedule!.days; if (on) { l..add(d)..sort(); } else if (l.length > 1) { l.remove(d); } }))])),
          for (final from in [true, false]) ListTile(title: Text((from ? 'prof.from' : 'prof.to').tr()), trailing: Text(clock(context, from ? p.schedule!.from : p.schedule!.to), style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)), onTap: () async {
            final m = from ? p.schedule!.from : p.schedule!.to;
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60 % 24, minute: m % 60));
            if (t != null) set(() { final v = t.hour * 60 + t.minute; if (from) { p.schedule!.from = v; } else { p.schedule!.to = v; } });
          }),
        ],
      ]),
    ]);
  }

  Future<void> _suggest(BuildContext context, AppState a, Profile p) async {
    final since = DateTime.now().subtract(const Duration(days: 30));
    final g = suggestTargets(await a.store.offers(from: since), net: p.rules.net, unit: a.s.unit);
    if (!context.mounted) return;
    if (g == null) { context.toast('rule.suggest.few'.tr()); return; }
    final cur = a.s.currency;
    if (await confirm(context, 'rule.suggest'.tr(), 'rule.suggest.r'.tr(args: [rateHour(g.hourGood, cur), rateDist(g.distGood, cur, a.s.unit), rateHour(g.hourOk, cur), rateDist(g.distOk, cur, a.s.unit)]), 'common.apply'.tr(), danger: false)) {
      a.update((_) { p.rules..hourGood = g.hourGood..hourOk = g.hourOk..distGood = g.distGood..distOk = g.distOk; });
    }
  }
}

class _Words extends StatelessWidget {
  final String k;
  final List<String> words;
  final ValueChanged<List<String>> onChanged;
  const _Words(this.k, this.words, this.onChanged);
  @override
  Widget build(BuildContext context) => Section(title: k.tr(), note: '$k.b'.tr(), children: [
    Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, runSpacing: 4, children: [
      for (final w in words) InputChip(label: Text(w), onDeleted: () => onChanged([...words]..remove(w))),
      ActionChip(avatar: const Icon(Icons.add, size: 18), label: Text('common.add'.tr()), onPressed: () async {
        final w = await askText(context, k.tr(), hint: 'rule.word.hint'.tr());
        // Tek harf her adreste geçer; bütün teklifleri kırmızı yapardı.
        if (w != null && w.length >= 2 && !words.contains(w)) onChanged([...words, w]);
      }),
    ])),
  ]);
}

class _PlatformPage extends StatelessWidget {
  final String id, platform;
  const _PlatformPage(this.id, this.platform);
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    final r = s.profiles.where((p) => p.id == id).firstOrNull?.rules;
    final m = r?.platforms[platform];
    if (r == null || m == null) return const Scaffold();
    final scale = moneyScale(s.currency), big = scale >= 5;
    double v(String k) => m[k] ?? r.toJson()[k] as double;
    void set(String k, double x) => a.update((_) {
      m[k] = x;
      if (k == 'hourGood' && v('hourOk') > x) m['hourOk'] = x;
      if (k == 'hourOk' && v('hourGood') < x) m['hourGood'] = x;
      if (k == 'distGood' && v('distOk') > x) m['distOk'] = x;
      if (k == 'distOk' && v('distGood') < x) m['distGood'] = x;
    });
    return Page(title: platformName(platform), actions: [IconButton(tooltip: 'common.delete'.tr(), icon: const Icon(Icons.delete_outline), onPressed: () { Navigator.pop(context); a.update((_) => r.platforms.remove(platform)); })], children: [
      Section(children: [
        if (r.useHour) for (final k in ['hourGood', 'hourOk']) NumberRow(title: 'rule.$k'.tr(), value: v(k), min: 0, max: 80 * scale, step: big ? 5 : 1, format: (x) => rateHour(x, s.currency), onChanged: (x) => set(k, x)),
        if (r.useDist) for (final k in ['distGood', 'distOk']) NumberRow(title: 'rule.$k'.tr(), value: v(k), min: 0, max: 5 * scale, step: big ? .5 : .05, format: (x) => rateDist(x, s.currency, s.unit), onChanged: (x) => set(k, x)),
        NumberRow(title: 'rule.minFare'.tr(), value: v('minFare'), min: 0, max: 30 * scale, step: big ? 5 : .5, zero: 'common.off'.tr(), format: (x) => money(x, s.currency), onChanged: (x) => set('minFare', x)),
      ]),
    ]);
  }
}
