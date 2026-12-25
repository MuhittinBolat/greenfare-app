import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../logic/defaults.dart';
import 'theme.dart';
import 'widgets.dart';

/// Örnek iki teklifle kartı, sesi ve hedefleri denetir.
class PracticePanel extends StatefulWidget {
  const PracticePanel({super.key});
  @override
  State<PracticePanel> createState() => _PracticePanelState();
}

class _PracticePanelState extends State<PracticePanel> {
  bool _busy = false, _good = true;
  Future<void> _run(bool good) async {
    setState(() { _busy = true; _good = good; });
    await context.read<AppState>().runPractice(good);
    if (mounted) setState(() => _busy = false);
  }
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>(), p = a.practice, s = a.s;
    double? n(String k) => (p?[k] as num?)?.toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: FilledButton.tonal(onPressed: _busy ? null : () => _run(true), child: Text('practice.good'.tr(), textAlign: TextAlign.center))),
        const SizedBox(width: 10),
        Expanded(child: FilledButton.tonal(onPressed: _busy ? null : () => _run(false), child: Text('practice.bad'.tr(), textAlign: TextAlign.center))),
      ]),
      const SizedBox(height: 16),
      if (_busy && p == null) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
      if (p != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final l in practiceCard(good: _good, miles: s.miles, currency: s.currency).take(6)) Text(l, style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
        const Divider(height: 24),
        VerdictBadge(p['verdict'], size: 20), const SizedBox(height: 10),
        Text('${rateHour(n('netHour'), s.currency)}   ${rateDist(n('netDist'), s.currency, s.unit)}', style: context.t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        Text('practice.line'.tr(args: [money(n('fare'), s.currency), money(n('cost'), s.currency), money(n('net'), s.currency)]), style: context.t.bodyMedium),
        for (final r in (p['reasons'] as List? ?? [])) Row(children: [Icon(Icons.arrow_right, color: Tone.verdict(p['verdict'])), Expanded(child: Text(reasonText('$r')))]),
      ]))),
    ]);
  }
}
