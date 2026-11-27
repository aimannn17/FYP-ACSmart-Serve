import '../utils/formatters.dart';

// =====================================================
// AC CARE PLANS + PLAN SETTINGS  (document: settings/plans)
//
// The ONE place the plan prices and benefits live. The admin edits
// them in the admin app (Settings -> AC Care plans). Every app, the
// security rules and the payment Cloud Function read this same
// document, so a price or a discount can never be decided by a phone.
//
// Money is always saved in SEN (whole numbers: RM15.00 = 1500), so
// there are no rounding mistakes. formatRM() turns it into "RM15.00".
//
// If the document does not exist yet, CareSettings.defaults is used
// (the proposed prices and benefits below).
// =====================================================

/// RM15.00 from 1500 sen. Negative amounts get a minus sign: -RM5.00.
String formatRM(int sen) {
  final negative = sen < 0;
  final s = sen.abs();
  final ringgit = s ~/ 100;
  final cents = (s % 100).toString().padLeft(2, '0');
  // 1,250.00
  final digits = ringgit.toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return '${negative ? '-' : ''}RM$grouped.$cents';
}

/// "RM15" for whole ringgit, otherwise "RM15.50" (used for plan prices).
String formatRMShort(int sen) => sen % 100 == 0 ? 'RM${sen ~/ 100}' : formatRM(sen);

