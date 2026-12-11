/// Общий домен приложения «Диспансер на связи».
///
/// Приложение **не ставит диагнозы**: оно фиксирует значения пациента и
/// сравнивает их с порогами, которые назначил лечащий врач. Вся логика
/// сравнения lives здесь, поэтому сервер и клиент не могут разойтись.
library;

export 'src/format.dart';
export 'src/json_utils.dart';
export 'src/metrics.dart';
export 'src/models.dart';
export 'src/zone_engine.dart';
