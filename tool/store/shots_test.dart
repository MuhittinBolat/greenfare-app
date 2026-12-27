// ignore_for_file: invalid_use_of_visible_for_testing_member
// App Store görselleri: uygulamanın gerçek ekranları örnek kayıtlarla çizilir, üstüne başlık konur.
// Çalıştırma: TZ=Asia/Tokyo flutter test tool/store/shots_test.dart   (saat dilimi, ekrandaki saat akşam olsun diye)
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:greenfare/app_state.dart';
import 'package:greenfare/data/models.dart';
import 'package:greenfare/data/native.dart';
import 'package:greenfare/data/store.dart';
import 'package:greenfare/logic/defaults.dart';
import 'package:greenfare/logic/stats.dart';
import 'package:greenfare/main.dart';
import 'package:greenfare/ui/profiles.dart';
import 'package:greenfare/ui/settings.dart';
import 'package:greenfare/ui/vehicles.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const w = 440.0, h = 956.0, top = 62.0, bottom = 34.0; // 6.9 inç: 1320 × 2868, 3x
const family = 'CupertinoSystemText';
final out = Directory('tool/store/apple/en-US');

const places = ['Maple Ave, Riverside', 'Harbor St, Downtown', 'Airport Terminal B', 'College Rd, Northgate', 'Cedar Ln, Westfield', 'Market Sq, Old Town', 'Lakeview Dr, Eastside', 'Union Station'];

List<Map<String, dynamic>> offers(DateTime now, Settings s) {
  final r = Random(7), list = <Map<String, dynamic>>[], rules = s.profile.rules;
  for (var d = 0; d < 21; d++) {
    if (d % 7 == 5) continue; // Haftada bir gün boş
    final day = DateTime(now.year, now.month, now.day - d);
    final end = d == 0 ? now.subtract(const Duration(minutes: 6)) : day.add(const Duration(hours: 19, minutes: 20));
    var t = day.add(Duration(hours: 11, minutes: 10 + r.nextInt(20)));
    while (t.isBefore(end)) {
      final mi = (3 + r.nextDouble() * 13 * 10).roundToDouble() / 10 + 2, min = (mi * (1.7 + r.nextDouble()) + 6).roundToDouble();
      final rich = r.nextDouble();
      final fare = ((rich < .34 ? 1.95 + r.nextDouble() * .75 : rich < .6 ? 1.35 + r.nextDouble() * .3 : .72 + r.nextDouble() * .35) * mi * 100 + 260).round() / 100;
      final cost = mi * s.costPerDist, net = fare - cost, nh = net / min * 60, nd = net / mi, v = gradeOf(rules, hour: nh, dist: nd);
      final a = r.nextInt(places.length), b = (a + 1 + r.nextInt(places.length - 1)) % places.length, app = ['uber', 'lyft', 'uber', 'empower'][r.nextInt(4)];
      list.add({'type': 'offer', 'id': 'o${list.length}', 'ts': t.millisecondsSinceEpoch, 'platform': app, 'product': {'uber': 'UberX', 'lyft': 'Lyft', 'empower': 'Everyday'}[app], 'kind': 'ride', 'currency': r'$', 'fare': fare, 'tip': 0, 'pickupMin': 4, 'pickupDist': 1.2, 'totalMin': min, 'totalDist': mi, 'unit': 'mi', 'rating': 4.8 + r.nextInt(20) / 100, 'multiStop': false, 'pickup': places[a], 'drop': places[b], 'cost': cost, 'net': net, 'netHour': nh, 'netDist': nd, 'grossHour': fare / min * 60, 'grossDist': fare / mi, 'verdict': v, 'reasons': v == 'bad' ? ['lowHour'] : [], 'profile': 'Balanced', 'source': 'cast'});
      if (v == 'good' || v == 'fair' && r.nextBool()) list.add({'type': 'accepted', 'id': 'o${list.where((x) => x['type'] == 'offer').isEmpty ? 0 : list.lastWhere((x) => x['type'] == 'offer')['id'].toString().substring(1)}'});
      t = t.add(Duration(minutes: v == 'good' ? min.round() + 9 : 8 + r.nextInt(9)));
    }
  }
  return list;
}

