import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'export.dart';
import 'profiles.dart';
import 'setup.dart';
import 'theme.dart';
import 'vehicles.dart';
import 'widgets.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    Widget link(IconData i, String k, String? sub, Widget page) => ListTile(leading: Icon(i), title: Text(k.tr()), subtitle: sub == null ? null : Text(sub), trailing: const Icon(Icons.chevron_right), onTap: () => context.go(page));
    final bad = a.problems.length;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      Section(children: [
        ListTile(leading: Icon(bad == 0 ? Icons.check_circle : Icons.error, color: bad == 0 ? Tone.good : Tone.fair), title: Text('health.title'.tr()), subtitle: Text(bad == 0 ? 'health.allOk'.tr() : 'health.some'.tr(args: ['$bad'])), trailing: const Icon(Icons.chevron_right), onTap: () => context.go(const HealthPage())),
      ]),
      Section(title: 'set.decision'.tr(), children: [
        link(Icons.tune, 'prof.title', s.profile.label, const ProfilesPage()),
        link(Icons.directions_car_outlined, 'set.vehicles', '${s.vehicle.label} · ${money(s.costPerDist, s.currency)}/${s.unit}', const VehiclesPage()),
        link(Icons.hourglass_bottom, 'set.hidden', 'set.hidden.b'.tr(), const _HiddenPage()),
        link(Icons.apps, 'set.apps', s.disabledPlatforms.isEmpty ? 'set.apps.all'.tr() : 'set.apps.some'.tr(args: ['${platformNames.length - s.disabledPlatforms.length}', '${platformNames.length}']), const _AppsPage()),
      ]),
      Section(title: 'set.alert'.tr(), children: [
        link(Icons.picture_in_picture_alt, 'set.card', null, const _CardPage()),
        link(Icons.volume_up_outlined, 'set.voice', 'voice.mode.${s.sound}'.tr(), const _VoicePage()),
      ]),
      Section(title: 'set.records'.tr(), children: [
        link(Icons.route_outlined, 'set.work', 'set.work.b'.tr(), const _WorkPage()),
        link(Icons.storage_outlined, 'set.storage', 'set.storage.b'.tr(), const _StoragePage()),
      ]),
      Section(title: 'set.general'.tr(), children: [
        const LanguageRow(), const UnitRow(), const CurrencyRow(),
        ChoiceRow<String>(title: 'set.theme'.tr(), value: s.theme, options: {for (final t in ['system', 'light', 'dark']) t: 'set.theme.$t'.tr()}, onChanged: (v) => a.update((s) => s.theme = v)),
        link(Icons.info_outline, 'about.title', null, const AboutPage()),
      ]),
    ]);
  }
}

class _HiddenPage extends StatelessWidget {
  const _HiddenPage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s, off = 'common.off'.tr();
    return Page(title: 'set.hidden'.tr(), children: [
      Section(note: 'hidden.note'.tr(), children: [
        NumberRow(title: 'hidden.extra'.tr(), help: 'hidden.extra.b'.tr(), value: s.extraMin, min: 0, max: 20, step: 1, zero: off, format: (v) => '${num1(v)} ${'unit.min'.tr()}', onChanged: (v) => a.update((s) => s.extraMin = v)),
        NumberRow(title: 'hidden.deadhead'.tr(), help: 'hidden.deadhead.b'.tr(), value: s.deadheadPct, min: 0, max: 100, step: 5, zero: off, format: percent, onChanged: (v) => a.update((s) => s.deadheadPct = v)),
        NumberRow(title: 'hidden.tip'.tr(), help: 'hidden.tip.b'.tr(), value: s.tipPct, min: 0, max: 40, step: 1, zero: off, format: percent, onChanged: (v) => a.update((s) => s.tipPct = v)),
      ]),
    ]);
  }
}

class _AppsPage extends StatelessWidget {
  const _AppsPage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return Page(title: 'set.apps'.tr(), children: [Section(note: 'set.apps.note'.tr(), children: [
      for (final e in platformNames.entries) SwitchRow(title: e.value, value: !a.s.disabledPlatforms.contains(e.key), onChanged: (on) => a.update((s) => on ? s.disabledPlatforms.remove(e.key) : s.disabledPlatforms.add(e.key))),
    ])]);
  }
}

const allMetrics = ['netHour', 'netDist', 'grossHour', 'grossDist', 'net', 'total', 'pickup', 'rating'];

