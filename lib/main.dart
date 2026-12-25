import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_state.dart';
import 'data/native.dart';
import 'data/store.dart';
import 'logic/defaults.dart';
import 'ui/earnings.dart';
import 'ui/home.dart';
import 'ui/offers.dart';
import 'ui/onboarding.dart';
import 'ui/settings.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  final state = AppState(await Store.open(), Native(), await SharedPreferences.getInstance());
  runApp(localized(state));
}

const locales = [Locale('en'), Locale('es'), Locale('tr')];
Widget localized(AppState state) => EasyLocalization(
  supportedLocales: locales, path: 'assets/i18n', fallbackLocale: const Locale('en'), useOnlyLangCode: true,
  child: ChangeNotifierProvider.value(value: state, child: const GreenFareApp()),
);

class GreenFareApp extends StatelessWidget {
  const GreenFareApp({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return MaterialApp(
      title: 'GreenFare', debugShowCheckedModeBanner: false,
      localizationsDelegates: context.localizationDelegates, supportedLocales: context.supportedLocales, locale: context.locale,
      theme: theme(Brightness.light), darkTheme: theme(Brightness.dark),
      themeMode: !a.ready ? ThemeMode.system : switch (a.s.theme) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
      home: const _Gate(),
    );
  }
}

/// Sözcükler ancak MaterialApp'in içinde hazırdır; yerel karta giden metinler burada kurulmazsa çevrilmemiş kalır.
class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  String? _lang;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l = Localizations.localeOf(context);
    if (_lang == l.languageCode) return;
    _lang = l.languageCode;
    setNumberLocale(l.languageCode, WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? '');
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) context.read<AppState>().start(l); });
  }
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppState>();
    return !a.ready ? const Scaffold() : a.s.onboarded ? const Shell() : const Onboarding();
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _i = 0;
  @override
  Widget build(BuildContext context) {
    context.watch<AppState>(); // Dil değişince başlık ve alt menü de yenilensin.
    final titles = ['tab.shift'.tr(), 'tab.offers'.tr(), 'tab.earnings'.tr(), 'tab.settings'.tr()];
    return Scaffold(
      appBar: AppBar(title: Text(_i == 0 ? 'GreenFare' : titles[_i])),
      body: SafeArea(child: IndexedStack(index: _i, children: [HomeTab(onAllOffers: () => setState(() => _i = 1)), const OffersTab(), const EarningsTab(), const SettingsTab()])),
      bottomNavigationBar: NavigationBar(selectedIndex: _i, onDestinationSelected: (i) => setState(() => _i = i), destinations: [
        for (final (i, x) in [(Icons.radar_outlined, Icons.radar), (Icons.list_alt_outlined, Icons.list_alt), (Icons.bar_chart_outlined, Icons.bar_chart), (Icons.settings_outlined, Icons.settings)].indexed) NavigationDestination(icon: Icon(x.$1), selectedIcon: Icon(x.$2), label: titles[i]),
      ]),
    );
  }
}
