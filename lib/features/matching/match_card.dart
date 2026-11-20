import 'package:flutter/material.dart';

import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/match.dart';
import '../../styles/app_styles.dart';

class MatchCard extends StatelessWidget {
  const MatchCard({
    super.key,
    required this.match,
    this.selected = false,
    this.onTap,
    this.action,
  });

  final ScoredMatch match;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? action;

  Color get _scoreColor {
    if (match.score >= 0.8) return AppColors.primary;
    if (match.score >= 0.6) return AppColors.amberText;
    return AppColors.textLight;
  }

  @override
  Widget build(BuildContext context) {
    final request = match.request;
    return AppCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: backgroundForUrgency(request.urgency),
                    child: Icon(
                      iconForCategory(request.category),
                      color: colorForUrgency(request.urgency),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                match.ngo.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.verified,
                              size: 14,
                              color: AppColors.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          request.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textLight,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _scoreColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${match.scorePercent}%',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _scoreColor,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'match',
                          style: TextStyle(
                            fontSize: 8,
                            color: _scoreColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusPill(
                    label: request.urgency.label,
                    color: colorForUrgency(request.urgency),
                    background: backgroundForUrgency(request.urgency),
                  ),
                  for (final reason in match.reasons.take(3))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.bg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        reason,
                        style: const TextStyle(
                          fontSize: 9,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                  if (request.neededBy != null)
                    Text(
                      'Needed ${formatRelative(request.neededBy)}',
                      style: const TextStyle(
                        fontSize: 9,
                        color: AppColors.textLight,
                      ),
                    ),
                ],
              ),
              if (action != null) ...[
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: action!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
