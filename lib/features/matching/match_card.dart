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

  static String _pct(double value) => '${(value * 100).round()}%';

  Color _scoreColor(BuildContext context) {
    final p = context.palette;
    if (match.score >= 0.8) return p.primary;
    if (match.score >= 0.6) return p.amberText;
    return p.textLight;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final request = match.request;
    final scoreColor = _scoreColor(context);
    return AppCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? palette.primary : Colors.transparent,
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
                    backgroundColor: backgroundForUrgency(
                      context,
                      request.urgency,
                    ),
                    child: Icon(
                      iconForCategory(request.category),
                      color: colorForUrgency(context, request.urgency),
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
                            Icon(
                              Icons.verified,
                              size: 14,
                              color: palette.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          request.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textLight,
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
                      color: scoreColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${match.scorePercent}%',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: scoreColor,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'match',
                          style: TextStyle(
                            fontSize: 8,
                            color: scoreColor,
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
                    color: colorForUrgency(context, request.urgency),
                    background: backgroundForUrgency(context, request.urgency),
                  ),
                  if (match.allocatedQuantity > 0)
                    StatusPill(
                      label:
                          '${match.allocatedQuantity} ${request.unit} reserved',
                      color: palette.primary,
                      background: palette.primarySoft,
                    )
                  else
                    StatusPill(
                      label:
                          '${request.remaining} of '
                          '${request.quantityRequested} ${request.unit} still needed',
                      color: palette.primary,
                      background: palette.primarySoft,
                    ),
                  for (final reason in match.reasons.take(3))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceAlt,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        reason,
                        style: TextStyle(fontSize: 9, color: palette.textDark),
                      ),
                    ),
                  if (request.neededBy != null)
                    Text(
                      'Needed ${formatRelative(request.neededBy)}',
                      style: TextStyle(fontSize: 9, color: palette.textLight),
                    ),
                ],
              ),
              if (!match.factors.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Score: distance ${_pct(match.factors.distance)} · '
                  'category ${_pct(match.factors.category)} · '
                  'quantity ${_pct(match.factors.quantity)} · '
                  'urgency ${_pct(match.factors.urgency)} · '
                  'reliability ${_pct(match.factors.reliability)}',
                  style: TextStyle(fontSize: 9, color: palette.textLight),
                ),
              ],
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