class _CardPage extends StatelessWidget {
  const _CardPage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s, ios = a.isIOS;
    return Page(title: 'set.card'.tr(), children: [
      Center(child: Padding(padding: const EdgeInsets.only(bottom: 18), child: _CardPreview(s))),
      Section(title: 'card.metrics'.tr(), note: 'card.metrics.b'.tr(), children: [
        Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, runSpacing: 4, children: [
          for (final m in allMetrics) FilterChip(label: Text('metric.$m'.tr()), selected: s.metrics.contains(m), onSelected: (on) => a.update((s) {
            if (on) { if (s.metrics.length >= 4) { context.toast('card.max'.tr()); return; } s.metrics.add(m); } else if (s.metrics.length > 1) { s.metrics.remove(m); }
          })),
        ])),
        SwitchRow(title: 'card.reason'.tr(), value: s.hudReason, onChanged: (v) => a.update((s) => s.hudReason = v)),
      ]),
      Section(title: 'card.look'.tr(), note: (ios ? 'card.ios' : 'card.drag').tr(), children: [
        if (!ios) NumberRow(title: 'card.size'.tr(), value: s.hudScale, min: .8, max: 1.8, step: .1, format: (v) => percent(v * 100), onChanged: (v) => a.update((s) => s.hudScale = v)),
        NumberRow(title: 'card.seconds'.tr(), help: 'card.seconds.b'.tr(), value: s.hudSeconds.toDouble(), min: 0, max: 30, step: 1, zero: 'card.whole'.tr(), format: (v) => '${v.round()} ${'unit.s'.tr()}', onChanged: (v) => a.update((s) => s.hudSeconds = v.round())),
        if (!ios) SwitchRow(title: 'card.map'.tr(), help: 'card.map.b'.tr(), value: s.hudMap, onChanged: (v) => a.update((s) => s.hudMap = v)),
        SwitchRow(title: 'card.notify'.tr(), help: 'card.notify.b'.tr(), value: s.hudNotify, onChanged: (v) => a.update((s) => s.hudNotify = v)),
        if (ios) SwitchRow(title: 'card.live'.tr(), help: 'card.live.b'.tr(), value: s.liveActivity, onChanged: (v) => a.update((s) => s.liveActivity = v)),
        if (!ios) ListTile(leading: const Icon(Icons.restart_alt), title: Text('card.reset'.tr()), onTap: () { a.native.resetHud(); context.toast('common.done'.tr()); }),
      ]),
    ]);
  }
}

class _CardPreview extends StatelessWidget {
  final Settings s;
  const _CardPreview(this.s);
  @override
  Widget build(BuildContext context) {
    final c = s.currency, u = s.unit;
    final m = 'unit.m'.tr(), n = moneyScale(c);
    final v = {'netHour': rateHour(27 * n, c), 'netDist': rateDist(1.62 * n, c, u), 'grossHour': rateHour(33 * n, c), 'grossDist': rateDist(1.98 * n, c, u), 'net': '${'unit.net'.tr()} ${money(12.4 * n, c)}', 'total': '28$m/${num1(7.6)}$u', 'pickup': '↗ 5$m/${num1(1.4)}$u', 'rating': '★${NumberFormat('0.00').format(4.92)}'};
    final k = s.hudScale;
    return Semantics(label: 'card.preview'.tr(), child: Container(
      decoration: BoxDecoration(color: Tone.good, borderRadius: BorderRadius.circular(16 * k)), padding: EdgeInsets.symmetric(horizontal: 16 * k, vertical: 10 * k),
      child: DefaultTextStyle.merge(style: TextStyle(color: Colors.white, fontSize: 15 * k, fontWeight: FontWeight.w700), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.check_circle, color: Colors.white, size: 22 * k), SizedBox(width: 6 * k), Text('v.good'.tr(), style: TextStyle(fontSize: 20 * k, fontWeight: FontWeight.w800))]),
        Wrap(spacing: 12 * k, children: [for (final m in s.metrics) Text(v[m] ?? '')]),
      ])),
    ));
  }
}