/// Reads a whole number of sen from Firestore (int, double or text).
int asSen(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

class PlanIds {
  PlanIds._();
  static const String basic = 'basic';
  static const String standard = 'standard';
  static const String premium = 'premium';
  static const List<String> all = [basic, standard, premium];

  /// Old subscriptions only saved the plan NAME ("Standard Care").
  static String fromName(String name) {
    final n = name.toLowerCase();
    if (n.contains('premium')) return premium;
    if (n.contains('standard')) return standard;
    if (n.contains('basic')) return basic;
    return '';
  }
}

class CarePlan {
  const CarePlan({
    required this.id,
    required this.name,
    required this.priceSen,
    required this.freeServicesPerYear,
    required this.discountPercent,
    required this.freeTransport,
    required this.reServiceDays,
    required this.priority,
    required this.intervalMonths,
    required this.sameTechnician,
    required this.gasCheck,
    required this.detailedHistory,
    required this.fastVisitTarget,
  });

  final String id;
  final String name;

  /// Monthly price for ONE covered AC unit, in sen.
  final int priceSen;

  /// Free general services per covered AC unit per subscription year.
  final int freeServicesPerYear;

  /// Discount on repair labour and spare parts (0-50).
  final int discountPercent;

  /// No transport fee inside the service area.
  final bool freeTransport;

  /// Workmanship re-service period after a completed job (days).
  final int reServiceDays;

  /// Booking priority: 2 = highest (Premium), 1 = Standard,
  /// 0 = normal queue (Basic and customers without a plan).
  final int priority;

  /// Maintenance interval in months (Basic 12, Standard 6, Premium 3).
  final int intervalMonths;

  /// Try to send the technician who serviced this AC last time.
  final bool sameTechnician;

  /// Gas pressure and leak check during maintenance visits.
  final bool gasCheck;

  /// Detailed service history + maintenance recommendations page.
  final bool detailedHistory;

  /// Aim for a same-day or next-day visit (when a technician is free).
  final bool fastVisitTarget;

  String get priceText => formatRMShort(priceSen);

  factory CarePlan.fromMap(String id, Map<String, dynamic>? m, CarePlan fallback) {
    if (m == null) return fallback;
    return CarePlan(
      id: id,
      name: asText(m['name'], fallback.name),
      priceSen: asSen(m['priceSen'], fallback.priceSen),
      freeServicesPerYear: asInt(m['freeServicesPerYear'], fallback.freeServicesPerYear),
      discountPercent: asInt(m['discountPercent'], fallback.discountPercent),
      freeTransport: m['freeTransport'] is bool ? m['freeTransport'] as bool : fallback.freeTransport,
      reServiceDays: asInt(m['reServiceDays'], fallback.reServiceDays),
      priority: asInt(m['priority'], fallback.priority),
      intervalMonths: asInt(m['intervalMonths'], fallback.intervalMonths),
      sameTechnician: m['sameTechnician'] is bool ? m['sameTechnician'] as bool : fallback.sameTechnician,
      gasCheck: m['gasCheck'] is bool ? m['gasCheck'] as bool : fallback.gasCheck,
      detailedHistory: m['detailedHistory'] is bool ? m['detailedHistory'] as bool : fallback.detailedHistory,
      fastVisitTarget: m['fastVisitTarget'] is bool ? m['fastVisitTarget'] as bool : fallback.fastVisitTarget,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'priceSen': priceSen,
        'freeServicesPerYear': freeServicesPerYear,
        'discountPercent': discountPercent,
        'freeTransport': freeTransport,
        'reServiceDays': reServiceDays,
        'priority': priority,
        'intervalMonths': intervalMonths,
        'sameTechnician': sameTechnician,
        'gasCheck': gasCheck,
        'detailedHistory': detailedHistory,
        'fastVisitTarget': fastVisitTarget,
      };

  CarePlan copyWith({
    String? name,
    int? priceSen,
    int? freeServicesPerYear,
    int? discountPercent,
    bool? freeTransport,
    int? reServiceDays,
    int? priority,
    int? intervalMonths,
    bool? sameTechnician,
    bool? gasCheck,
    bool? detailedHistory,
    bool? fastVisitTarget,
  }) =>
      CarePlan(
        id: id,
        name: name ?? this.name,
        priceSen: priceSen ?? this.priceSen,
        freeServicesPerYear: freeServicesPerYear ?? this.freeServicesPerYear,
        discountPercent: discountPercent ?? this.discountPercent,
        freeTransport: freeTransport ?? this.freeTransport,
        reServiceDays: reServiceDays ?? this.reServiceDays,
        priority: priority ?? this.priority,
        intervalMonths: intervalMonths ?? this.intervalMonths,
        sameTechnician: sameTechnician ?? this.sameTechnician,
        gasCheck: gasCheck ?? this.gasCheck,
        detailedHistory: detailedHistory ?? this.detailedHistory,
        fastVisitTarget: fastVisitTarget ?? this.fastVisitTarget,
      );

  /// The benefit lines shown on plan cards. English values: the
  /// screens translate them with tr(text, values).
  List<BenefitLine> benefits(CareSettings s) => [
        BenefitLine(
          freeServicesPerYear == 1
              ? '1 free general service per year, per covered AC unit'
              : '{n} free general services per year, per covered AC unit',
          {'n': freeServicesPerYear},
        ),
        if (discountPercent > 0)
          BenefitLine('{p}% discount on repair labour and spare parts', {'p': discountPercent}),
        if (priority >= 2)
          const BenefitLine('Highest booking priority')
        else if (priority == 1)
          const BenefitLine('Priority booking (your requests are highlighted for the admin)')
        else
          const BenefitLine('Normal booking queue'),
        if (fastVisitTarget) const BenefitLine('Target same-day or next-day visit when a technician is available'),
        if (freeTransport)
          BenefitLine('Free transport fee inside the service area (normally {fee})', {'fee': formatRM(s.transportFeeSen)}),
        if (reServiceDays > 0) BenefitLine('{d}-day workmanship re-service', {'d': reServiceDays}),
        if (sameTechnician) const BenefitLine('Same technician when available'),
        if (gasCheck) const BenefitLine('Gas pressure and leak check during maintenance visits'),
        if (detailedHistory) const BenefitLine('Detailed service history and maintenance recommendations'),
        BenefitLine('Maintenance reminder every {m} months', {'m': intervalMonths}),
        const BenefitLine('Digital service reports with before and after photos'),
      ];
}

/// One benefit sentence (English key + values for tr()).
class BenefitLine {
  const BenefitLine(this.text, [this.values = const {}]);
  final String text;
  final Map<String, Object> values;
}

class CareSettings {
  const CareSettings({
    required this.plans,
    required this.generalServiceFeeSen,
    required this.transportFeeSen,
    required this.serviceAreaStates,
    required this.maxUnits,
    required this.renewDays,
    required this.terms,
    this.exists = false,
  });

  /// basic / standard / premium
  final Map<String, CarePlan> plans;

  /// Normal price of one general service (one AC unit). This is the
  /// amount a free general service covers.
  final int generalServiceFeeSen;

  /// Normal transport fee for one job.
  final int transportFeeSen;

  /// Free transport applies when the service address is in one of these
  /// states (users pick the state from the address form list).
  final List<String> serviceAreaStates;

  /// Most AC units one plan can cover.
  final int maxUnits;

  /// One paid period (a month) in days.
  final int renewDays;

  /// Customer-facing terms (admin can edit the wording).
  final CareTerms terms;

  /// false = settings/plans does not exist yet (defaults in use).
  final bool exists;

  List<CarePlan> get ordered => [for (final id in PlanIds.all) ?plans[id]];

  CarePlan? plan(String id) => plans[id];

  CarePlan? planByName(String name) => plans[PlanIds.fromName(name)] ?? plans[name];

  /// Exact match with the state picked in the address form (the
  /// security rules compare the same way).
  bool inServiceArea(String state) => state.isNotEmpty && serviceAreaStates.contains(state);

  static const CareSettings defaults = CareSettings(
    plans: {
      PlanIds.basic: CarePlan(
        id: PlanIds.basic,
        name: 'Basic Care',
        priceSen: 1500,
        freeServicesPerYear: 1,
        discountPercent: 5,
        freeTransport: false,
        reServiceDays: 14,
        priority: 0,
        intervalMonths: 12,
        sameTechnician: false,
        gasCheck: false,
        detailedHistory: false,
        fastVisitTarget: false,
      ),
      PlanIds.standard: CarePlan(
        id: PlanIds.standard,
        name: 'Standard Care',
        priceSen: 2500,
        freeServicesPerYear: 2,
        discountPercent: 10,
        freeTransport: true,
        reServiceDays: 30,
        priority: 1,
        intervalMonths: 6,
        sameTechnician: true,
        gasCheck: false,
        detailedHistory: false,
        fastVisitTarget: false,
      ),
      PlanIds.premium: CarePlan(
        id: PlanIds.premium,
        name: 'Premium Care',
        priceSen: 4000,
        freeServicesPerYear: 4,
        discountPercent: 15,
        freeTransport: true,
        reServiceDays: 30,
        priority: 2,
        intervalMonths: 3,
        sameTechnician: true,
        gasCheck: true,
        detailedHistory: true,
        fastVisitTarget: true,
      ),
    },
    generalServiceFeeSen: 8000,
    transportFeeSen: 3000,
    serviceAreaStates: ['Selangor', 'W.P. Kuala Lumpur', 'W.P. Putrajaya'],
    maxUnits: 5,
    renewDays: 30,
    terms: CareTerms.defaults,
  );

  factory CareSettings.fromMap(Map<String, dynamic>? m) {
    if (m == null) return defaults;
    final rawPlans = m['plans'] is Map ? Map<String, dynamic>.from(m['plans'] as Map) : const <String, dynamic>{};
    final plans = <String, CarePlan>{
      for (final id in PlanIds.all)
        id: CarePlan.fromMap(
          id,
          rawPlans[id] is Map ? Map<String, dynamic>.from(rawPlans[id] as Map) : null,
          defaults.plans[id]!,
        ),
    };
    final states = (m['serviceAreaStates'] is List)
        ? (m['serviceAreaStates'] as List).map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
        : defaults.serviceAreaStates;
    return CareSettings(
      plans: plans,
      generalServiceFeeSen: asSen(m['generalServiceFeeSen'], defaults.generalServiceFeeSen),
      transportFeeSen: asSen(m['transportFeeSen'], defaults.transportFeeSen),
      serviceAreaStates: states,
      maxUnits: asInt(m['maxUnits'], defaults.maxUnits),
      renewDays: asInt(m['renewDays'], defaults.renewDays),
      terms: CareTerms.fromMap(m['terms'] is Map ? Map<String, dynamic>.from(m['terms'] as Map) : null),
      exists: true,
    );
  }

  Map<String, dynamic> toMap() => {
        'plans': {for (final p in plans.values) p.id: p.toMap()},
        'generalServiceFeeSen': generalServiceFeeSen,
        'transportFeeSen': transportFeeSen,
        'serviceAreaStates': serviceAreaStates,
        'maxUnits': maxUnits,
        'renewDays': renewDays,
        'terms': terms.toMap(),
      };

  CareSettings copyWith({
    Map<String, CarePlan>? plans,
    int? generalServiceFeeSen,
    int? transportFeeSen,
    List<String>? serviceAreaStates,
    int? maxUnits,
    int? renewDays,
    CareTerms? terms,
  }) =>
      CareSettings(
        plans: plans ?? this.plans,
        generalServiceFeeSen: generalServiceFeeSen ?? this.generalServiceFeeSen,
        transportFeeSen: transportFeeSen ?? this.transportFeeSen,
        serviceAreaStates: serviceAreaStates ?? this.serviceAreaStates,
        maxUnits: maxUnits ?? this.maxUnits,
        renewDays: renewDays ?? this.renewDays,
        terms: terms ?? this.terms,
        exists: exists,
      );

  /// Problems with values the admin typed (empty = fine). The admin
  /// app checks them before saving.
  List<String> problems() {
    final out = <String>[];
    for (final p in plans.values) {
      if (p.name.trim().isEmpty) out.add('${p.id}: the plan needs a name.');
      if (p.priceSen < 100 || p.priceSen > 100000) out.add('${p.name}: price must be between RM1 and RM1,000.');
      if (p.freeServicesPerYear < 0 || p.freeServicesPerYear > 12) out.add('${p.name}: free services must be 0 to 12.');
      if (p.discountPercent < 0 || p.discountPercent > 50) out.add('${p.name}: discount must be 0 to 50%.');
      if (p.reServiceDays < 0 || p.reServiceDays > 90) out.add('${p.name}: re-service days must be 0 to 90.');
      if (p.intervalMonths < 1 || p.intervalMonths > 24) out.add('${p.name}: maintenance interval must be 1 to 24 months.');
      if (p.priority < 0 || p.priority > 2) out.add('${p.name}: priority must be 0, 1 or 2.');
    }
    if (generalServiceFeeSen < 0 || generalServiceFeeSen > 100000) out.add('General service fee must be RM0 to RM1,000.');
    if (transportFeeSen < 0 || transportFeeSen > 50000) out.add('Transport fee must be RM0 to RM500.');
    if (maxUnits < 1 || maxUnits > 10) out.add('Most AC units per plan must be 1 to 10.');
    if (renewDays < 28 || renewDays > 31) out.add('A paid period must be 28 to 31 days.');
    return out;
  }
}

/// What the customer is told about the plans. Saved in English; the
/// default wording has a Malay translation in the phone app.
class CareTerms {
  const CareTerms({
    required this.generalService,
    required this.exclusions,
    required this.reService,
    required this.allowance,
    required this.priority,
    required this.discount,
    required this.renewal,
  });

  final String generalService;
  final String exclusions;
  final String reService;
  final String allowance;
  final String priority;
  final String discount;
  final String renewal;

  static const CareTerms defaults = CareTerms(
    generalService:
        'A free general service is a standard cleaning of ONE covered AC unit: washing the air filters, cleaning the indoor coil and blower fan without taking the unit apart, flushing the drain tray and drain pipe, rinsing the outdoor unit, and a basic check of cooling, airflow and power.',
    exclusions:
        'Not included and charged separately: spare parts, refrigerant (gas) top-ups, chemical overhaul (taking the unit apart), major repairs, installation or moving of units, and any work on AC units that are not covered by your plan.',
    reService:
        'If the same problem comes back within your plan\'s re-service period after a completed job, the technician fixes it again with no labour or service charge. Spare parts, gas, new faults, misuse, power problems and units worked on by others are not covered.',
    allowance:
        'Free general services are counted for each covered AC unit and each subscription year (12 months from the plan start). Unused free services do not roll over to the next year. A free service is only used when the job is completed, never for an unfinished visit or a return visit for the same job.',
    priority:
        'Priority decides the booking order only. The visit time still depends on technician availability, distance and the appointment you choose. Same-day or next-day visits for Premium Care are a target, not a promise.',
    discount:
        'The plan discount applies to repair labour and spare parts on jobs completed while the plan is active. It does not apply to general service fees, gas top-ups, transport or other charges, and it is never added twice.',
    renewal:
        'Each payment covers one month. There is no automatic charge: before the month ends we remind you to renew. If you do not renew, the plan stops at the end of the paid month and its benefits stop too. Changing to another plan starts a new month on the new plan straight away; the unused days of the old plan are not refunded.',
  );

  factory CareTerms.fromMap(Map<String, dynamic>? m) {
    if (m == null) return defaults;
    return CareTerms(
      generalService: asText(m['generalService'], defaults.generalService),
      exclusions: asText(m['exclusions'], defaults.exclusions),
      reService: asText(m['reService'], defaults.reService),
      allowance: asText(m['allowance'], defaults.allowance),
      priority: asText(m['priority'], defaults.priority),
      discount: asText(m['discount'], defaults.discount),
      renewal: asText(m['renewal'], defaults.renewal),
    );
  }

  Map<String, dynamic> toMap() => {
        'generalService': generalService,
        'exclusions': exclusions,
        'reService': reService,
        'allowance': allowance,
        'priority': priority,
        'discount': discount,
        'renewal': renewal,
      };

  /// (title, text) pairs in the order customers read them.
  List<MapEntry<String, String>> get sections => [
        MapEntry('What a free general service includes', generalService),
        MapEntry('Not included (charged separately)', exclusions),
        MapEntry('Free services each year', allowance),
        MapEntry('Plan discount', discount),
        MapEntry('Workmanship re-service', reService),
        MapEntry('Booking priority', priority),
        MapEntry('Payment and renewal', renewal),
      ];
}
