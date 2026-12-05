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

Color colorForUrgency(BuildContext context, Urgency urgency) {
  final p = context.palette;
  return switch (urgency) {
    Urgency.low => p.textLight,
    Urgency.normal => p.info,
    Urgency.high => p.amberText,
    Urgency.critical => p.danger,
  };
}

Color backgroundForUrgency(BuildContext context, Urgency urgency) {
  final p = context.palette;
  return switch (urgency) {
    Urgency.low => p.surfaceAlt,
    Urgency.normal => p.infoSoft,
    Urgency.high => p.amber,
    Urgency.critical => p.dangerSoft,
  };
}

Color colorForDonationStatus(BuildContext context, DonationStatus status) {
  final p = context.palette;
  return switch (status) {
    DonationStatus.draft => p.textLight,
    DonationStatus.queued => p.info,
    DonationStatus.matched => p.primary,
    DonationStatus.awaitingPickup => p.amberText,
    DonationStatus.inTransit => p.info,
    DonationStatus.received => p.primary,
    DonationStatus.completed => p.success,
    DonationStatus.cancelled => p.danger,
    DonationStatus.expired => p.textLight,
  };
}

Color backgroundForDonationStatus(BuildContext context, DonationStatus status) {
  final p = context.palette;
  return switch (status) {
    DonationStatus.draft => p.surfaceAlt,
    DonationStatus.queued => p.infoSoft,
    DonationStatus.matched => p.primarySoft,
    DonationStatus.awaitingPickup => p.amber,
    DonationStatus.inTransit => p.infoSoft,
    DonationStatus.received => p.primarySoft,
    DonationStatus.completed => p.successSoft,
    DonationStatus.cancelled => p.dangerSoft,
    DonationStatus.expired => p.surfaceAlt,
  };
}

Color colorForVerification(BuildContext context, VerificationStatus status) {
  final p = context.palette;
  return switch (status) {
    VerificationStatus.verified => p.success,
    VerificationStatus.pending => p.amberText,
    VerificationStatus.rejected => p.danger,
    VerificationStatus.suspended => p.textLight,
  };
}

Color backgroundForVerification(
  BuildContext context,
  VerificationStatus status,
) {
  final p = context.palette;
  return switch (status) {
    VerificationStatus.verified => p.successSoft,
    VerificationStatus.pending => p.amber,
    VerificationStatus.rejected => p.dangerSoft,
    VerificationStatus.suspended => p.surfaceAlt,
  };
}

IconData iconForRole(UserRole role) => switch (role) {
  UserRole.donor => Icons.volunteer_activism_outlined,
  UserRole.ngoAdmin => Icons.business_outlined,
  UserRole.admin => Icons.admin_panel_settings_outlined,
};
