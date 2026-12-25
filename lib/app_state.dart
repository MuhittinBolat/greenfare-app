import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data/models.dart';
import 'data/native.dart';
import 'data/store.dart';
import 'logic/defaults.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  final Store store;
  final Native native;
  final SharedPreferences prefs;
  Settings? _s;
  Settings get s => _s!;
  bool get ready => _s != null;

  /// Veritabanı her değiştiğinde artar; ekranlar bunu görüp yeniden okur.
  int revision = 0;
  Map<String, dynamic> health = {};
  Shift? shift;
  Map? practice;
  StreamSubscription? _sub;
  Timer? _tick;
  bool _syncing = false, _again = false;

  AppState(this.store, this.native, this.prefs);

  /// Dil hazır olunca bir kez çağrılır; dil değişince yalnız sözcükler yenilenir.
  Future<void> start(Locale locale) async {
    if (_s == null) {
      final raw = prefs.getString('settings');
      Settings? loaded;
      if (raw != null) { try { loaded = Settings.fromJson(jsonDecode(raw)); } catch (_) {} }
      if (loaded == null || loaded.profiles.isEmpty || loaded.vehicles.isEmpty) {
        loaded = defaultSettings(region: WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? '');
      }
      _s = loaded;
      WidgetsBinding.instance.addObserver(this);
      _sub = native.changes.listen((_) => sync(), onError: (_) {});
      _tick = Timer.periodic(const Duration(seconds: 5), (_) { if (shift != null) refresh(); });
    }
    s.lang = locale.languageCode;
    await _save();
    await sync();
    await store.purge(s.keepDays, DateTime.now());
    notifyListeners();
  }

  Future<void> _save() async {
    await prefs.setString('settings', jsonEncode(s.toJson()));
    try { await native.setConfig(s.toNative(nativeStrings(), (p) => p.label)); } catch (_) {}
  }

  Future<void> update(void Function(Settings s) change) async {
    change(s);
    notifyListeners();
    await _save();
  }
  Future<void> replaceSettings(Settings n) async {
    n.lang = s.lang;
    _s = n;
    notifyListeners();
    await _save();
  }

  /// Yerel kutuyu boşaltır, vardiya ve izin durumunu yeniler.
  Future<void> sync() async {
    if (_syncing) { _again = true; return; }
    _syncing = true;
    do {
      _again = false;
      try {
        final text = await native.drain();
        if (text.isNotEmpty) {
          final r = await store.importInbox(text);
          await native.ack();
          if (r.practice != null) practice = r.practice;
          revision++;
        }
      } catch (e) { debugPrint('sync: $e'); }
      await refresh();
    } while (_again);
    _syncing = false;
  }

  Future<void> refresh() async {
    try {
      health = await native.health();
      final j = await native.shift();
      shift = j == null ? null : Shift(j['id'], DateTime.fromMillisecondsSinceEpoch(j['start']), null, (j['meters'] as num? ?? 0).toDouble());
    } catch (_) {}
    notifyListeners();
  }

  void touch() { revision++; notifyListeners(); }

  Future<bool> startShift() async {
    final ok = await native.startShift();
    await refresh();
    return ok;
  }
  Future<void> stopShift() async { await native.stopShift(); await sync(); }

  /// Örnek teklifi gerçek yoldan geçirir. Vardiya kapalıysa deneme süresince açılır, sonra kapanır.
  Future<void> runPractice(bool good) async {
    practice = null;
    final own = shift == null;
    if (own) await native.startShift();
    await native.practice(practiceCard(good: good, miles: s.miles, currency: s.currency));
    await Future.delayed(const Duration(milliseconds: 900));
    await sync();
    if (own) { await Future.delayed(const Duration(seconds: 6)); await stopShift(); }
  }

  bool get isIOS => health['platform'] == 'ios';
  bool ok(String k) => health[k] == true;

  /// Teklif okuyan yol şu anda hazır mı?
  bool get readerReady => isIOS ? ok('captureRunning') : (s.reader == 'capture' ? ok('captureRunning') && ok('overlay') : ok('accessibility') && ok('readerRunning'));

  /// Vardiyadan önce düzeltilmesi gereken izinler.
  List<String> get problems => [
    if (!isIOS && health.isNotEmpty && s.reader == 'accessibility' && !ok('accessibility')) 'accessibility',
    if (!isIOS && health.isNotEmpty && s.reader == 'accessibility' && ok('accessibility') && !ok('readerRunning')) 'restartReader',
    if (!isIOS && health.isNotEmpty && s.reader == 'capture' && !ok('overlay')) 'overlay',
    if (health.isNotEmpty && !ok('notifications')) 'notifications',
    if (health.isNotEmpty && s.mileage && !ok('location')) 'location',
  ];

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) sync(); }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _sub?.cancel(); _tick?.cancel(); super.dispose(); }
}
