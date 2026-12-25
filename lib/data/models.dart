import 'dart:convert';

double _d(dynamic v, [double or = 0]) => v is num ? v.toDouble() : or;
double? _dn(dynamic v) => v is num ? v.toDouble() : null;
List<String> _s(dynamic v) => v is List ? v.map((e) => '$e').toList() : [];

/// Teklifin hangi koşulda iyi, orta, kötü sayılacağı. Alan adları yerel motordaki Rules ile aynıdır.
class Rules {
  double hourGood, hourOk, distGood, distOk, minFare, maxPickupDist, maxPickupMin, maxTotalMin, minRating;
  bool useHour, useDist, net, matchAll, rejectMultiStop;
  List<String> avoid, prefer;

  /// Uygulama başına farklı hedef: yalnız değişen alanlar tutulur (hourGood, hourOk, distGood, distOk, minFare).
  Map<String, Map<String, double>> platforms;

  Rules({
    this.hourGood = 25, this.hourOk = 18, this.distGood = 1.5, this.distOk = 1, this.minFare = 5, this.maxPickupDist = 0,
    this.maxPickupMin = 0, this.maxTotalMin = 0, this.minRating = 0, this.useHour = true, this.useDist = true, this.net = true,
    this.matchAll = true, this.rejectMultiStop = false, List<String>? avoid, List<String>? prefer, Map<String, Map<String, double>>? platforms,
  }) : avoid = avoid ?? [], prefer = prefer ?? [], platforms = platforms ?? {};

  factory Rules.fromJson(Map j) => Rules(
    hourGood: _d(j['hourGood'], 25), hourOk: _d(j['hourOk'], 18), distGood: _d(j['distGood'], 1.5), distOk: _d(j['distOk'], 1),
    minFare: _d(j['minFare']), maxPickupDist: _d(j['maxPickupDist']), maxPickupMin: _d(j['maxPickupMin']),
    maxTotalMin: _d(j['maxTotalMin']), minRating: _d(j['minRating']), useHour: j['useHour'] ?? true, useDist: j['useDist'] ?? true,
    net: j['net'] ?? true, matchAll: j['matchAll'] ?? true, rejectMultiStop: j['rejectMultiStop'] ?? false,
    avoid: _s(j['avoid']), prefer: _s(j['prefer']),
    platforms: {for (final e in ((j['platforms'] as Map?) ?? {}).entries) '${e.key}': {for (final x in (e.value as Map).entries) '${x.key}': _d(x.value)}},
  );
  Map<String, dynamic> toJson() => {
    'hourGood': hourGood, 'hourOk': hourOk, 'distGood': distGood, 'distOk': distOk, 'minFare': minFare, 'maxPickupDist': maxPickupDist,
    'maxPickupMin': maxPickupMin, 'maxTotalMin': maxTotalMin, 'minRating': minRating, 'useHour': useHour, 'useDist': useDist, 'net': net,
    'matchAll': matchAll, 'rejectMultiStop': rejectMultiStop, 'avoid': avoid, 'prefer': prefer, 'platforms': platforms,
  };
}

class Schedule {
  List<int> days; // 1 = pazartesi … 7 = pazar
  int from, to; // gece yarısından beri dakika; from > to ise ertesi güne sarkar
  Schedule(this.days, this.from, this.to);
  factory Schedule.fromJson(Map j) => Schedule((j['days'] as List).cast<int>(), j['from'], j['to']);
  Map<String, dynamic> toJson() => {'days': days, 'from': from, 'to': to};
}

class Profile {
  String id, name;
  Rules rules;
  Schedule? schedule;
  Profile(this.id, this.name, this.rules, [this.schedule]);
  factory Profile.fromJson(Map j) => Profile(j['id'], j['name'], Rules.fromJson(j['rules'] ?? {}), j['schedule'] == null ? null : Schedule.fromJson(j['schedule']));
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'rules': rules.toJson(), if (schedule != null) 'schedule': schedule!.toJson()};
}

