import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Okuma izninden önce gösterilen açık bildirim. Google Play ayrı ekran ve açık onay ister.
/// Ekran yakalama bütün ekranı gördüğü için onun metni ve onayı ayrıdır.
Future<bool> askConsent(BuildContext context) async {
  final a = context.read<AppState>(), capture = a.s.reader == 'capture';
  if (capture ? a.s.consentCapture : a.s.consent) return true;
  final enabled = a.ok('accessibility');
  String key(String k) => capture && const {'title', 'what.b', 'never.b', 'off.b'}.contains(k) ? 'consentC.$k' : 'consent.$k';
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (c) => Scaffold(
    appBar: AppBar(title: Text(key('title').tr())),
    body: SafeArea(child: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        Icon(Icons.visibility_outlined, size: 56, color: c.c.primary), const SizedBox(height: 16),
        for (final k in ['what', 'why', 'where', 'never', 'off']) Padding(padding: const EdgeInsets.only(bottom: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(key('$k.t').tr(), style: c.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 2),
          Text(key('$k.b').tr(), style: c.t.bodyLarge),
        ])),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text((capture || enabled ? 'consentC.agree' : 'consent.agree').tr())),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text('consent.decline'.tr())),
      ])),
    ])),
  )));
  if (ok == true) await a.update((s) => capture ? s.consentCapture = true : s.consent = true);
  return ok == true;
}

Future<void> _accessibility(BuildContext context, AppState a) async {
  if (await askConsent(context) && !a.ok('accessibility')) await a.native.open('accessibility');
}

/// iPhone'da ekran okumayı başlatır. Apple'ın düğmesi açılmazsa Denetim Merkezi yolu anlatılır.
Future<void> startBroadcast(BuildContext context, AppState a) async {
  if (a.shift == null) await a.startShift();
  var ok = false;
  try { ok = await a.native.pickBroadcast(); } catch (_) {}
  if (!ok && context.mounted) await showDialog<void>(context: context, builder: (c) => AlertDialog(title: Text('home.broadcast'.tr()), content: Text('home.broadcast.manual'.tr()), actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('common.ok'.tr()))]));
}

/// Bir iznin durumunu ve açma düğmesini gösteren satır.
class SetupRow extends StatelessWidget {
  final String id;
  final bool ok, optional;
  final VoidCallback onFix;
  const SetupRow(this.id, {super.key, required this.ok, this.optional = false, required this.onFix});
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(ok ? Icons.check_circle : (optional ? Icons.info_outline : Icons.error), color: ok ? Tone.good : (optional ? context.c.onSurfaceVariant : Tone.fair), size: 28),
    title: Text('setup.$id.t'.tr()),
    subtitle: Text((ok ? 'setup.ok' : 'setup.$id.b').tr()),
    trailing: ok ? null : FilledButton.tonal(style: FilledButton.styleFrom(minimumSize: const Size(64, 40)), onPressed: onFix, child: Text('setup.fix'.tr())),
  );
}

/// Okuma için gereken izinler; kurulumda ve sağlık ekranında aynı liste kullanılır.
List<Widget> setupRows(BuildContext context, AppState a) {
  final ios = a.isIOS;
  return [
    if (!ios && a.s.reader == 'accessibility') ...[
      SetupRow('accessibility', ok: a.ok('accessibility') && a.s.consent, onFix: () => _accessibility(context, a)),
      if (a.ok('accessibility') && a.s.consent && !a.ok('readerRunning')) SetupRow('restartReader', ok: false, onFix: () => a.native.open('accessibility')),
    ],
    if (!ios && a.s.reader == 'capture') SetupRow('overlay', ok: a.ok('overlay'), onFix: () => a.native.open('overlay')),
    SetupRow('notifications', ok: a.ok('notifications'), onFix: () => requestOrOpen(a, 'notifications')),
    if (a.s.mileage) SetupRow('location', ok: a.ok('location'), onFix: () => requestOrOpen(a, 'location')),
    if (!ios) SetupRow('battery', ok: a.ok('battery'), optional: true, onFix: () => a.native.open('battery')),
  ];
}

