import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import 'theme.dart';

extension Ctx on BuildContext {
  ColorScheme get c => Theme.of(this).colorScheme;
  TextTheme get t => Theme.of(this).textTheme;
  Future<T?> go<T>(Widget page) => Navigator.of(this).push<T>(MaterialPageRoute(builder: (_) => page));

  /// Saat, telefonun 12 ya da 24 saatlik düzenine uyar.
  String time(DateTime v) => MaterialLocalizations.of(this).formatTimeOfDay(TimeOfDay.fromDateTime(v), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(this));
  String stamp(DateTime v, {DateFormat? day}) => '${(day ?? DateFormat.MMMd(locale.toString())).format(v)}, ${time(v)}';
  void toast(String m) => ScaffoldMessenger.of(this)..clearSnackBars()..showSnackBar(SnackBar(content: Text(m)));
}

Future<bool> confirm(BuildContext context, String title, String body, String action, {bool danger = true}) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [
      TextButton(onPressed: () => Navigator.pop(c, false), child: Text('common.cancel'.tr())),
      FilledButton(style: danger ? FilledButton.styleFrom(backgroundColor: Tone.bad, foregroundColor: Colors.white, minimumSize: const Size(64, 44)) : FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () => Navigator.pop(c, true), child: Text(action)),
    ])) ?? false;

/// Bölüm başlığı + kart içinde satırlar.
class Section extends StatelessWidget {
  final String? title, note;
  final List<Widget> children;
  final Widget? trailing;
  const Section({super.key, this.title, this.note, required this.children, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: Row(children: [Expanded(child: Semantics(header: true, child: Text(title!, style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)))), ?trailing])),
      Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(height: 1), w],
      ])),
      if (note != null) Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 0), child: Text(note!, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant))),
    ]),
  );
}

class Page extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? button;
  const Page({super.key, required this.title, required this.children, this.actions, this.button});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    floatingActionButton: button,
    body: SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: children)),
  );
}

/// Kaydırıcılı sayı satırı; değere dokununca elle de yazılır.
class NumberRow extends StatelessWidget {
  final String title;
  final String? help;
  final double value, min, max, step;
  final String Function(double) format;
  final ValueChanged<double> onChanged;
  final String? zero; // 0 iken gösterilecek yazı ("Kapalı")
  const NumberRow({super.key, required this.title, this.help, required this.value, required this.min, required this.max, required this.step, required this.format, required this.onChanged, this.zero});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(title, style: context.t.bodyLarge)),
        TextButton(
          onPressed: () async {
            final v = await askNumber(context, title, value, max: max);
            if (v != null) onChanged(v.clamp(min, double.infinity));
          },
          child: Text(value == 0 && zero != null ? zero! : format(value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ]),
      if (help != null) Padding(padding: const EdgeInsets.only(right: 8), child: Text(help!, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant))),
      Semantics(label: title, child: Slider(
        value: value.clamp(min, max), min: min, max: max, padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
        semanticFormatterCallback: format,
        onChanged: (v) => onChanged(((v / step).round() * step * 1000).round() / 1000),
      )),
    ]),
  );
}

/// "1,500" ve "1.500" bin beş yüzdür; "0.725" ve "12,5" ondalıktır. `max` küçükse (yakıt 3.459) üç hane de ondalık sayılır.
double? parseNumber(String s, {double? max}) {
  var t = s.trim().replaceAll(RegExp(r"[\s\u00A0\u202F'’]"), '');
  final i = t.lastIndexOf(RegExp('[.,]'));
  if (i >= 0) {
    final head = t.substring(0, i), tail = t.substring(i + 1), mixed = head.contains(t[i] == '.' ? ',' : '.'), repeated = head.contains(t[i]);
    final thousands = tail.length == 3 && !mixed && (repeated || (max == null || max >= 500) && (int.tryParse(head) ?? 0) > 0);
    final clean = head.replaceAll(RegExp('[.,]'), '');
    t = thousands ? '$clean$tail' : '$clean.$tail';
  }
  return double.tryParse(t);
}

/// Yazı kutusuna konan sayı: binlik ayırıcı yok, sondaki sıfırlar yok, ondalık ayırıcı seçili dilinki.
String plain(double v, {int digits = 2}) {
  final s = v.toStringAsFixed(digits);
  return (s.contains('.') ? s.replaceAll(RegExp(r'\.?0+$'), '') : s).replaceAll('.', NumberFormat().symbols.DECIMAL_SEP);
}

