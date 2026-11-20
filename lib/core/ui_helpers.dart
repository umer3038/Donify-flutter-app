import 'package:flutter/material.dart';

import '../core/enums.dart';
import '../styles/app_styles.dart';

IconData iconForCategory(ItemCategory category) => switch (category) {
  ItemCategory.food => Icons.restaurant_outlined,
  ItemCategory.clothing => Icons.checkroom_outlined,
  ItemCategory.essentials => Icons.inventory_2_outlined,
  ItemCategory.education => Icons.school_outlined,
  ItemCategory.hygiene => Icons.soap_outlined,
  ItemCategory.medical => Icons.medical_services_outlined,
};

Color colorForUrgency(Urgency urgency) => switch (urgency) {
  Urgency.low => AppColors.textLight,
  Urgency.normal => const Color(0xFF1565C0),
  Urgency.high => AppColors.amberText,
  Urgency.critical => const Color(0xFFC62828),
};

Color backgroundForUrgency(Urgency urgency) => switch (urgency) {
  Urgency.low => const Color(0xFFECEFF1),
  Urgency.normal => const Color(0xFFE3F2FD),
  Urgency.high => AppColors.amber,
  Urgency.critical => const Color(0xFFFFEBEE),
};

Color colorForDonationStatus(DonationStatus status) => switch (status) {
  DonationStatus.draft => AppColors.textLight,
  DonationStatus.queued => const Color(0xFF1565C0),
  DonationStatus.matched => AppColors.primary,
  DonationStatus.awaitingPickup => AppColors.amberText,
  DonationStatus.inTransit => const Color(0xFF1565C0),
  DonationStatus.received => AppColors.primary,
  DonationStatus.completed => AppColors.primary,
  DonationStatus.cancelled => const Color(0xFFC62828),
  DonationStatus.expired => AppColors.textLight,
};

Color backgroundForDonationStatus(DonationStatus status) => switch (status) {
  DonationStatus.draft => const Color(0xFFECEFF1),
  DonationStatus.queued => const Color(0xFFE3F2FD),
  DonationStatus.matched => AppColors.primarySoft,
  DonationStatus.awaitingPickup => AppColors.amber,
  DonationStatus.inTransit => const Color(0xFFE3F2FD),
  DonationStatus.received => AppColors.primarySoft,
  DonationStatus.completed => AppColors.primarySoft,
  DonationStatus.cancelled => const Color(0xFFFFEBEE),
  DonationStatus.expired => const Color(0xFFECEFF1),
};

Color colorForVerification(VerificationStatus status) => switch (status) {
  VerificationStatus.verified => AppColors.primary,
  VerificationStatus.pending => AppColors.amberText,
  VerificationStatus.rejected => const Color(0xFFC62828),
  VerificationStatus.suspended => AppColors.textLight,
};

Color backgroundForVerification(VerificationStatus status) =>
    switch (status) {
      VerificationStatus.verified => AppColors.primarySoft,
      VerificationStatus.pending => AppColors.amber,
      VerificationStatus.rejected => const Color(0xFFFFEBEE),
      VerificationStatus.suspended => const Color(0xFFECEFF1),
    };

IconData iconForRole(UserRole role) => switch (role) {
  UserRole.donor => Icons.volunteer_activism_outlined,
  UserRole.ngoAdmin => Icons.business_outlined,
  UserRole.admin => Icons.admin_panel_settings_outlined,
};
