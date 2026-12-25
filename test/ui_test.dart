import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:greenfare/app_state.dart';
import 'package:greenfare/data/models.dart';
import 'package:greenfare/data/native.dart';
import 'package:greenfare/data/store.dart';
import 'package:greenfare/logic/defaults.dart';
import 'package:greenfare/logic/stats.dart';
import 'package:greenfare/main.dart';
import 'package:greenfare/ui/offers.dart';
import 'package:greenfare/ui/profiles.dart';
import 'package:greenfare/ui/setup.dart';
import 'package:greenfare/ui/widgets.dart' show OfferTile, plain;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'store_test.dart' show msg;

/// Bütün ekranlar küçük telefonda, büyük yazıyla ve üç dilde açılır: taşma, çevrilmemiş metin ve çökme aranır.
void main() {
  sqfliteFfiInit();
  // Deneme yazı tipi her harfi kare çizer; taşmayı doğru ölçmek için gerçek Roboto yüklenir.
  setUpAll(() async {
    final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final f = FontLoader('Roboto');
    for (final n in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']) { f.addFont(File('$dir/$n').readAsBytes().then((b) => ByteData.view(b.buffer))); }
    await f.load();
  });
  final sent = <String>[];
  var broadcast = true;
  Map<String, dynamic> more = {};
  Map config = {};
  Map<String, dynamic> health(bool ios) => ios
      ? {'platform': 'ios', 'sdk': '27', 'device': 'iPhone', 'captureRunning': false, 'notifications': false, 'location': false, 'hudSupported': true, 'hudShowing': false, 'shift': true, 'lastOffer': 0, 'lowPower': true}
      : {'platform': 'android', 'sdk': 36, 'device': 'Pixel', 'accessibility': false, 'readerRunning': false, 'captureRunning': false, 'overlay': false, 'notifications': false, 'location': false, 'battery': false, 'advancedProtection': true, 'shift': true, 'lastRead': 0, 'lastOffer': 0};

  Future<AppState> boot(WidgetTester t, String lang, {required bool ios, required bool onboarded, double scale = 1.3}) async {
    t.view.physicalSize = const Size(360, 690); t.view.devicePixelRatio = 1; t.platformDispatcher.textScaleFactorTestValue = scale;
    t.platformDispatcher.localeTestValue = Locale(lang); t.platformDispatcher.localesTestValue = [Locale(lang)];
    addTearDown(() { more = {}; broadcast = true; t.view.reset(); t.platformDispatcher.clearAllTestValues(); });
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('greenfare/native'), (c) async {
      sent.add(c.method);
      if (c.method == 'setConfig') config = jsonDecode(c.arguments);
      return switch (c.method) {
        'health' => {...health(ios), ...more}, 'drain' => '', 'shift' => jsonEncode({'id': 's', 'start': DateTime.now().millisecondsSinceEpoch - 3600000, 'meters': 20000}), 'startShift' || 'practice' => true, 'pickBroadcast' => broadcast, _ => null,
      };
    });
    m.setMockStreamHandler(const EventChannel('greenfare/events'), MockStreamHandler.inline(onListen: (_, _) {}));
    SharedPreferences.setMockInitialValues({'locale': lang});
    EasyLocalization.logger.enableBuildModes = [];
    late AppState a;
    await t.runAsync(() async {
      await EasyLocalization.ensureInitialized();
      final store = await Store.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
      final now = DateTime.now();
      final lines = [for (var i = 0; i < 40; i++) {...msg('o$i', fare: 6.0 + i), 'ts': now.subtract(Duration(minutes: 47 * i)).millisecondsSinceEpoch, 'verdict': ['good', 'fair', 'bad', 'unsure'][i % 4], 'reasons': ['lowFare', 'avoid:Oak'], 'platform': ['uber', 'lyft', 'doordash'][i % 3], 'pickup': 'Very Long Street Name 1234, Fort Lauderdale', 'rating': 4.9, 'multiStop': true, 'product': 'Uber Comfort Electric'}];
      await store.importInbox(lines.map(jsonEncode).join('\n'));
      await store.setStatus('o0', 'auto'); await store.setStatus('o4', 'accepted');
      await store.saveEntry(Entry('e', 'expense', 'charging', now, 12, 'ev')); await store.saveEntry(Entry('i', 'income', 'cashTip', now, 5, ''));
      await store.saveShift(Shift('m', now.subtract(const Duration(hours: 5)), now.subtract(const Duration(hours: 1)), 90 * metersPerMile));
      a = AppState(store, Native(), await SharedPreferences.getInstance());
      await t.pumpWidget(localized(a));
      for (var i = 0; i < 12; i++) { await t.pump(); await Future.delayed(const Duration(milliseconds: 25)); }
      if (onboarded) await a.update((s) => s.onboarded = true);
    });
    addTearDown(a.dispose);
    await settle(t);
    return a;
  }

  final key = RegExp(r'^[a-z][A-Za-z0-9]*(\.[A-Za-z0-9]+)+$');
  void check(WidgetTester t, String where) {
    expect(t.takeException(), null, reason: where);
    for (final w in t.widgetList<Text>(find.byType(Text))) { if (w.data != null) expect(key.hasMatch(w.data!), false, reason: '$where: ${w.data}'); }
  }
  Future<void> scroll(WidgetTester t, String where) async {
    check(t, where);
    for (var i = 0; i < 14; i++) {
      final l = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable();
      if (l.evaluate().isEmpty) return;
      await t.drag(l.last, const Offset(0, -500), warnIfMissed: false);
      await settle(t);
      check(t, where);
    }
  }

  for (final (lang, ios) in [('en', false), ('es', true), ('tr', true), ('tr', false), ('es', false)]) {
    testWidgets('kurulum $lang ${ios ? 'iPhone' : 'Android'}', (t) async {
      final a = await boot(t, lang, ios: ios, onboarded: false);
      for (var i = 0; i < 6; i++) {
        await scroll(t, '$lang kurulum $i');
        await t.tap(find.byType(FilledButton).last); await settle(t);
      }
      expect(a.s.onboarded, true);
      check(t, 'ana ekran');
    });

    testWidgets('sekmeler ve ayar sayfaları $lang ${ios ? 'iPhone' : 'Android'}', (t) async {
      final a = await boot(t, lang, ios: ios, onboarded: true);
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byType(NavigationDestination).at(i)); await settle(t);
        await scroll(t, '$lang sekme $i');
      }
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      Future<void> page(Widget w, String name) async {
        nav.push(MaterialPageRoute(builder: (_) => w)); await settle(t);
        await scroll(t, '$lang $name');
        nav.pop(); await settle(t);
      }
      a.s.profiles.first.schedule = Schedule([1, 2, 5], 1200, 120);
      a.s.profiles.first.rules..avoid = ['Oak']..platforms = {'lyft': {'hourGood': 30, 'distGood': 2, 'minFare': 7}};
      await page(const OfferPage('o0'), 'teklif'); await page(const ProfilesPage(), 'profiller'); await page(ProfilePage(a.s.profiles.first.id), 'profil'); await page(const HealthPage(), 'durum');
      // Ayarlar sekmesindeki her bağlantı
      await t.drag(find.byType(ListView).last, const Offset(0, 6000)); await settle(t);
      final names = <String>['set.vehicles', 'set.hidden', 'set.apps', 'set.card', 'set.voice', 'set.work', 'set.storage', 'about.title'];
      for (final n in names) {
        final f = find.widgetWithText(ListTile, n.tr());
        await t.scrollUntilVisible(f, 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable().last); await settle(t);
        await t.tap(f); await settle(t);
        await scroll(t, '$lang $n');
        nav.pop(); await settle(t);
      }
    });
  }

  testWidgets('yerel karta giden sözcükler çevrilmiş; dil değişince yenilenir', (t) async {
    final a = await boot(t, 'tr', ios: false, onboarded: true, scale: 1);
    expect(config['strings']['v.good'], 'İyi'); expect(config['strings']['say.hour'], 'saatte {n}'); expect(config['strings']['r.avoid'], contains('{w}'));
    expect(config['profiles'][1]['name'], 'Dengeli'); expect(config['lang'], 'tr');
    for (final v in (config['strings'] as Map).entries) { expect(v.value, isNot(key.stringMatch(v.value)), reason: v.key); }
    final c = t.element(find.byType(Shell));
    await t.runAsync(() => c.setLocale(const Locale('es')));
    await settle(t); await settle(t);
    expect(config['strings']['v.good'], 'Buena'); expect(config['profiles'][1]['name'], 'Equilibrado'); expect(a.s.lang, 'es');
    expect(find.text('Turno'), findsOneWidget); expect(find.text('Vardiya'), findsNothing);
  });

  testWidgets('erişilebilirlik onayı: reddedilince ayar açılmaz, kabul edilince açılır', (t) async {
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    sent.clear();
    final go = find.widgetWithText(FilledButton, 'Turn on').first;
    await Scrollable.ensureVisible(t.element(go), alignment: .5); await settle(t); await t.tap(go); await settle(t);
    await t.tap(find.text('No, thanks')); await settle(t); await settle(t);
    expect(sent, isNot(contains('open'))); expect(a.s.consent, false);
    await t.tap(go); await settle(t);
    await t.tap(find.text('I agree, open settings')); await settle(t);
    expect(sent, contains('open')); expect(a.s.consent, true);
  });

  Future<void> tab(WidgetTester t, int i) async { await t.tap(find.byType(NavigationDestination).at(i)); await settle(t); }

  testWidgets('ekran yakalama: ayrı açıklama; okuma durunca vardiya içinden yeniden başlar', (t) async {
    more = {'overlay': true, 'notifications': true, 'location': true};
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    await t.runAsync(() => a.update((s) => s.reader = 'capture')); await settle(t);
    expect(config['consent'], false);
    sent.clear();
    await t.tap(find.text('Start screen reading')); await settle(t);
    expect(find.textContaining('whole screen, including other apps'), findsOneWidget);
    await t.tap(find.text('I agree')); await settle(t); await settle(t);
    expect(sent, contains('startShift')); expect(a.s.consentCapture, true); expect(a.s.consent, false); expect(config['consent'], true);
  });

  testWidgets('erişilebilirlik açık ama onay yoksa okuma hazır sayılmaz', (t) async {
    more = {'accessibility': true, 'readerRunning': true, 'notifications': true, 'location': true};
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    expect(a.readerReady, false); expect(a.problems, ['accessibility']);
    await t.runAsync(() => a.update((s) => s.consent = true));
    expect(a.readerReady, true); expect(a.problems, isEmpty);
  });

  testWidgets('telefon yedeğinden gelen onay geçersizdir', (t) async {
    more = {'fresh': true};
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    await t.runAsync(() async {
      await a.update((s) => s..consent = true..consentCapture = true); await a.prefs.setBool('asked.location', true);
      final b = AppState(a.store, Native(), a.prefs);
      await b.start(const Locale('en'));
      expect(b.s.consent, false); expect(b.s.consentCapture, false); expect(b.s.onboarded, true); expect(b.prefs.getBool('asked.location'), null);
      b.dispose();
    });
  });

  testWidgets('iPhone: yayın düğmesi açılmazsa Denetim Merkezi anlatılır', (t) async {
    broadcast = false;
    await boot(t, 'en', ios: true, onboarded: true, scale: 1);
    await t.tap(find.text('Start screen reading').first); await settle(t);
    expect(find.textContaining('Control Center'), findsOneWidget);
  });

  testWidgets('iş elle eklenir; geçersiz tutar kutunun altında yazar', (t) async {
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    await tab(t, 1);
    await t.tap(find.byTooltip('Add a trip')); await settle(t);
    final f = find.byType(TextField);
    await t.enterText(f.at(0), '0'); await t.tap(find.text('Save')); await settle(t);
    expect(find.text('Enter an amount above zero.'), findsOneWidget);
    await t.enterText(f.at(0), '31.50'); await t.enterText(f.at(1), '30'); await t.enterText(f.at(2), '9'); await t.tap(find.text('Save')); await settle(t);
    final o = (await t.runAsync(() => a.store.offers()))!.firstWhere((o) => o.id.startsWith('h'));
    expect(o.taken, true); expect(o.fare, 31.5); expect(o.verdict, 'good'); expect(o.cost, closeTo(9 * a.s.costPerDist, 1e-9)); expect(o.netHour, closeTo((31.5 - o.cost) * 2, 1e-9));
    expect(find.text('Add a trip'), findsNothing);
    await tab(t, 2);
    await t.scrollUntilVisible(find.text('Add expense'), 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable().last); await settle(t);
    await t.tap(find.text('Add expense')); await settle(t);
    await t.tap(find.text('Save')); await settle(t);
    expect(find.text('Enter an amount above zero.'), findsOneWidget);
  });

  testWidgets('saate bağlı profil ana ekranda seçili görünür; başkası seçilince otomatik geçiş kapanır', (t) async {
    more = {'accessibility': true, 'readerRunning': true, 'notifications': true, 'location': true};
    final a = await boot(t, 'en', ios: false, onboarded: true, scale: 1);
    await t.runAsync(() => a.update((s) { s.consent = true; s.autoProfile = true; s.activeProfile = 'balanced'; s.profiles.last.schedule = Schedule([1, 2, 3, 4, 5, 6, 7], 0, 0); })); await settle(t);
    ChoiceChip chip(String n) => t.widget(find.widgetWithText(ChoiceChip, n));
    expect(chip('Picky').selected, true); expect(chip('Balanced').selected, false);
    await t.tap(find.widgetWithText(ChoiceChip, 'Relaxed')); await settle(t);
    expect(a.s.autoProfile, false); expect(chip('Relaxed').selected, true);
  });

  testWidgets('teklif süzgeci: uygulama seçimi dönem değişince kaybolmaz, tek dokunuşla temizlenir', (t) async {
    final a = await boot(t, 'en', ios: true, onboarded: true, scale: 1);
    await t.runAsync(() async { // Lyft'in yalnız eski kaydı kalsın.
      await a.store.db.update('offers', {'platform': 'uber'}, where: "platform = 'lyft'");
      await a.store.db.update('offers', {'platform': 'lyft', 'ts': DateTime.now().subtract(const Duration(days: 40)).millisecondsSinceEpoch}, where: "id = 'o1'");
      a.touch(); await Future.delayed(const Duration(milliseconds: 100));
    });
    await t.tap(find.byType(NavigationDestination).at(1)); await settle(t);
    ChoiceChip chip(String n) => t.widget(find.widgetWithText(ChoiceChip, n));
    int shown() => int.parse(t.widget<Text>(find.textContaining(RegExp(r'^\d+ offers?,'))).data!.split(' ').first);
    await t.tap(find.text('All')); await settle(t);
    expect(shown(), (await t.runAsync(() => a.store.offers()))!.length); expect(chip('All apps').selected, true);
    await t.tap(find.widgetWithText(ChoiceChip, 'Lyft')); await settle(t);
    expect(shown(), 1); expect(find.byType(OfferTile), findsOneWidget);
    await t.tap(find.text('Today')); await settle(t);
    expect(shown(), 0, reason: 'bugün Lyft yok; başka uygulamanın teklifi gösterilmez'); expect(chip('Lyft').selected, true);
    await t.tap(find.text('Clear filters')); await settle(t);
    expect(shown(), greaterThan(0)); expect(chip('All apps').selected, true);
  });

  testWidgets('sayılar seçili dile göre yazılır', (t) async {
    final a = await boot(t, 'tr', ios: false, onboarded: true, scale: 1);
    expect(money(1234.5, r'$'), r'$1.234,50'); expect(percent(25), '%25'); expect(plain(25.5), '25,5'); expect(plain(1200), '1200');
    await t.runAsync(() => t.element(find.byType(Shell)).setLocale(const Locale('es'))); await settle(t); await settle(t);
    expect(money(1234.5, r'$'), r'$1,234.50'); expect(a.s.lang, 'es');
  });
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 120));
  }
}