Future<double?> askNumber(BuildContext context, String title, double value, {double? max}) {
  final t = TextEditingController(text: plain(value, digits: max != null && max < 500 ? 3 : 2));
  t.selection = TextSelection(baseOffset: 0, extentOffset: t.text.length);
  return showDialog<double>(context: context, builder: (c) => AlertDialog(
    title: Text(title),
    content: TextField(controller: t, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), onSubmitted: (v) => Navigator.pop(c, parseNumber(v, max: max))),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('common.cancel'.tr())), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () => Navigator.pop(c, parseNumber(t.text, max: max)), child: Text('common.ok'.tr()))],
  ));
}

Future<String?> askText(BuildContext context, String title, {String value = '', String? hint}) {
  final t = TextEditingController(text: value);
  return showDialog<String>(context: context, builder: (c) => AlertDialog(
    title: Text(title),
    content: TextField(controller: t, autofocus: true, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(c, v.trim())),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('common.cancel'.tr())), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () => Navigator.pop(c, t.text.trim()), child: Text('common.ok'.tr()))],
  ));
}

class ChoiceRow<T> extends StatelessWidget {
  final String title;
  final String? help;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  const ChoiceRow({super.key, required this.title, this.help, required this.value, required this.options, required this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: context.t.bodyLarge),
      if (help != null) Text(help!, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [for (final e in options.entries) ChoiceChip(label: Text(e.value), selected: e.key == value, onSelected: (_) => onChanged(e.key))]),
    ]),
  );
}

class SwitchRow extends StatelessWidget {
  final String title;
  final String? help;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SwitchRow({super.key, required this.title, this.help, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => SwitchListTile(title: Text(title), subtitle: help == null ? null : Text(help!), value: value, onChanged: onChanged);
}

/// Karar etiketi: renk + simge + sözcük; renk tek başına anlam taşımaz.
class VerdictBadge extends StatelessWidget {
  final String verdict;
  final double size;
  const VerdictBadge(this.verdict, {super.key, this.size = 14});
  @override
  Widget build(BuildContext context) {
    final k = Tone.verdict(verdict);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: size * .7, vertical: size * .32),
      decoration: BoxDecoration(color: k, borderRadius: BorderRadius.circular(size)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Tone.icon(verdict), color: Colors.white, size: size * 1.2), SizedBox(width: size * .35),
        Text('v.$verdict'.tr(), style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size)),
      ]),
    );
  }
}

String rateHour(double? v, String cur) => v == null ? '–' : '${money(v, cur, digits: 0)}/${'unit.h'.tr()}';
String rateDist(double? v, String cur, String unit) => v == null ? '–' : '${money(v, cur)}/$unit';

class OfferTile extends StatelessWidget {
  final Offer o;
  final VoidCallback? onTap, onLongPress, onToggle;
  final bool? selected;
  const OfferTile(this.o, {super.key, this.onTap, this.onLongPress, this.onToggle, this.selected});
  @override
  Widget build(BuildContext context) {
    final sub = [
      if (o.totalMin != null) '${o.totalMin!.round()} ${'unit.min'.tr()}',
      if (o.totalDist != null) '${num1(o.totalDist!)} ${o.unit}',
      if (o.netHour != null) rateHour(o.netHour, o.currency),
      if (o.netDist != null) rateDist(o.netDist, o.currency, o.unit),
    ].join('  ·  ');
    return InkWell(
      onTap: onTap, onLongPress: onLongPress,
      child: Container(
        color: selected == true ? context.c.primary.withValues(alpha: .12) : null,
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(children: [
          if (selected != null) Padding(padding: const EdgeInsets.only(right: 10), child: Icon(selected! ? Icons.check_box : Icons.check_box_outline_blank, color: context.c.primary))
          else Padding(padding: const EdgeInsets.only(right: 12), child: Icon(Tone.icon(o.verdict), color: Tone.verdict(o.verdict), size: 30, semanticLabel: 'v.${o.verdict}'.tr())),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(money(o.income, o.currency), style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text([platformName(o.platform), if (o.product != null && o.product != platformName(o.platform)) o.product!].join(' · '), style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
            ]),
            Text(sub.isEmpty ? 'offers.noDetail'.tr() : sub, style: context.t.bodyMedium),
            Text('${context.time(o.time)}${o.reasons.isEmpty ? '' : '  ·  ${reasonText(o.reasons.first)}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)),
          ])),
          if (onToggle != null && selected == null) IconButton(
            tooltip: (o.taken ? 'offers.unmark' : 'offers.mark').tr(),
            onPressed: onToggle,
            icon: Icon(o.taken ? Icons.local_taxi : Icons.local_taxi_outlined, color: o.taken ? context.c.primary : context.c.outline),
          ),
        ]),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final Widget? action;
  const Empty(this.icon, this.title, this.body, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
    child: Column(children: [
      Icon(icon, size: 56, color: context.c.primary.withValues(alpha: .7)), const SizedBox(height: 14),
      Text(title, textAlign: TextAlign.center, style: context.t.titleMedium?.copyWith(fontWeight: FontWeight.w700)), const SizedBox(height: 6),
      Text(body, textAlign: TextAlign.center, style: context.t.bodyMedium?.copyWith(color: context.c.onSurfaceVariant)),
      if (action != null) ...[const SizedBox(height: 18), action!],
    ]),
  );
}