class Vehicle {
  String id, name;
  String kind; // gas | ev | none
  /// mil: mpg ya da mi/kWh · km: L/100 km ya da kWh/100 km
  double economy;
  double energyPrice; // galon/litre ya da kWh başına
  double upkeep, wear; // mil/km başına bakım ve değer kaybı
  double monthly, monthlyDist; // sigorta, taksit vb. ve aylık yol
  Vehicle({required this.id, required this.name, this.kind = 'gas', this.economy = 28, this.energyPrice = 3.3, this.upkeep = 0.08, this.wear = 0.1, this.monthly = 0, this.monthlyDist = 2000});
  factory Vehicle.fromJson(Map j) => Vehicle(
    id: j['id'], name: j['name'], kind: j['kind'] ?? 'gas', economy: _d(j['economy'], 28), energyPrice: _d(j['energyPrice'], 3.3),
    upkeep: _d(j['upkeep']), wear: _d(j['wear']), monthly: _d(j['monthly']), monthlyDist: _d(j['monthlyDist'], 2000),
  );
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'kind': kind, 'economy': economy, 'energyPrice': energyPrice, 'upkeep': upkeep, 'wear': wear, 'monthly': monthly, 'monthlyDist': monthlyDist};

  double energyPerDist(bool miles) {
    if (kind == 'none' || economy <= 0) return 0;
    return miles ? energyPrice / economy : energyPrice * economy / 100;
  }
  double fixedPerDist() => monthlyDist > 0 ? monthly / monthlyDist : 0;
  double costPerDist(bool miles) => energyPerDist(miles) + upkeep + wear + fixedPerDist();
}

class Settings {
  String lang, unit, currency, reader, theme;
  bool onboarded, consent, consentCapture, autoProfile, mileage, liveActivity, screenshots;
  String activeProfile, activeVehicle;
  List<Profile> profiles;
  List<Vehicle> vehicles;
  double extraMin, deadheadPct, tipPct, goalDay, goalWeek, mileRate;
  List<String> disabledPlatforms, metrics;
  double hudScale, voiceRate;
  int hudSeconds, maxShots, keepDays, weekStartDay, weekStartHour;
  bool hudReason, hudMap, hudNotify, voiceNumbers, voiceReason;
  /// Karar nasıl duyulur: `chime` kısa ses, `voice` konuşma, `off` sessiz.
  String sound, voiceOnly;

  Settings.fromJson(Map j)
    : lang = j['lang'] ?? 'en', unit = j['unit'] ?? 'mi', currency = j['currency'] ?? r'$', reader = j['reader'] ?? 'accessibility', theme = j['theme'] ?? 'system',
      onboarded = j['onboarded'] ?? false, consent = j['consent'] ?? false, consentCapture = j['consentCapture'] ?? false, autoProfile = j['autoProfile'] ?? false, mileage = j['mileage'] ?? true,
      liveActivity = j['liveActivity'] ?? true, screenshots = j['screenshots'] ?? false,
      activeProfile = j['activeProfile'] ?? 'balanced', activeVehicle = j['activeVehicle'] ?? 'car',
      profiles = ((j['profiles'] as List?) ?? []).map((e) => Profile.fromJson(e)).toList(),
      vehicles = ((j['vehicles'] as List?) ?? []).map((e) => Vehicle.fromJson(e)).toList(),
      extraMin = _d(j['extraMin']), deadheadPct = _d(j['deadheadPct']), tipPct = _d(j['tipPct']), goalDay = _d(j['goalDay'], 200), goalWeek = _d(j['goalWeek'], 1000), mileRate = _d(j['mileRate']),
      disabledPlatforms = _s(j['disabledPlatforms']), metrics = j['metrics'] == null ? ['netHour', 'netDist', 'total'] : _s(j['metrics']),
      hudScale = _d(j['hudScale'], 1), voiceRate = _d(j['voiceRate'], 1),
      hudSeconds = j['hudSeconds'] ?? 0, maxShots = j['maxShots'] ?? 200, keepDays = j['keepDays'] ?? 0, weekStartDay = j['weekStartDay'] ?? 1, weekStartHour = j['weekStartHour'] ?? 4,
      hudReason = j['hudReason'] ?? true, hudMap = j['hudMap'] ?? true, hudNotify = j['hudNotify'] ?? false,
      sound = j['sound'] ?? (j['voice'] == false ? 'off' : 'chime'), voiceNumbers = j['voiceNumbers'] ?? true, voiceReason = j['voiceReason'] ?? true, voiceOnly = j['voiceOnly'] ?? 'all';

