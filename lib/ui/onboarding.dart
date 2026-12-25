import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import 'practice.dart';
import 'setup.dart';
import 'theme.dart';
import 'vehicles.dart';
import 'widgets.dart';

class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  final _pages = PageController();
  int _i = 0;
  static const _count = 6;

  void _go(int i) => _pages.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  void dispose() { _pages.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    final s = a.s;
    Widget page(IconData icon, String key, List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
      Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: context.c.primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(18)), child: Icon(icon, size: 34, color: context.c.primary))),
      const SizedBox(height: 16),
      Text('$key.t'.tr(), style: context.t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)), const SizedBox(height: 6),
      Text('$key.b'.tr(), style: context.t.bodyLarge?.copyWith(color: context.c.onSurfaceVariant)), const SizedBox(height: 20),
      ...children,
    ]);
    return Scaffold(
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: LinearProgressIndicator(value: (_i + 1) / _count, borderRadius: BorderRadius.circular(4), minHeight: 6)),
        Expanded(child: PageView(controller: _pages, onPageChanged: (i) => setState(() => _i = i), children: [
          page(Icons.local_taxi, 'ob.welcome', [
            Section(children: [
              for (final (icon, k) in [(Icons.bolt, 'ob.f1'), (Icons.savings_outlined, 'ob.f2'), (Icons.lock_outline, 'ob.f3'), (Icons.pan_tool_outlined, 'ob.f4')]) ListTile(leading: Icon(icon), title: Text(k.tr())),
            ]),
            Section(note: 'about.notAffiliated'.tr(), children: const [LanguageRow()]),
          ]),
          page(Icons.public, 'ob.units', [Section(children: [const UnitRow(), const CurrencyRow()])]),
          page(Icons.directions_car_outlined, 'ob.car', [VehicleForm(s.vehicle, simple: true, onChanged: (v) => a.update((_) {})), const SizedBox(height: 16)]),
          page(Icons.tune, 'ob.target', [
            for (final p in s.profiles.where((p) => presets.containsKey(p.id))) Padding(padding: const EdgeInsets.only(bottom: 10), child: _PresetCard(p, s, () => a.update((s) => s.activeProfile = p.id))),
            Text('ob.target.note'.tr(), style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)),
          ]),
          page(Icons.verified_user_outlined, a.isIOS ? 'ob.permIos' : s.reader == 'capture' ? 'ob.permCapture' : 'ob.perm', [
            Section(children: setupRows(context, a)),
            if (!a.isIOS && s.reader == 'accessibility' && !a.ok('accessibility')) TextButton(onPressed: () => a.update((s) => s.reader = 'capture'), child: Text('ob.useCapture'.tr())),
            if (!a.isIOS && s.reader == 'capture') TextButton(onPressed: () => a.update((s) => s.reader = 'accessibility'), child: Text('ob.useAccessibility'.tr())),
          ]),
          page(Icons.play_circle_outline, 'ob.try', [const PracticePanel()]),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: Row(children: [
          if (_i > 0) Padding(padding: const EdgeInsets.only(right: 10), child: OutlinedButton(onPressed: () => _go(_i - 1), child: Text('common.back'.tr()))),
          Expanded(child: FilledButton(onPressed: () => _i == _count - 1 ? a.update((s) => s.onboarded = true) : _go(_i + 1), child: Text((_i == 0 ? 'ob.start' : _i == _count - 1 ? 'ob.finish' : 'common.next').tr()))),
        ])),
      ])),
    );
  }
}

class _PresetCard extends StatelessWidget {
  final Profile p;
  final Settings s;
  final VoidCallback onTap;
  const _PresetCard(this.p, this.s, this.onTap);
  @override
  Widget build(BuildContext context) {
    final on = s.activeProfile == p.id;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: on ? context.c.primary : context.c.outlineVariant, width: on ? 2.5 : 1)),
      child: ListTile(
        selected: on, onTap: onTap,
        leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off),
        title: Text('preset.${p.id}'.tr(), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${'preset.${p.id}.b'.tr()}\n${'ob.target.line'.tr(args: [rateHour(p.rules.hourGood, s.currency), rateDist(p.rules.distGood, s.currency, s.unit)])}'),
        isThreeLine: true,
        trailing: on ? const Icon(Icons.check, color: Tone.good) : null,
      ),
    );
  }
}