class _VoicePage extends StatelessWidget {
  const _VoicePage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    return Page(title: 'set.voice'.tr(), children: [
      Section(note: 'voice.note'.tr(), children: [
        ChoiceRow<String>(title: 'voice.mode'.tr(), help: s.sound == 'chime' ? 'voice.mode.b'.tr() : null, value: s.sound, options: {for (final k in ['chime', 'voice', 'off']) k: 'voice.mode.$k'.tr()}, onChanged: (v) => a.update((s) => s.sound = v)),
        if (s.sound == 'voice') ...[
          SwitchRow(title: 'voice.numbers'.tr(), help: 'voice.numbers.b'.tr(), value: s.voiceNumbers, onChanged: (v) => a.update((s) => s.voiceNumbers = v)),
          SwitchRow(title: 'voice.reason'.tr(), help: 'voice.reason.b'.tr(), value: s.voiceReason, onChanged: (v) => a.update((s) => s.voiceReason = v)),
          NumberRow(title: 'voice.rate'.tr(), value: s.voiceRate, min: .7, max: 1.5, step: .1, format: (v) => percent(v * 100), onChanged: (v) => a.update((s) => s.voiceRate = v)),
        ],
        if (s.sound != 'off') ...[
          ChoiceRow<String>(title: 'voice.only'.tr(), value: s.voiceOnly, options: {for (final k in ['all', 'notbad', 'good']) k: 'voice.only.$k'.tr()}, onChanged: (v) => a.update((s) => s.voiceOnly = v)),
          for (final good in [true, false]) ListTile(leading: const Icon(Icons.play_arrow), title: Text((good ? 'practice.good' : 'practice.bad').tr()), onTap: () => tryPractice(context, a, good)),
        ],
      ]),
    ]);
  }
}

class _WorkPage extends StatelessWidget {
  const _WorkPage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s, cur = s.currency, off = 'common.off'.tr();
    return Page(title: 'set.work'.tr(), children: [
      Section(title: 'work.goals'.tr(), children: [
        NumberRow(title: 'work.day'.tr(), value: s.goalDay, min: 0, max: 600 * moneyScale(cur), step: moneyScale(cur) >= 5 ? 100 : 10, zero: off, format: (v) => money(v, cur, digits: 0), onChanged: (v) => a.update((s) => s.goalDay = v)),
        NumberRow(title: 'work.week'.tr(), value: s.goalWeek, min: 0, max: 3000 * moneyScale(cur), step: moneyScale(cur) >= 5 ? 500 : 50, zero: off, format: (v) => money(v, cur, digits: 0), onChanged: (v) => a.update((s) => s.goalWeek = v)),
      ]),
      Section(title: 'work.start'.tr(), note: 'work.start.b'.tr(), children: [
        ChoiceRow<int>(title: 'work.startDay'.tr(), value: s.weekStartDay, options: {for (var d = 1; d <= 7; d++) d: dayName(context, d)}, onChanged: (v) { a.update((s) => s.weekStartDay = v); a.touch(); }),
        ListTile(title: Text('work.startHour'.tr()), trailing: Text(clock(context, s.weekStartHour * 60), style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)), onTap: () async {
          final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.weekStartHour, minute: 0));
          if (t != null) { await a.update((s) => s.weekStartHour = t.hour); a.touch(); }
        }),
      ]),
      Section(title: 'work.miles'.tr(), note: 'work.miles.b'.tr(), children: [
        SwitchRow(title: 'work.track'.tr(), value: s.mileage, onChanged: (v) => a.update((s) => s.mileage = v)),
        if (cur == r'$' && s.miles) NumberRow(title: 'work.rate'.tr(), help: 'work.rate.b'.tr(), value: s.mileRate, min: 0, max: 1.5, step: .005, zero: 'work.rate.auto'.tr(args: [(irsRate(DateTime.now()) * 100).toStringAsFixed(1).replaceAll('.0', '')]), format: (v) => '${money(v, cur, digits: 3)}/mi', onChanged: (v) => a.update((s) => s.mileRate = v)),
      ]),
    ]);
  }
}

