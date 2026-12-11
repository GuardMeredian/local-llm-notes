/// Метрики, которые вносит пациент, и их карточки: единицы, шаг ввода,
/// правдоподобные пределы (защита от опечатки), клинические пресеты порогов.
library;

/// Тип записи в дневнике: либо артериальное давление (САД/ДАД + пульс),
/// либо глюкоза капиллярная.
enum ReadingType { bp, glucose }

/// Измеряемая величина, для которой врач задаёт свой порог.
enum MetricType {
  bpSystolic('САД', 'систолическое'),
  bpDiastolic('ДАД', 'диастолическое'),
  pulse('ЧСС', 'пульс'),
  glucose('Глюкоза', 'глюкоза крови');

  const MetricType(this.short, this.long);

  /// Короткая подпись для кнопок и графиков.
  final String short;

  /// Полная подпись для отчётов и объяснений.
  final String long;

  String get unit => this == MetricType.glucose ? 'ммоль/л' : 'мм рт. ст.';

  int get decimals => this == MetricType.glucose ? 1 : 0;

  bool get isInteger => this != MetricType.glucose;

  /// Диапазон ввода на клавиатуре: за его пределы пациент не выйдет —
  /// это защита от «1888» вместо «188», а не медицинское ограничение.
  (double, double) get inputRange => switch (this) {
        MetricType.bpSystolic => (60, 260),
        MetricType.bpDiastolic => (35, 160),
        MetricType.pulse => (30, 200),
        MetricType.glucose => (1.0, 35.0),
      };

  /// Шаг крупных кнопок «+ / −» на экране пациента.
  double get step => this == MetricType.glucose ? 0.1 : (this == MetricType.pulse ? 1 : 2);

  /// Метрики одной записи данного типа.
  static List<MetricType> ofReading(ReadingType type) => switch (type) {
        ReadingType.bp => const [MetricType.bpSystolic, MetricType.bpDiastolic, MetricType.pulse],
        ReadingType.glucose => const [MetricType.glucose],
      };

  /// Метрики, по которым врач обязан задать пороги (пульс — справочно).
  static const List<MetricType> thresholded = [
    MetricType.bpSystolic,
    MetricType.bpDiastolic,
    MetricType.pulse,
    MetricType.glucose,
  ];
}

/// Быстрые чипы-обстоятельства: одно касание, чтобы куратор понял контекст.
class ReadingContext {
  const ReadingContext(this.id, this.label, this.type);

  final String id;
  final String label;
  final ReadingType type;

  static const List<ReadingContext> bpContexts = [
    ReadingContext('headache', 'головная боль', ReadingType.bp),
    ReadingContext('chest', 'давит в груди', ReadingType.bp),
    ReadingContext('dyspnea', 'одышка', ReadingType.bp),
    ReadingContext('dizzy', 'головокружение', ReadingType.bp),
    ReadingContext('meds_skipped', 'пропустил таблетку', ReadingType.bp),
    ReadingContext('morning', 'утро', ReadingType.bp),
  ];

  static const List<ReadingContext> glucoseContexts = [
    ReadingContext('fasting', 'натощак', ReadingType.glucose),
    ReadingContext('after_meal', 'после еды', ReadingType.glucose),
    ReadingContext('sweets', 'сладкое', ReadingType.glucose),
    ReadingContext('insulin', 'после инсулина', ReadingType.glucose),
    ReadingContext('shaky', 'дрожь, пот', ReadingType.glucose),
  ];

  static List<ReadingContext> ofReading(ReadingType type) =>
      type == ReadingType.bp ? bpContexts : glucoseContexts;

  static String? labelOf(ReadingType type, String? id) {
    if (id == null) return null;
    for (final c in ofReading(type)) {
      if (c.id == id) return c.label;
    }
    return null;
  }
}
