/// Domain enums shared by the database, repositories and UI.
///
/// Every enum is persisted by its [Enum.name] so schema changes are explicit
/// and never depend on declaration order.
library;

T enumFromName<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null) return fallback;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

T? enumFromNameOrNull<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

enum UserRole {
  donor('Donor'),
  ngoAdmin('NGO partner'),
  admin('Administrator');

  const UserRole(this.label);
  final String label;

  static UserRole parse(String? value) =>
      enumFromName(values, value, UserRole.donor);
}

enum VerificationStatus {
  pending('Pending review'),
  verified('Verified'),
  rejected('Rejected'),
  suspended('Suspended');

  const VerificationStatus(this.label);
  final String label;

  bool get canReceiveDonations => this == VerificationStatus.verified;

  static VerificationStatus parse(String? value) =>
      enumFromName(values, value, VerificationStatus.pending);
}

enum ItemCategory {
  food('Food'),
  clothing('Clothing'),
  essentials('Essentials'),
  education('Education'),
  hygiene('Hygiene'),
  medical('Medical');

  const ItemCategory(this.label);
  final String label;

  static ItemCategory parse(String? value) =>
      enumFromName(values, value, ItemCategory.essentials);
}

enum Urgency {
  low('Low', 0),
  normal('Normal', 1),
  high('High', 2),
  critical('Critical', 3);

  const Urgency(this.label, this.weight);
  final String label;
  final int weight;

  static Urgency parse(String? value) =>
      enumFromName(values, value, Urgency.normal);
}

enum RequestStatus {
  open('Open'),
  partiallyFulfilled('Partially fulfilled'),
  fulfilled('Fulfilled'),
  closed('Closed');

  const RequestStatus(this.label);
  final String label;

  bool get isOpen =>
      this == RequestStatus.open || this == RequestStatus.partiallyFulfilled;

  static RequestStatus parse(String? value) =>
      enumFromName(values, value, RequestStatus.open);
}

enum DonationStatus {
  draft('Draft'),
  queued('Queued'),
  matched('Matched'),
  awaitingPickup('Awaiting pickup'),
  inTransit('In transit'),
  received('Received'),
  completed('Completed'),
  cancelled('Cancelled'),
  expired('Expired');

  const DonationStatus(this.label);
  final String label;

  /// A donation that still needs attention somewhere in the pipeline.
  bool get isOpen => switch (this) {
    DonationStatus.draft ||
    DonationStatus.queued ||
    DonationStatus.matched ||
    DonationStatus.awaitingPickup ||
    DonationStatus.inTransit ||
    DonationStatus.received => true,
    _ => false,
  };

  /// Donations that can still be assigned to (or re-assigned from) a request.
  bool get isAssignable => switch (this) {
    DonationStatus.draft ||
    DonationStatus.queued ||
    DonationStatus.matched => true,
    _ => false,
  };

  /// Donors may back out until the NGO confirms physical receipt.
  bool get canCancel => switch (this) {
    DonationStatus.draft ||
    DonationStatus.queued ||
    DonationStatus.matched ||
    DonationStatus.awaitingPickup ||
    DonationStatus.inTransit => true,
    _ => false,
  };

  bool get isFinished =>
      this == DonationStatus.completed ||
      this == DonationStatus.cancelled ||
      this == DonationStatus.expired;

  static DonationStatus parse(String? value) =>
      enumFromName(values, value, DonationStatus.draft);
}

/// Category used by the in-app notification centre.
enum NotificationKind {
  donation('Donation'),
  schedule('Schedule'),
  account('Account'),
  system('System');

  const NotificationKind(this.label);
  final String label;

  static NotificationKind parse(String? value) =>
      enumFromName(values, value, NotificationKind.system);
}

enum DonationSource {
  manual('Posted manually'),
  scheduled('From a schedule'),
  autoRule('Auto-donation rule');

  const DonationSource(this.label);
  final String label;

  static DonationSource parse(String? value) =>
      enumFromName(values, value, DonationSource.manual);
}

enum ScheduleRecurrence {
  once('One-time'),
  daily('Daily'),
  weekly('Weekly'),
  biweekly('Every 2 weeks'),
  monthly('Monthly');

  const ScheduleRecurrence(this.label);
  final String label;

  bool get isRecurring => this != ScheduleRecurrence.once;

  static ScheduleRecurrence parse(String? value) =>
      enumFromName(values, value, ScheduleRecurrence.once);
}

enum ScheduleStatus {
  active('Active'),
  paused('Paused'),
  completed('Completed'),
  cancelled('Cancelled');

  const ScheduleStatus(this.label);
  final String label;

  static ScheduleStatus parse(String? value) =>
      enumFromName(values, value, ScheduleStatus.active);
}

enum MatchStatus {
  suggested('Suggested'),
  accepted('Accepted'),
  dismissed('Dismissed');

  const MatchStatus(this.label);
  final String label;

  static MatchStatus parse(String? value) =>
      enumFromName(values, value, MatchStatus.suggested);
}

enum AccountStatus {
  active('Active'),
  suspended('Suspended');

  const AccountStatus(this.label);
  final String label;

  bool get canSignIn => this == AccountStatus.active;

  static AccountStatus parse(String? value) =>
      enumFromName(values, value, AccountStatus.active);
}