void main() {
  sqfliteFfiInit();
  late ui.Image card;
  setUpAll(() async {
    final sf = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
    for (final f in ['CupertinoSystemText', 'CupertinoSystemDisplay', '.SF UI Text', '.SF UI Display', 'FlutterTest', 'Ahem']) { final l = FontLoader(f)..addFont(Future.value(ByteData.view(sf.buffer))); await l.load(); }
    final icons = FontLoader('MaterialIcons')..addFont(File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await icons.load();
    out.createSync(recursive: true);
  });

  Future<AppState> boot(WidgetTester t) async {
    t.view.physicalSize = const Size(w * 3, h * 3); t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: top * 3, bottom: bottom * 3); t.view.viewPadding = t.view.padding;
    t.platformDispatcher.localeTestValue = const Locale('en', 'US'); t.platformDispatcher.localesTestValue = [const Locale('en', 'US')];
    addTearDown(() { t.view.reset(); t.platformDispatcher.clearAllTestValues(); });
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger, now = DateTime.now();
    final start = now.subtract(const Duration(hours: 6, minutes: 48));
    m.setMockMethodCallHandler(const MethodChannel('greenfare/native'), (c) async => switch (c.method) {
      'health' => {'platform': 'ios', 'sdk': '27', 'device': 'iPhone', 'captureRunning': true, 'notifications': true, 'location': true, 'hudSupported': true, 'hudShowing': true, 'shift': true, 'lastOffer': 0, 'lowPower': false},
      'drain' => '', 'shift' => jsonEncode({'id': 'live', 'start': start.millisecondsSinceEpoch, 'meters': 88.4 * metersPerMile}), _ => null,
    });
    m.setMockStreamHandler(const EventChannel('greenfare/events'), MockStreamHandler.inline(onListen: (_, _) {}));
    SharedPreferences.setMockInitialValues({'locale': 'en'});
    EasyLocalization.logger.enableBuildModes = [];
    late AppState a;
    await t.runAsync(() async {
      await EasyLocalization.ensureInitialized();
      card = await decodeImageFromList(File('tool/store/card.png').readAsBytesSync());
      final store = await Store.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
      final base = defaultSettings(region: 'US');
      await store.importInbox(offers(now, base).map(jsonEncode).join('\n'));
      final r = Random(3);
      for (var d = 1; d < 21; d++) {
        if (d % 7 == 5) continue;
        final day = DateTime(now.year, now.month, now.day - d);
        await store.saveShift(Shift('s$d', day.add(Duration(hours: 11, minutes: r.nextInt(12))), day.add(Duration(hours: 19, minutes: 25 + r.nextInt(30))), (92 + r.nextInt(26)) * metersPerMile));
      }
      await store.saveEntry(Entry('e1', 'expense', 'toll', now.subtract(const Duration(days: 1)), 4.5, 'Airport'));
      await store.saveEntry(Entry('e2', 'expense', 'wash', now.subtract(const Duration(days: 2)), 12, ''));
      await store.saveEntry(Entry('e3', 'income', 'cashTip', now.subtract(const Duration(days: 1)), 10, ''));
      a = AppState(store, Native(), await SharedPreferences.getInstance());
      await t.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: localized(a)));
      for (var i = 0; i < 12; i++) { await t.pump(); await Future.delayed(const Duration(milliseconds: 25)); }
      await a.update((s) => s..onboarded = true..weekStartHour = 4..goalDay = 300..goalWeek = 1800);
      a.touch();
    });
    addTearDown(a.dispose);
    await settle(t);
    return a;
  }

  Future<ui.Image> grab(WidgetTester t, String key) async {
    late ui.Image i;
    await t.runAsync(() async => i = await t.renderObject<RenderRepaintBoundary>(find.byKey(ValueKey(key))).toImage(pixelRatio: 3));
    return i;
  }

  Future<void> poster(WidgetTester t, String name, String title, String sub, Color bg, Widget screen) async {
    await t.pumpWidget(const SizedBox()); await t.pump(const Duration(seconds: 1));
    TextStyle st(double size, FontWeight f, Color c, double height) => TextStyle(fontFamily: 'CupertinoSystemDisplay', fontSize: size, fontWeight: f, fontVariations: [ui.FontVariation('wght', f.value.toDouble()), const ui.FontVariation('opsz', 28)], color: c, height: height, letterSpacing: -.4, decoration: TextDecoration.none);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('poster'), child: Directionality(textDirection: ui.TextDirection.ltr, child: Container(
      width: w, height: h, color: bg,
      child: Column(children: [
        const SizedBox(height: 54),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Text(title, textAlign: TextAlign.center, style: st(37, FontWeight.w800, Colors.white, 1.08))),
        const SizedBox(height: 12),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 30), child: Text(sub, textAlign: TextAlign.center, style: st(18, FontWeight.w500, Colors.white, 1.28))),
        const SizedBox(height: 26),
        Expanded(child: OverflowBox(maxHeight: h, alignment: Alignment.topCenter, child: Container(
          decoration: const BoxDecoration(borderRadius: BorderRadius.all(Radius.circular(44)), boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 40, offset: Offset(0, 14))]),
          child: ClipRRect(borderRadius: BorderRadius.circular(44), child: SizedBox(width: 376, height: 376 * h / w, child: FittedBox(child: SizedBox(width: w, height: h, child: Stack(children: [
            screen,
            Positioned(left: 0, right: 0, top: 0, height: 54, child: Stack(children: [
              Positioned(left: 52, top: 21, child: Text('9:41', style: st(17, FontWeight.w600, const Color(0xFF111111), 1.2))),
              const Positioned(right: 40, top: 20, child: Row(children: [Icon(Icons.signal_cellular_alt, size: 19, color: Color(0xFF111111)), SizedBox(width: 3), Icon(Icons.wifi, size: 19, color: Color(0xFF111111)), SizedBox(width: 3), RotatedBox(quarterTurns: 1, child: Icon(Icons.battery_full, size: 23, color: Color(0xFF111111)))])),
              Positioned(left: (w - 124) / 2, top: 14, child: Container(width: 124, height: 36, decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(18)))),
            ])),
          ]))))),
        ))),
      ]),
    ))));
    await t.pump();
    await t.runAsync(() async {
      final i = await t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('poster'))).toImage(pixelRatio: 3);
      final raw = (await i.toByteData(format: ui.ImageByteFormat.png))!;
      File('${out.path}/$name.png').writeAsBytesSync(raw.buffer.asUint8List());
    });
    expect(t.takeException(), null);
  }
  Widget img(ui.Image i) => RawImage(image: i, width: w, height: h, fit: BoxFit.fill, filterQuality: FilterQuality.high);

  const green = Color(0xFF0B8F52), blue = Color(0xFF1666B8), orange = Color(0xFFC25A00), teal = Color(0xFF0B7C86), violet = Color(0xFF5B4BD6), rose = Color(0xFFC2335B);
  void shot(String name, String title, String sub, Color bg, Future<void> Function(WidgetTester, AppState) go) => testWidgets(name, (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final a = await boot(t);
      await go(t, a); await settle(t);
      final i = await grab(t, 'shot');
      await poster(t, name, title, sub, bg, img(i));
    } finally { debugDefaultTargetPlatformOverride = null; }
  });
  Future<void> tab(WidgetTester t, int i) async { await t.tap(find.byType(NavigationDestination).at(i)); await settle(t); }
  Future<void> open(WidgetTester t, Widget p) async { t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => p)); await settle(t); await settle(t); }

  testWidgets('1-card', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try { await boot(t); await poster(t, '1-card', 'Is this trip\nworth it?', 'Real pay per hour and per mile,\nwhile the offer is still on screen.', green, OfferMock(card)); } finally { debugDefaultTargetPlatformOverride = null; }
  });
  shot('2-shift', 'Start a shift.\nWe do the math.', 'Gas, wear and the drive to pickup\nare already counted.', blue, (t, a) async {});
  shot('3-offers', 'Every offer,\nsorted for you', 'Filter by app, day and result.\nFix or delete anything.', violet, (t, a) => tab(t, 1));
  shot('4-earnings', 'Know what\nyou really made', 'Profit after car costs, by day,\nweek, month and year.', orange, (t, a) => tab(t, 2));
  shot('5-targets', 'Your targets,\nyour call', 'Pay per hour, pay per mile\nand the lowest fare you take.', teal, (t, a) => open(t, const ProfilePage('balanced')));
  shot('6-car', 'Your car’s\nreal cost', 'Gas or electric. Upkeep, wear\nand monthly bills included.', rose, (t, a) async { await a.update((s) => s.vehicles.first..monthly = 165..monthlyDist = 2400); await open(t, const VehiclesPage()); await t.tap(find.byIcon(Icons.chevron_right).last); await settle(t); await settle(t); });
  shot('7-private', 'No account.\nNo server.', 'What GreenFare reads\nstays on your iPhone.', green, (t, a) => open(t, const AboutPage()));
}