/// Sistem ikinci kez sormaz; ilk istek reddedildiyse ayar ekranı açılır.
Future<void> requestOrOpen(AppState a, String what) async {
  final key = 'asked.$what';
  if (a.health['${what}Asked'] ?? a.prefs.getBool(key) ?? false) { await a.native.open(what); return; }
  await a.prefs.setBool(key, true);
  await a.native.request(what);
  await Future.delayed(const Duration(milliseconds: 600));
  await a.refresh();
}

/// Kart ve ses yerelde çalışır; sonuç gelmezse sürücü boşuna beklemesin.
Future<void> tryPractice(BuildContext context, AppState a, bool good) async {
  context.toast('practice.running'.tr());
  if (!await a.runPractice(good) && context.mounted) context.toast('practice.failed'.tr());
}

class HealthPage extends StatelessWidget {
  const HealthPage({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    String when(String k) {
      final v = (a.health[k] as num?)?.toInt() ?? 0;
      return v == 0 ? 'health.never'.tr() : DateFormat.MMMd(context.locale.toString()).add_Hm().format(DateTime.fromMillisecondsSinceEpoch(v));
    }
    Widget info(String k, String v) => ListTile(dense: true, title: Text('health.$k'.tr()), trailing: Text(v, style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)));
    final ios = a.isIOS;
    return Page(title: 'health.title'.tr(), children: [
      if (!ios) Section(title: 'health.reader'.tr(), children: [
        RadioGroup<String>(
          groupValue: a.s.reader,
          onChanged: (v) => a.update((s) => s.reader = v!),
          child: Column(children: [
            RadioListTile(value: 'accessibility', title: Text('health.modeA'.tr()), subtitle: Text('health.modeA.b'.tr())),
            RadioListTile(value: 'capture', title: Text('health.modeC'.tr()), subtitle: Text('health.modeC.b'.tr())),
          ]),
        ),
        if (a.ok('advancedProtection')) ListTile(leading: const Icon(Icons.shield, color: Tone.fair), title: Text('health.protected'.tr()), subtitle: Text('health.protected.b'.tr())),
      ]),
      Section(title: 'health.permissions'.tr(), children: setupRows(context, a)),
      if (ios) Section(title: 'health.iosSteps'.tr(), children: [
        SetupRow('broadcast', ok: a.ok('captureRunning'), onFix: () => startBroadcast(context, a)),
        if (a.ok('hudSupported')) SetupRow('hud', ok: a.ok('hudShowing'), optional: true, onFix: () async { if (a.shift == null) { await a.startShift(); } else { await a.native.openHud(); } }),
        if (a.ok('lowPower')) ListTile(leading: const Icon(Icons.battery_saver, color: Tone.fair), title: Text('health.lowPower'.tr())),
      ]),
      Section(title: 'health.test'.tr(), note: 'health.test.b'.tr(), children: [
        ListTile(leading: const Icon(Icons.thumb_up_alt_outlined), title: Text('practice.good'.tr()), onTap: () => tryPractice(context, a, true)),
        ListTile(leading: const Icon(Icons.thumb_down_alt_outlined), title: Text('practice.bad'.tr()), onTap: () => tryPractice(context, a, false)),
      ]),
      Section(title: 'health.status'.tr(), children: [
        info('running', (a.readerReady ? 'common.yes' : 'common.no').tr()),
        if (!ios) info('lastRead', when('lastRead')),
        info('lastOffer', when('lastOffer')),
        info('device', '${a.health['device'] ?? ''} · ${a.health['sdk'] ?? ''}'),
      ]),
      Section(title: 'health.helpTitle'.tr(), children: [
        for (final k in ios ? ['ios1', 'ios2', 'ios3'] : ['a1', 'a2', 'a3', 'a4']) ExpansionTile(shape: const Border(), title: Text('help.$k.q'.tr()), childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16), expandedAlignment: Alignment.centerLeft, children: [Text('help.$k.a'.tr())]),
      ]),
    ]);
  }
}
