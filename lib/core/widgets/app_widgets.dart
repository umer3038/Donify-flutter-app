import 'package:flutter/material.dart';

import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../domain/models/donation.dart';
import '../../domain/models/ngo_request.dart';
import '../../styles/app_styles.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
    ),
  );
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 8)],
    ),
    // Gives nested ListTiles/tappable rows a Material to paint ink on instead
    // of the decorated container.
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    this.action,
    this.onAction,
  });

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      if (action != null)
        TextButton(onPressed: onAction ?? () {}, child: Text(action!)),
    ],
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      child: Column(
        children: [
          Icon(icon, size: 38, color: AppColors.textLight),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textLight,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class DonationTile extends StatelessWidget {
  const DonationTile({super.key, required this.view, this.onTap});

  final DonationView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final donation = view.donation;
    final subtitle = [
      view.ngoName ?? 'Awaiting NGO match',
      quantityLabel(donation.quantity, donation.unit),
      formatRelative(donation.createdAt),
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: AppColors.primarySoft,
          child: Icon(
            iconForCategory(donation.category),
            color: AppColors.primary,
          ),
        ),
        title: Text(
          donation.title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
        trailing: StatusPill(
          label: donation.status.label,
          color: colorForDonationStatus(donation.status),
          background: backgroundForDonationStatus(donation.status),
        ),
      ),
    );
  }
}

class RequestTile extends StatelessWidget {
  const RequestTile({super.key, required this.view, this.onTap});

  final NgoRequestView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final request = view.request;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: backgroundForUrgency(request.urgency),
          child: Icon(
            iconForCategory(request.category),
            color: colorForUrgency(request.urgency),
          ),
        ),
        title: Text(
          request.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          '${view.ngo.name} · ${request.remaining} ${request.unit} left',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: StatusPill(
          label: request.urgency.label,
          color: colorForUrgency(request.urgency),
          background: backgroundForUrgency(request.urgency),
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      backgroundColor: AppColors.primarySoft,
      child: Icon(icon, color: AppColors.primary, size: 20),
    ),
    title: Text(
      title,
      style: const TextStyle(fontSize: 11, color: AppColors.textLight),
    ),
    subtitle: Text(
      value,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        color: AppColors.textDark,
      ),
    ),
  );
}

class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final ItemCategory selected;
  final ValueChanged<ItemCategory> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final category in ItemCategory.values)
        ChoiceChip(
          label: Text(category.label),
          selected: selected == category,
          onSelected: (_) => onSelected(category),
          selectedColor: AppColors.primarySoft,
        ),
    ],
  );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
}

void showError(BuildContext context, Object error) {
  showMessage(context, error.toString());
}