/// Hiçbir şirkete benzetilmeyen örnek sürücü ekranı; üstünde GreenFare'in gerçek kart görüntüsü durur. Sayılar kartla aynıdır.
class OfferMock extends StatelessWidget {
  final ui.Image card;
  const OfferMock(this.card, {super.key});
  @override
  Widget build(BuildContext context) {
    TextStyle s(double size, FontWeight f, [Color c = const Color(0xFF17211B)]) => TextStyle(fontFamily: family, fontSize: size, fontWeight: f, fontVariations: [ui.FontVariation('wght', f.value.toDouble())], color: c, decoration: TextDecoration.none, height: 1.25);
    const grey = Color(0xFF5E6B64);
    Widget leg(IconData i, String a, String b) => Padding(padding: const EdgeInsets.only(top: 16), child: Row(children: [Icon(i, size: 24, color: const Color(0xFF17211B)), const SizedBox(width: 14), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, style: s(18, FontWeight.w700)), Text(b, style: s(16, FontWeight.w400, grey))])]));
    return Stack(children: [
      Positioned.fill(child: CustomPaint(painter: _Map())),
      Positioned(left: 14, top: 76, child: Container(width: 262, height: 131, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 22, offset: Offset(0, 8))]), child: RawImage(image: card, fit: BoxFit.cover, filterQuality: FilterQuality.high))),
      Positioned(left: 12, right: 12, top: 376, child: Container(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 30)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New trip', style: s(17, FontWeight.w600, grey)), const SizedBox(height: 4),
          Text(r'$24.60', style: s(48, FontWeight.w800)), Text('★ 4.92', style: s(17, FontWeight.w600)),
          leg(Icons.radio_button_checked, '5 min (1.4 mi) away', 'Maple Ave, Riverside'), leg(Icons.stop, '22 min (9.8 mi) trip', 'Union Station'),
          const SizedBox(height: 22),
          Container(height: 56, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF17211B), borderRadius: BorderRadius.circular(14)), child: Text('Accept', style: s(20, FontWeight.w700, Colors.white))),
        ]),
      )),
    ]);
  }
}