  Map<String, dynamic> toJson() => {
    'lang': lang, 'unit': unit, 'currency': currency, 'reader': reader, 'theme': theme, 'onboarded': onboarded, 'consent': consent, 'consentCapture': consentCapture, 'autoProfile': autoProfile,
    'mileage': mileage, 'liveActivity': liveActivity, 'screenshots': screenshots, 'activeProfile': activeProfile, 'activeVehicle': activeVehicle,
    'profiles': [for (final p in profiles) p.toJson()], 'vehicles': [for (final v in vehicles) v.toJson()],
    'extraMin': extraMin, 'deadheadPct': deadheadPct, 'tipPct': tipPct, 'goalDay': goalDay, 'goalWeek': goalWeek, 'mileRate': mileRate,
    'disabledPlatforms': disabledPlatforms, 'metrics': metrics, 'hudScale': hudScale, 'voiceRate': voiceRate, 'hudSeconds': hudSeconds, 'maxShots': maxShots,
    'keepDays': keepDays, 'weekStartDay': weekStartDay, 'weekStartHour': weekStartHour, 'hudReason': hudReason, 'hudMap': hudMap, 'hudNotify': hudNotify,
    'sound': sound, 'voiceNumbers': voiceNumbers, 'voiceReason': voiceReason, 'voiceOnly': voiceOnly,
  };
  Settings copy() => Settings.fromJson(jsonDecode(jsonEncode(toJson())));

  bool get miles => unit == 'mi';
  Profile get profile => profiles.firstWhere((p) => p.id == activeProfile, orElse: () => profiles.first);
  Vehicle get vehicle => vehicles.firstWhere((v) => v.id == activeVehicle, orElse: () => vehicles.first);
  double get costPerDist => vehicle.costPerDist(miles);

  /// O an geçerli profil: saate bağlı olanın süresi geldiyse o, değilse seçili olan. Yerel motordaki Config.profile ile aynı kural.
  Profile profileAt(DateTime t) {
    if (autoProfile) {
      final m = t.hour * 60 + t.minute, d = t.weekday, prev = d == 1 ? 7 : d - 1;
      for (final p in profiles) {
        final s = p.schedule;
        if (s == null) continue;
        if (s.from < s.to ? s.days.contains(d) && m >= s.from && m < s.to : s.days.contains(d) && m >= s.from || s.days.contains(prev) && m < s.to) return p;
      }
    }
    return profile;
  }

  /// Yerel motorun okuduğu ayar. `strings`: kart, bildirim ve seste geçen sözcükler, seçili dilde.
  Map<String, dynamic> toNative(Map<String, String> strings, String Function(Profile) label) => {
    'unit': unit, 'lang': lang, 'reader': reader, 'consent': reader == 'capture' ? consentCapture : consent,
    'costs': {'perDist': costPerDist, 'extraMin': extraMin, 'deadheadPct': deadheadPct, 'tipPct': tipPct},
    'profiles': [for (final p in profiles) {...p.toJson(), 'name': label(p)}], 'activeProfile': activeProfile, 'autoProfile': autoProfile,
    'disabledPlatforms': disabledPlatforms,
    'hud': {'metrics': metrics, 'scale': hudScale, 'seconds': hudSeconds, 'reason': hudReason, 'map': hudMap, 'notify': hudNotify},
    'voice': {'mode': sound, 'numbers': voiceNumbers, 'reason': voiceReason, 'only': voiceOnly, 'rate': voiceRate},
    'mileage': mileage, 'liveActivity': liveActivity, 'screenshots': screenshots, 'maxShots': maxShots, 'strings': strings,
  };
}

