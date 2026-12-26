class AdminMetrics {
  const AdminMetrics({
    required this.totalUsers,
    required this.donors,
    required this.ngoAdmins,
    required this.verifiedNgos,
    required this.pendingNgos,
    required this.openRequests,
    required this.totalDonations,
    required this.openDonations,
    required this.completedDonations,
    required this.cancelledDonations,
    required this.activeSchedules,
    required this.enabledAutoRules,
    required this.totalRequestedItems,
    required this.totalFulfilledItems,
    required this.averageMatchScore,
    required this.matchCount,
    required this.byCategory,
    required this.pendingSyncChanges,
  });

  final int totalUsers;
  final int donors;
  final int ngoAdmins;
  final int verifiedNgos;
  final int pendingNgos;
  final int openRequests;
  final int totalDonations;
  final int openDonations;
  final int completedDonations;
  final int cancelledDonations;
  final int activeSchedules;
  final int enabledAutoRules;
  final int totalRequestedItems;
  final int totalFulfilledItems;
  final double averageMatchScore;

  /// How many stored matches the average is built from.
  final int matchCount;
  final Map<String, int> byCategory;
  final int pendingSyncChanges;

  int get totalNgos => verifiedNgos + pendingNgos;

  double get fulfillmentRate => totalRequestedItems == 0
      ? 0
      : (totalFulfilledItems / totalRequestedItems).clamp(0, 1);

  static const empty = AdminMetrics(
    totalUsers: 0,
    donors: 0,
    ngoAdmins: 0,
    verifiedNgos: 0,
    pendingNgos: 0,
    openRequests: 0,
    totalDonations: 0,
    openDonations: 0,
    completedDonations: 0,
    cancelledDonations: 0,
    activeSchedules: 0,
    enabledAutoRules: 0,
    totalRequestedItems: 0,
    totalFulfilledItems: 0,
    averageMatchScore: 0,
    matchCount: 0,
    byCategory: <String, int>{},
    pendingSyncChanges: 0,
  );
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.entityType,
    required this.entityId,
    required this.details,
    this.actorId,
    this.actorName,
    this.createdAt,
  });

  final String id;
  final String? actorId;
  final String? actorName;
  final String action;
  final String entityType;
  final String entityId;
  final String details;
  final DateTime? createdAt;
}