class _Map extends CustomPainter {
  @override
  void paint(Canvas c, Size z) {
    c.drawRect(Offset.zero & z, Paint()..color = const Color(0xFFE9EEE6));
    c.drawPath(Path()..moveTo(0, 250)..quadraticBezierTo(150, 300, 440, 190)..lineTo(440, 300)..quadraticBezierTo(160, 390, 0, 330)..close(), Paint()..color = const Color(0xFFBFDDEA));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(262, 40, 150, 110), const Radius.circular(12)), Paint()..color = const Color(0xFFCFE6C6));
    final road = Paint()..color = Colors.white..strokeWidth = 11..style = PaintingStyle.stroke;
    for (final x in [40.0, 130.0, 236.0, 330.0, 420.0]) { c.drawLine(Offset(x, 0), Offset(x + 44, z.height), road); }
    for (final y in [60.0, 170.0, 350.0, 460.0, 600.0, 760.0]) { c.drawLine(Offset(0, y), Offset(z.width, y - 40), road); }
    c.drawPath(Path()..moveTo(150, 170 - 14)..lineTo(166, 336)..lineTo(262, 326)..lineTo(290, 520), Paint()..color = const Color(0xFF1666B8)..strokeWidth = 7..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(_) => false;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) { await t.runAsync(() => Future.delayed(const Duration(milliseconds: 8))); await t.pump(const Duration(milliseconds: 120)); }
}