/// Geçmişteki bir teklif. Mesafeler `unit` birimindedir.
class Offer {
  final Map<String, dynamic> row;
  Offer(this.row);
  String get id => row['id'];
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(row['ts']);
  String get platform => row['platform'];
  String? get product => row['product'];
  String get currency => row['currency'];
  double get fare => _d(row['fare']);
  double get tip => _d(row['tip']);
  double? get pickupMin => _dn(row['pickupMin']);
  double? get pickupDist => _dn(row['pickupDist']);
  double? get totalMin => _dn(row['totalMin']);
  double? get totalDist => _dn(row['totalDist']);
  String get unit => row['unit'];
  double? get rating => _dn(row['rating']);
  bool get multiStop => row['multiStop'] == 1;
  String? get pickup => row['pickup'];
  String? get drop => row['dropoff'];
  bool get hasCost => row['cost'] != null;
  double get cost => _d(row['cost']);
  double get net => _d(row['net']);
  double? get grossHour => _dn(row['grossHour']);
  double? get grossDist => _dn(row['grossDist']);
  double? get netHour => _dn(row['netHour']);
  double? get netDist => _dn(row['netDist']);
  String get verdict => row['verdict'];
  List<String> get reasons => _s(jsonDecode(row['reasons'] ?? '[]'));
  String get profile => row['profile'] ?? '';

  /// seen | auto (kabul edildiği tahmin edildi) | accepted | skipped
  String get status => row['status'];
  bool get taken => status == 'accepted' || status == 'auto';
  double? get earned => _dn(row['earned']);
  double get income => earned ?? fare;
  String? get shot => row['shot'];
}

class Shift {
  final String id;
  final DateTime start;
  final DateTime? end;
  final double meters;

  /// O günkü araç masrafı, metre başına. Yakıt fiyatı ya da araç sonradan değişince eski kâr değişmez.
  final double? cost;
  Shift(this.id, this.start, this.end, this.meters, [this.cost]);
  factory Shift.fromRow(Map r) => Shift(r['id'], DateTime.fromMillisecondsSinceEpoch(r['start']), r['end'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['end']), _d(r['meters']), _dn(r['cost']));
  Duration duration(DateTime now) => (end ?? now).difference(start);
}

/// Gider (amount > 0, kind = expense) ya da ek gelir (kind = income).
class Entry {
  final String id, kind, category, note;
  final DateTime time;
  final double amount;
  Entry(this.id, this.kind, this.category, this.time, this.amount, this.note);
  factory Entry.fromRow(Map r) => Entry(r['id'], r['kind'], r['category'], DateTime.fromMillisecondsSinceEpoch(r['ts']), _d(r['amount']), r['note'] ?? '');
  Map<String, dynamic> toRow() => {'id': id, 'kind': kind, 'category': category, 'ts': time.millisecondsSinceEpoch, 'amount': amount, 'note': note};
}

const expenseCategories = ['fuel', 'charging', 'maintenance', 'insurance', 'carPayment', 'toll', 'parking', 'wash', 'phone', 'food', 'other'];

const platformNames = {
  'uber': 'Uber', 'uber_eats': 'Uber Eats', 'lyft': 'Lyft', 'doordash': 'DoorDash', 'grubhub': 'Grubhub', 'instacart': 'Instacart', 'spark': 'Spark',
  'amazon_flex': 'Amazon Flex', 'roadie': 'Roadie', 'empower': 'Empower', 'bolt': 'Bolt', 'hopp': 'Hopp', 'freenow': 'Freenow', 'indrive': 'inDrive', 'didi': 'DiDi', '99': '99',
};
