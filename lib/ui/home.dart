import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'offers.dart';
import 'profiles.dart';
import 'setup.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeTab extends StatefulWidget {
  final VoidCallback onAllOffers;
  const HomeTab({super.key, required this.onAllOffers});
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  int _rev = -1;
  DateTime? _day;
  List<Offer> _offers = [];
  List<Shift> _shifts = [];
  List<Entry> _entries = [];
  bool _starting = false;

  Future<void> _load(AppState a, Period p) async {
    final r = await (a.store.offers(from: p.from, to: p.to), a.store.shifts(from: p.from, to: p.to), a.store.entries(from: p.from, to: p.to)).wait;
    if (mounted) setState(() { _offers = r.$1; _shifts = r.$2; _entries = r.$3; });
  }

  Future<void> _start(AppState a) async {
    if (!a.isIOS) {
      if (!await askConsent(context)) return;
      final need = a.s.reader == 'capture' ? 'overlay' : 'accessibility';
      if (!a.ok(need)) { await a.native.open(need); return; }
    }
    if (!mounted) return;
    setState(() => _starting = true);
    final ok = await a.startShift();
    if (mounted) setState(() => _starting = false);
    if (!ok && mounted) context.toast('home.notStarted'.tr());
    if (ok && a.isIOS && !a.ok('captureRunning') && mounted) await startBroadcast(context, a);
  }

  /// Saate bağlı profil devredeyken başka profil seçmek ancak otomatik geçiş kapanınca işe yarar.
  void _pick(AppState a, Profile p) {
    a.update((s) => s.activeProfile = p.id);
    if (a.s.profileAt(DateTime.now()).id == p.id) return;
    a.update((s) => s.autoProfile = false);
    context.toast('home.autoOff'.tr());
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s, now = DateTime.now();
    final today = periodOf(Span.day, now, startDay: s.weekStartDay, startHour: s.weekStartHour);
    if (_rev != a.revision || _day != today.from) { _rev = a.revision; _day = today.from; _load(a, today); }
    final live = a.shift;
    final t = totals(_offers, [..._shifts, ?live], _entries, miles: s.miles, vehicle: s.vehicle, mileRate: s.mileRate, now: now, within: today, measuring: s.mileage && a.ok('location'));
    final on = live != null;
    final running = on && a.readerReady;
    final color = !on ? Tone.cardOff : running ? Tone.cardOn : Tone.cardWait;
    final active = s.profileAt(now), capture = !a.isIOS && s.reader == 'capture';
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      Card(
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(padding: const EdgeInsets.all(20), child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(!on ? Icons.power_settings_new : running ? Icons.radar : Icons.warning_amber_rounded, color: Colors.white, size: 30), const SizedBox(width: 12),
            Expanded(child: Text((!on ? 'home.off' : running ? 'home.on' : 'home.waiting').tr(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
            if (on) Text(duration(live.duration(now)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          Text((!on ? 'home.off.b' : running ? 'home.on.b' : a.isIOS ? 'home.waiting.ios' : capture && !a.ok('captureRunning') ? 'home.waiting.capture' : 'home.waiting.b').tr()),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: on ? Tone.bad : Tone.cardOff, minimumSize: const Size(64, 56)),
            onPressed: _starting ? null : () => on ? a.stopShift() : _start(a),
            child: Text((on ? 'home.stop' : 'home.start').tr(), style: const TextStyle(fontSize: 18)),
          ),
          if (on && capture && !a.ok('captureRunning')) Padding(padding: const EdgeInsets.only(top: 10), child: _Ghost(Icons.screen_share_outlined, 'home.broadcast', _starting ? null : () => _start(a))),
          if (on && a.isIOS) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
            if (!a.ok('captureRunning')) Expanded(child: _Ghost(Icons.screen_share_outlined, 'home.broadcast', () => startBroadcast(context, a))),
            if (!a.ok('captureRunning') && a.ok('hudSupported')) const SizedBox(width: 10),
            if (a.ok('hudSupported')) Expanded(child: _Ghost(Icons.picture_in_picture_alt, 'home.card', () => a.native.openHud())),
          ])),
        ]))),
      ),
      const SizedBox(height: 14),
      if (a.problems.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: Card(child: Column(children: setupRows(context, a).whereType<SetupRow>().where((r) => !r.ok && !r.optional).toList()))),
      Text('home.profile'.tr(), style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final p in s.profiles) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(p.label), selected: p.id == active.id, onSelected: (_) => p.id == active.id ? context.go(ProfilePage(p.id)) : _pick(a, p))),
        ActionChip(avatar: const Icon(Icons.tune, size: 18), label: Text('home.edit'.tr()), onPressed: () => context.go(const ProfilesPage())),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 14), child: Text([
        'ob.target.line'.tr(args: [rateHour(active.rules.hourGood, s.currency), rateDist(active.rules.distGood, s.currency, s.unit)]),
        if (s.autoProfile) 'home.auto'.tr(),
      ].join(' · '), style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant))),
      Section(title: 'home.today'.tr(), children: [
        if (s.goalDay > 0) Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(money(t.income, s.currency), style: context.t.headlineMedium?.copyWith(fontWeight: FontWeight.w800))),
            Text('home.goal'.tr(args: [money(s.goalDay, s.currency, digits: 0)]), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
          ]),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: (t.income / s.goalDay).clamp(0, 1), minHeight: 10, borderRadius: BorderRadius.circular(5)),
        ])),
        StatGrid([
          if (s.goalDay <= 0) Stat('earn.income'.tr(), money(t.income, s.currency)),
          Stat('earn.profit'.tr(), money(t.profit, s.currency), sub: 'earn.profit.b'.tr()),
          Stat('earn.perHour'.tr(), rateHour(t.perHour, s.currency), sub: duration(t.online)),
          Stat('earn.distance'.tr(), '${num1(t.distance)} ${s.unit}'),
          Stat('home.taken'.tr(), '${t.taken} / ${t.seen}', sub: 'home.taken.b'.tr()),
        ]),
      ]),
      Section(
        title: 'home.last'.tr(),
        trailing: _offers.isEmpty ? null : TextButton(onPressed: widget.onAllOffers, child: Text('home.all'.tr())),
        children: _offers.isEmpty
            ? [Empty(Icons.local_taxi_outlined, 'home.empty'.tr(), (on ? 'home.empty.on' : 'home.empty.off').tr())]
            : [for (final o in _offers.take(5)) OfferTile(o, onTap: () => context.go(OfferPage(o.id)), onToggle: () => toggleTaken(a, o))],
      ),
    ]);
  }
}

class _Ghost extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Ghost(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70), padding: const EdgeInsets.symmetric(horizontal: 8)),
    onPressed: onTap, icon: Icon(icon, size: 20), label: Text(label.tr(), textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 14)),
  );
}
