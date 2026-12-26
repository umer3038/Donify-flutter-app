import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/matching/match_weights.dart';
import '../../domain/models/match.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

/// Admin view of matching: the five weights that build every score, and the
/// stored matches with their factor breakdown, so a number can always be
/// explained.
class AdminMatchingScreen extends ConsumerStatefulWidget {
  const AdminMatchingScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<AdminMatchingScreen> createState() =>
      _AdminMatchingScreenState();
}

class _AdminMatchingScreenState extends ConsumerState<AdminMatchingScreen> {
  MatchWeights? _weights;
  List<MatchHistoryEntry> _history = const [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = ref.read(matchingRepositoryProvider);
    final weights = await repository.weights();
    final history = await repository.history();
    if (!mounted) return;
    setState(() {
      _weights = weights;
      _history = history;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final weights = _weights;
    if (weights == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(matchingRepositoryProvider)
          .saveWeights(weights, actorId: widget.user.id);
      if (!mounted) return;
      showMessage(context, 'Matching weights saved for every device.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    setState(() => _weights = MatchWeights.defaults);
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final weights = _weights;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'How matches are scored',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Every donation and request pair gets a score from 0 to 100. '
          'Each factor below adds its share. Partners farther than 10 km, '
          'unverified partners and closed requests are never suggested.',
          style: TextStyle(color: palette.textLight, height: 1.4),
        ),
        const SizedBox(height: 18),
        if (_loading || weights == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          AppCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Weights',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Saved shares always add up to 100%, so the score stays '
                    'between 0 and 100.',
                    style: TextStyle(fontSize: 11, color: palette.textLight),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < MatchWeights.factorKeys.length; i++)
                    _WeightSlider(
                      label: MatchWeights.factorLabels[i],
                      share: _shareOf(weights, MatchWeights.factorKeys[i]),
                      value: weights.valueOf(MatchWeights.factorKeys[i]),
                      onChanged: (value) => setState(() {
                        _weights = weights.withFactor(
                          MatchWeights.factorKeys[i],
                          value,
                        );
                      }),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: Text(_saving ? 'Saving…' : 'Save weights'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: _saving ? null : _reset,
                        child: const Text('Defaults'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeading(title: 'Match history'),
          const SizedBox(height: 10),
          if (_history.isEmpty)
            AppCard(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 34,
                      color: palette.textLight,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'No matches yet',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Scores appear here when a donor posts a donation that '
                      'fits an open request.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: palette.textLight),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final entry in _history) _HistoryCard(entry: entry),
        ],
      ],
    );
  }

  double _shareOf(MatchWeights weights, String key) =>
      weights.total <= 0 ? 0 : weights.valueOf(key) / weights.total;
}

class _WeightSlider extends StatelessWidget {
  const _WeightSlider({
    required this.label,
    required this.share,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double share;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${(share * 100).round()}%',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: palette.primary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value.clamp(0.0, 0.5),
            min: 0,
            max: 0.5,
            divisions: 50,
            label: '${(value * 100).round()}%',
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry});

  final MatchHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final factors = entry.factors;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.donationTitle,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '${entry.scorePercent}% match',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: entry.score >= 0.8
                        ? palette.primary
                        : (entry.score >= 0.6
                              ? palette.amberText
                              : palette.textLight),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${entry.ngoName} · ${entry.status.label}'
              '${entry.createdAt == null ? '' : ' · ${formatRelative(entry.createdAt)}'}',
              style: TextStyle(fontSize: 11, color: palette.textLight),
            ),
            const SizedBox(height: 8),
            if (factors.isEmpty)
              Text(
                'Scored before the breakdown was stored.',
                style: TextStyle(fontSize: 10, color: palette.textLight),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final key in MatchWeights.factorKeys)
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
                        '${_shortLabel(key)} '
                        '${(factors.valueOf(key) * 100).round()}%',
                        style: TextStyle(fontSize: 9, color: palette.textDark),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _shortLabel(String key) => switch (key) {
    'distance' => 'Distance',
    'category' => 'Category',
    'quantity' => 'Quantity',
    'urgency' => 'Urgency',
    'reliability' => 'Reliability',
    _ => key,
  };
}
