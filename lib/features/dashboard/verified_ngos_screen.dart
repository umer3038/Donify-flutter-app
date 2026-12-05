import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/formatting.dart';
import '../../core/geo.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';
import 'donation_composer_screen.dart';

class VerifiedNgosScreen extends ConsumerStatefulWidget {
  const VerifiedNgosScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<VerifiedNgosScreen> createState() => _VerifiedNgosScreenState();
}

class _VerifiedNgosScreenState extends ConsumerState<VerifiedNgosScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ngos =
        ref.watch(verifiedNgosProvider).asData?.value ?? const <Ngo>[];
    final requests =
        ref.watch(openRequestsProvider).asData?.value ??
        const <NgoRequestView>[];

    final filtered = ngos.where((ngo) {
      if (_query.trim().isEmpty) return true;
      final query = _query.toLowerCase();
      final ngoRequests = requests.where((view) => view.ngo.id == ngo.id);
      return ngo.name.toLowerCase().contains(query) ||
          ngo.causeCategory.label.toLowerCase().contains(query) ||
          ngo.address.toLowerCase().contains(query) ||
          ngoRequests.any(
            (view) => view.request.title.toLowerCase().contains(query),
          );
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 100),
      children: [
        const Text(
          'Verified NGOs',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Support trusted organizations making an impact near you.',
          style: TextStyle(color: context.palette.textLight),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _searchCtrl,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: 'Search by cause, request or location',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.search_off,
              title: 'No verified NGO found',
              message: 'Try a different cause or clear the search.',
            ),
          )
        else
          ...filtered.map((ngo) {
            final ngoRequests = requests
                .where((view) => view.ngo.id == ngo.id)
                .toList();
            final distance = distanceKm(
              fromLat: widget.user.lat,
              fromLng: widget.user.lng,
              toLat: ngo.lat,
              toLng: ngo.lng,
            );
            return _NgoCard(
              ngo: ngo,
              requests: ngoRequests,
              distance: distance,
              onDonate: (category) => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DonationComposerScreen(
                    user: widget.user,
                    initialNgoId: ngo.id,
                    initialCategory: category,
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _NgoCard extends StatelessWidget {
  const _NgoCard({
    required this.ngo,
    required this.requests,
    required this.distance,
    required this.onDonate,
  });

  final Ngo ngo;
  final List<NgoRequestView> requests;
  final double? distance;
  final ValueChanged<dynamic> onDonate;

  @override
  Widget build(BuildContext context) {
    final topRequest = requests.isEmpty ? null : requests.first;
    final progress = requests.isEmpty
        ? 0.0
        : requests
                  .map((view) => view.request.progress)
                  .reduce((a, b) => a + b) /
              requests.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: context.palette.primarySoft,
                    child: Icon(
                      iconForCategory(ngo.causeCategory),
                      color: context.palette.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                ngo.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Icon(
                              Icons.verified,
                              color: context.palette.primary,
                              size: 16,
                            ),
                          ],
                        ),
                        Text(
                          '${ngo.causeCategory.label} · ${formatDistance(distance)}',
                          style: TextStyle(
                            color: context.palette.textLight,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (ngo.description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  ngo.description,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textLight,
                    height: 1.4,
                  ),
                ),
              ],
              if (requests.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${requests.length} open request${requests.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.palette.textLight,
                      ),
                    ),
                    Text(
                      '${(progress * 100).round()}% covered',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.palette.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    color: context.palette.primary,
                    backgroundColor: context.palette.primarySoft,
                  ),
                ),
                const SizedBox(height: 10),
                for (final view in requests.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 6,
                          color: colorForUrgency(context, view.request.urgency),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${view.request.title} · ${view.request.remaining} ${view.request.unit} needed',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 10),
                Text(
                  'No open requests right now.',
                  style: TextStyle(fontSize: 11, color: context.palette.textLight),
                ),
              ],
              if (topRequest != null)
                Text(
                  'Needed ${formatRelative(topRequest.request.neededBy)}',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.palette.textLight,
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => onDonate(
                    topRequest?.request.category ?? ngo.causeCategory,
                  ),
                  child: const Text('Donate to this NGO'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