class _StoragePage extends StatelessWidget {
  const _StoragePage();
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), s = a.s;
    return Page(title: 'set.storage'.tr(), children: [
      Section(title: 'store.shots'.tr(), note: 'store.shots.b'.tr(), children: [
        SwitchRow(title: 'store.shots.on'.tr(), value: s.screenshots, onChanged: (v) => a.update((s) => s.screenshots = v)),
        if (s.screenshots) ChoiceRow<int>(title: 'store.shots.max'.tr(), value: s.maxShots, options: {for (final n in {50, 200, 500, 1000, s.maxShots}) n: '$n'}, onChanged: (v) => a.update((s) => s.maxShots = v)),
        ListTile(leading: const Icon(Icons.image_not_supported_outlined), title: Text('store.shots.clear'.tr()), onTap: () async {
          if (!await confirm(context, 'store.shots.clear'.tr(), 'store.shots.clear.b'.tr(), 'common.delete'.tr())) return;
          await a.native.deleteShots(); a.touch();
          if (context.mounted) context.toast('common.done'.tr());
        }),
      ]),
      Section(title: 'store.clean'.tr(), note: 'store.clean.b'.tr(), children: [
        ChoiceRow<int>(title: 'store.keep'.tr(), value: s.keepDays, options: {0: 'store.keep.all'.tr(), for (final n in [30, 90, 180, 365]) n: 'store.keep.days'.tr(args: ['$n'])}, onChanged: (v) async {
          if (v > 0 && !await confirm(context, 'store.keep'.tr(), 'store.keep.confirm'.tr(args: ['$v']), 'common.apply'.tr())) return;
          await a.update((s) => s.keepDays = v); await a.store.purge(v, DateTime.now()); a.touch();
        }),
      ]),
      Section(title: 'backup.title'.tr(), note: 'backup.b'.tr(), children: [
        Builder(builder: (c) => ListTile(leading: const Icon(Icons.save_alt), title: Text('backup.make'.tr()), onTap: () => shareBackup(c, a))),
        ListTile(leading: const Icon(Icons.settings_backup_restore), title: Text('backup.restore'.tr()), onTap: () => pickRestore(context, a)),
      ]),
      Section(title: 'export.title'.tr(), note: 'export.b'.tr(), children: [
        Builder(builder: (c) => ListTile(leading: const Icon(Icons.table_view_outlined), title: Text('export.offers'.tr()), onTap: () async { final l = await a.store.offers(); if (c.mounted) await shareOffers(c, l); })),
        Builder(builder: (c) => ListTile(leading: const Icon(Icons.route_outlined), title: Text('export.mileage'.tr()), onTap: () async { final l = await a.store.shifts(); if (c.mounted) await shareMileage(c, l, s.mileRate, s.currency == r'$' && s.miles); })),
        Builder(builder: (c) => ListTile(leading: const Icon(Icons.receipt_long_outlined), title: Text('export.entries'.tr()), onTap: () async { final l = await a.store.entries(); if (c.mounted) await shareEntries(c, l, s.currency); })),
      ]),
    ]);
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return Page(title: 'about.title'.tr(), children: [
    Section(title: 'about.privacy'.tr(), children: [for (final (i, k) in [(Icons.visibility_outlined, a.isIOS || a.s.reader == 'capture' ? 'about.readsScreen' : 'about.reads'), (Icons.location_on_outlined, 'about.location'), (Icons.phone_iphone, 'about.local'), (Icons.wifi_off, 'about.offline'), (Icons.cloud_outlined, 'about.backup'), (Icons.delete_outline, 'about.delete')]) ListTile(leading: Icon(i), title: Text(k.tr()))]),
    Section(children: [for (final (i, k) in [(Icons.pan_tool_outlined, 'about.readOnly'), (Icons.handshake_outlined, 'about.notAffiliated'), (Icons.calculate_outlined, 'about.estimate')]) ListTile(leading: Icon(i), title: Text(k.tr()))]),
    Section(children: [
      ListTile(leading: const Icon(Icons.replay), title: Text('about.again'.tr()), onTap: () { Navigator.of(context).popUntil((r) => r.isFirst); context.read<AppState>().update((s) => s.onboarded = false); }),
      for (final (i, k, page) in [(Icons.privacy_tip_outlined, 'about.policy', 'privacy.html'), (Icons.mail_outline, 'about.help', '')])
        ListTile(leading: Icon(i), title: Text(k.tr()), trailing: const Icon(Icons.open_in_new, size: 20), onTap: () async { try { await launchUrl(Uri.parse('$siteUrl$page'), mode: LaunchMode.externalApplication); } catch (_) {} }),
      ListTile(leading: const Icon(Icons.description_outlined), title: Text('about.licenses'.tr()), onTap: () => showLicensePage(context: context, applicationName: 'GreenFare', applicationVersion: '1.0.0')),
    ]),
    ]);
  }
}
