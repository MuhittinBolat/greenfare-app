import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../app_state.dart';
import '../data/models.dart';
import '../logic/defaults.dart';
import '../logic/stats.dart';
import 'widgets.dart';

final _stamp = DateFormat('yyyy-MM-dd HH:mm', 'en');
final _file = DateFormat('yyyyMMdd-HHmm', 'en');

/// Dosyayı telefona kaydeder ya da başka uygulamaya gönderir; seçim kullanıcınındır.
Future<void> _share(BuildContext context, String name, String text) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size; // iPad paylaşım balonu için gerekli
  final save = await showModalBottomSheet<bool>(context: context, showDragHandle: true, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
    ListTile(leading: const Icon(Icons.save_alt), title: Text('export.save'.tr()), onTap: () => Navigator.pop(c, true)),
    ListTile(leading: const Icon(Icons.ios_share), title: Text('export.send'.tr()), onTap: () => Navigator.pop(c, false)),
  ])));
  if (save == null) return;
  if (save) {
    final to = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text));
    if (to != null && context.mounted) context.toast('export.saved'.tr());
    return;
  }
  final f = File('${(await getTemporaryDirectory()).path}/$name');
  await f.writeAsString(text);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], sharePositionOrigin: origin));
}

double? _r(double? v) => v == null ? null : (v * 100).roundToDouble() / 100;

String offersCsv(List<Offer> list) => csv([
  ['time', 'app', 'service', 'verdict', 'taken', 'currency', 'offer', 'earned', 'expected_tip', 'cost', 'net', 'minutes', 'distance', 'unit', 'pickup_minutes', 'pickup_distance', 'net_per_hour', 'net_per_distance', 'gross_per_hour', 'gross_per_distance', 'rating', 'multi_stop', 'pickup', 'dropoff', 'reasons', 'profile'],
  for (final o in list) [_stamp.format(o.time), platformName(o.platform), o.product, o.verdict, o.taken ? 'yes' : 'no', o.currency, _r(o.fare), o.taken ? _r(o.income) : null, _r(o.tip), _r(o.cost), _r(o.net), o.totalMin, _r(o.totalDist), o.unit, o.pickupMin, _r(o.pickupDist), _r(o.netHour), _r(o.netDist), _r(o.grossHour), _r(o.grossDist), o.rating, o.multiStop ? 'yes' : 'no', o.pickup, o.drop, o.reasons.join(' | '), o.profile],
]);

String mileageCsv(List<Shift> list, double override, {bool irs = true}) => csv([
  ['date', 'start', 'end', 'miles', 'kilometers', 'purpose', if (irs) ...['rate_usd_per_mile', 'deduction_usd']],
  for (final s in list) if (s.end != null) () {
    final mi = s.meters / metersPerMile, rate = override > 0 ? override : irsRate(s.start);
    return <Object?>[DateFormat('yyyy-MM-dd', 'en').format(s.start), _stamp.format(s.start), _stamp.format(s.end!), _r(mi), _r(s.meters / 1000), 'Rideshare / delivery work', if (irs) ...[rate, _r(mi * rate)]];
  }(),
]);

String entriesCsv(List<Entry> list, String currency) => csv([
  ['date', 'type', 'category', 'amount', 'currency', 'note'],
  for (final e in list) [_stamp.format(e.time), e.kind, e.category, _r(e.amount), currency, e.note],
]);

Future<void> shareOffers(BuildContext c, List<Offer> list) => _share(c, 'greenfare-offers-${_file.format(DateTime.now())}.csv', offersCsv(list));
Future<void> shareMileage(BuildContext c, List<Shift> list, double rate, bool irs) => _share(c, 'greenfare-mileage-${_file.format(DateTime.now())}.csv', mileageCsv(list, rate, irs: irs));
Future<void> shareEntries(BuildContext c, List<Entry> list, String cur) => _share(c, 'greenfare-money-${_file.format(DateTime.now())}.csv', entriesCsv(list, cur));

Future<Map<String, dynamic>> backupMap(AppState a) async => {'app': 'greenfare', 'version': 1, 'created': DateTime.now().toIso8601String(), 'settings': a.s.toJson(), 'data': await a.store.dump()};

Future<void> shareBackup(BuildContext c, AppState a) async {
  final text = jsonEncode(await backupMap(a));
  if (c.mounted) await _share(c, 'greenfare-backup-${_file.format(DateTime.now())}.json', text);
}

/// Yedek başka uygulamanın dosyası olabilir: önce tamamı denetlenir, uymuyorsa hiçbir şey değişmez.
Future<int?> restoreFrom(AppState a, String text) async {
  Map j;
  Settings n;
  try {
    j = jsonDecode(text) as Map;
    if (j['app'] != 'greenfare' || j['data'] is! Map) return null;
    n = Settings.fromJson(j['settings'] as Map);
    if (n.profiles.isEmpty || n.vehicles.isEmpty) return null;
  } catch (_) { return null; }
  final count = await a.store.restore(j['data'] as Map);
  // İzin onayı telefona aittir; yedekten gelmez.
  n..consent = a.s.consent..consentCapture = a.s.consentCapture..onboarded = true;
  await a.replaceSettings(n);
  a.touch();
  return count;
}

Future<void> pickRestore(BuildContext context, AppState a) async {
  final f = await FilePicker.pickFile();
  if (f == null || !context.mounted) return;
  if (!await confirm(context, 'backup.restore'.tr(), 'backup.restore.b'.tr(), 'backup.restore'.tr(), danger: false)) return;
  int? n;
  try { n = await restoreFrom(a, await f.xFile.readAsString()); } catch (_) {}
  if (context.mounted) context.toast(n == null ? 'backup.bad'.tr() : 'backup.done'.tr(args: ['$n']));
}