/// Tek ölçülü çubuk grafik. Bir çubuğa dokununca değeri üstte yazılır; en yüksek değer baştan yazılıdır.
class Bars extends StatefulWidget {
  final List<({String label, double value, String text})> data;
  final int labelEvery;
  final String semantics;
  const Bars(this.data, {super.key, this.labelEvery = 1, required this.semantics});
  @override
  State<Bars> createState() => _BarsState();
}
class _BarsState extends State<Bars> {
  int? _tap;
  @override
  void didUpdateWidget(Bars o) { super.didUpdateWidget(o); if (o.data.length != widget.data.length) _tap = null; }
  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    if (d.isEmpty) return const SizedBox.shrink();
    var top = 0.0, low = 0.0, best = 0;
    for (final (i, x) in d.indexed) { if (x.value > top) { top = x.value; best = i; } if (x.value < low) low = x.value; }
    final span = top - low == 0 ? 1.0 : top - low;
    final sel = _tap ?? (top > 0 ? best : null);
    const h = 120.0;
    return Semantics(
      label: '${widget.semantics}. ${[for (final x in d) if (x.value != 0) '${x.label}: ${x.text}'].join(', ')}', excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 24, child: sel == null ? null : Text.rich(TextSpan(children: [TextSpan(text: '${d[sel].label}  ', style: TextStyle(color: context.c.onSurfaceVariant)), TextSpan(text: d[sel].text, style: const TextStyle(fontWeight: FontWeight.w800))]))),
        SizedBox(height: h, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, x) in d.indexed) Expanded(child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: () => setState(() => _tap = i),
            child: CustomPaint(painter: _Bar(x.value / span, -low / span, i == sel ? context.c.primary : context.c.primary.withValues(alpha: .45), context.c.outlineVariant)),
          )),
        ])),
        const SizedBox(height: 4),
        Row(children: [for (final (i, x) in d.indexed) Expanded(child: i % widget.labelEvery != 0 ? const SizedBox.shrink() : Text(x.label, textAlign: TextAlign.center, softWrap: false, overflow: TextOverflow.visible, style: context.t.labelSmall?.copyWith(color: context.c.onSurfaceVariant)))]),
      ]),
    );
  }
}
class _Bar extends CustomPainter {
  final double v, zero;
  final Color color, axis;
  _Bar(this.v, this.zero, this.color, this.axis);
  @override
  void paint(Canvas canvas, Size s) {
    final base = s.height * (1 - zero);
    canvas.drawLine(Offset(0, base), Offset(s.width, base), Paint()..color = axis);
    if (v == 0) return;
    final w = (s.width - 2).clamp(2.0, 26.0), x = (s.width - w) / 2, y = base - v * s.height;
    const r = Radius.circular(4);
    canvas.drawRRect(v > 0 ? RRect.fromLTRBAndCorners(x, y, x + w, base, topLeft: r, topRight: r) : RRect.fromLTRBAndCorners(x, base, x + w, y, bottomLeft: r, bottomRight: r), Paint()..color = color);
  }
  @override
  bool shouldRepaint(_Bar o) => o.v != v || o.color != color || o.zero != zero || o.axis != axis;
}

class Stat extends StatelessWidget {
  final String label, value;
  final String? sub;
  const Stat(this.label, this.value, {super.key, this.sub});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)),
      FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: context.t.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
      if (sub != null) Text(sub!, style: context.t.bodySmall?.copyWith(color: context.c.onSurfaceVariant)),
    ]),
  );
}
class StatGrid extends StatelessWidget {
  final List<Stat> stats;
  const StatGrid(this.stats, {super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
    for (var i = 0; i < stats.length; i += 2) IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: stats[i]), const VerticalDivider(width: 1), Expanded(child: i + 1 < stats.length ? stats[i + 1] : const SizedBox()),
    ])),
  ]);
}
