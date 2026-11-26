/// Contagem de mensagens reportada pelo item CAT034/070.
class Cat34MessageCount {
  final String type;
  final int count;

  const Cat34MessageCount({required this.type, required this.count});
}

/// Cópia dos dados de serviço do sensor obtidos de uma mensagem CAT034 norte.
class Cat34NorthSnapshot {
  final double? timeOfDaySeconds;
  final double? antennaRotationPeriodSeconds;
  final Map<String, Object?> systemConfigurationAndStatus;
  final List<Cat34MessageCount> messageCounts;

  const Cat34NorthSnapshot({
    required this.timeOfDaySeconds,
    required this.antennaRotationPeriodSeconds,
    required this.systemConfigurationAndStatus,
    required this.messageCounts,
  });

  factory Cat34NorthSnapshot.fromRecord(Map<String, dynamic> record) {
    final rawStatus = record['systemConfigurationAndStatus'];
    final rawCounts = record['messageCounts'];

    return Cat34NorthSnapshot(
      timeOfDaySeconds: (record['todSeconds'] as num?)?.toDouble(),
      antennaRotationPeriodSeconds: (record['rotationPeriodSec'] as num?)
          ?.toDouble(),
      systemConfigurationAndStatus: rawStatus is Map
          ? Map<String, Object?>.from(rawStatus)
          : const {},
      messageCounts: rawCounts is List
          ? rawCounts
                .whereType<Map>()
                .map(
                  (entry) => Cat34MessageCount(
                    type: entry['type'].toString(),
                    count: (entry['count'] as num).toInt(),
                  ),
                )
                .toList()
          : const [],
    );
  }
}
