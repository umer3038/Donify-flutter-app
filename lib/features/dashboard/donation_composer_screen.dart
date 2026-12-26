import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/ui_helpers.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/pickup_location_field.dart';
import '../../domain/models/match.dart';
import '../../domain/models/ngo_request.dart';
import '../../domain/models/user.dart';
import '../../domain/parsing/donation_parse_service.dart';
import '../../domain/parsing/donation_text_parser.dart';
import '../../styles/app_styles.dart';
import '../matching/match_card.dart';
import 'donation_detail_screen.dart';

class DonationComposerScreen extends ConsumerStatefulWidget {
  const DonationComposerScreen({
    super.key,
    required this.user,
    this.initialCategory,
    this.initialNgoId,
  });

  final AppUser user;
  final ItemCategory? initialCategory;
  final String? initialNgoId;

  @override
  ConsumerState<DonationComposerScreen> createState() =>
      _DonationComposerScreenState();
}

class _DonationComposerScreenState
    extends ConsumerState<DonationComposerScreen> {
  final _titleCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController(text: '1');
  final _unitCtrl = TextEditingController(text: 'items');
  final _addressCtrl = TextEditingController();
  final _freeTextCtrl = TextEditingController();

  late ItemCategory _category;
  String? _preferredNgoId;
  String _condition = 'Good';
  bool _saving = false;
  bool _parsing = false;
  ParseOutcome? _parseResult;
  String? _usedParsedTitle;
  double? _lat;
  double? _lng;

  bool _scheduleEnabled = false;
  ScheduleRecurrence _recurrence = ScheduleRecurrence.weekly;
  final Set<int> _days = {DateTime.monday};
  DateTime _startDate = DateTime.now();
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  bool _autoMatch = true;
  bool _autoQueue = false;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? ItemCategory.food;
    _preferredNgoId = widget.initialNgoId;
    _addressCtrl.text = widget.user.address ?? '';
    _lat = widget.user.lat;
    _lng = widget.user.lng;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descriptionCtrl.dispose();
    _quantityCtrl.dispose();
    _unitCtrl.dispose();
    _addressCtrl.dispose();
    _freeTextCtrl.dispose();
    super.dispose();
  }

  int get _quantity => int.tryParse(_quantityCtrl.text.trim()) ?? 0;

  DonationDraft get _draft => DonationDraft(
    category: _category,
    title: _titleCtrl.text,
    description: _descriptionCtrl.text,
    quantity: _quantity,
    unit: _unitCtrl.text,
    lat: _lat,
    lng: _lng,
  );

  /// Best-effort geocode for an address typed without using GPS or search.
  Future<void> _ensureCoordinates() async {
    if (_lat != null && _lng != null) return;
    final address = _addressCtrl.text.trim();
    if (address.length < 3) return;
    try {
      final results = await ref.read(locationServiceProvider).search(address);
      if (results.isNotEmpty) {
        _lat = results.first.lat;
        _lng = results.first.lng;
      }
    } catch (_) {
      // Coordinates are optional: the donation is still saved with its
      // readable address.
    }
  }

  /// Reads the donor's own words. The result waits for a confirmation tap, so
  /// nothing fills the form by itself.
  Future<void> _readText() async {
    final text = _freeTextCtrl.text.trim();
    if (text.length < 3) {
      showMessage(
        context,
        'Type a short sentence first, like "2 boxes of pasta".',
      );
      return;
    }
    setState(() => _parsing = true);
    try {
      final outcome = await ref.read(donationParseServiceProvider).parse(text);
      if (!mounted) return;
      setState(() => _parseResult = outcome);
      if (outcome.items.isEmpty) {
        showMessage(
          context,
          'We found no item in that text. Type the item name, or fill the form '
          'by hand.',
        );
      }
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  /// Fills the form from one confirmed item. The donor checks the values and
  /// presses Post.
  void _useParsed(ParsedDonation item) {
    _titleCtrl.text = item.title;
    _quantityCtrl.text = '${item.quantity}';
    _unitCtrl.text = item.unit;
    if (item.condition != null) _condition = item.condition!;
    if (_descriptionCtrl.text.trim().isEmpty && item.description.isNotEmpty) {
      _descriptionCtrl.text = item.description;
    }
    setState(() {
      _category = item.category;
      _preferredNgoId = null;
      _usedParsedTitle = item.title;
    });
    showMessage(context, 'Fields filled. Check them, then post.');
  }

  void _clearParsed() => setState(() {
    _parseResult = null;
    _usedParsedTitle = null;
    _freeTextCtrl.clear();
  });

  Future<void> _save() async {
    if (_titleCtrl.text.trim().isEmpty) {
      showMessage(context, 'Add a short title for your donation.');
      return;
    }
    if (_quantity <= 0) {
      showMessage(context, 'Quantity must be greater than zero.');
      return;
    }

    setState(() => _saving = true);
    try {
      await _ensureCoordinates();
      if (_scheduleEnabled) {
        final schedule = await ref
            .read(scheduleRepositoryProvider)
            .createSchedule(
              donorId: widget.user.id,
              title: _titleCtrl.text,
              category: _category,
              description: _descriptionCtrl.text,
              quantity: _quantity,
              unit: _unitCtrl.text,
              pickupAddress: _addressCtrl.text,
              recurrence: _recurrence,
              timeMinutes: _time.hour * 60 + _time.minute,
              startsOn: _startDate,
              daysOfWeek:
                  _recurrence == ScheduleRecurrence.weekly ||
                      _recurrence == ScheduleRecurrence.biweekly
                  ? _days.toList()
                  : const [],
              dayOfMonth: _recurrence == ScheduleRecurrence.monthly
                  ? _startDate.day
                  : null,
              autoMatch: _autoMatch,
              autoQueue: _autoQueue,
              preferredNgoId: _preferredNgoId,
              lat: _lat,
              lng: _lng,
            );
        if (!mounted) return;
        Navigator.of(context).pop();
        showMessage(
          context,
          'Schedule saved. Next run ${formatDateTime(schedule.nextRunAt)}.',
        );
        return;
      }

      final donation = await ref
          .read(donationRepositoryProvider)
          .createDonation(
            donorId: widget.user.id,
            title: _titleCtrl.text,
            category: _category,
            description: _descriptionCtrl.text,
            quantity: _quantity,
            unit: _unitCtrl.text,
            pickupAddress: _addressCtrl.text,
            condition: _condition,
            lat: _lat,
            lng: _lng,
            status: DonationStatus.queued,
            preferredNgoId: _preferredNgoId,
            actorId: widget.user.id,
          );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              DonationDetailScreen(donationId: donation.id, user: widget.user),
        ),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests =
        ref.watch(openRequestsByCategoryProvider(_category)).asData?.value ??
        const <NgoRequestView>[];
    final matches = ref
        .read(matchingServiceProvider)
        .rank(
          donation: _draft,
          requests: requests,
          preferredNgoId: _preferredNgoId,
        )
        .take(3)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Post a donation',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'What would you like to give?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'We match your item with verified NGOs requesting it, ranked by urgency, quantity and distance.',
            style: TextStyle(color: context.palette.textLight, height: 1.4),
          ),
          const SizedBox(height: 22),
          _QuickTextCard(
            controller: _freeTextCtrl,
            parsing: _parsing,
            result: _parseResult,
            usedTitle: _usedParsedTitle,
            aiEnabled: ref.read(donationParseServiceProvider).aiEnabled,
            onRead: _readText,
            onUse: _useParsed,
            onClear: _clearParsed,
          ),
          const SizedBox(height: 22),
          const Text('Category', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          CategoryChips(
            selected: _category,
            onSelected: (category) => setState(() {
              _category = category;
              _preferredNgoId = null;
            }),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _titleCtrl,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Donation title',
              hintText: 'e.g. Packed meals for 20 people',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _descriptionCtrl,
            onChanged: (_) => setState(() {}),
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Describe your donation',
              hintText: 'Add condition, packaging, or useful details',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _quantityCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _unitCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Unit',
                    hintText: 'items / boxes',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _condition,
            decoration: const InputDecoration(labelText: 'Condition'),
            items: const [
              DropdownMenuItem(value: 'New', child: Text('New')),
              DropdownMenuItem(value: 'Good', child: Text('Good')),
              DropdownMenuItem(
                value: 'Gently used',
                child: Text('Gently used'),
              ),
              DropdownMenuItem(value: 'Fair', child: Text('Fair')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _condition = value);
            },
          ),
          const SizedBox(height: 14),
          PickupLocationField(
            controller: _addressCtrl,
            initialLat: widget.user.lat,
            initialLng: widget.user.lng,
            onCoordinatesChanged: (lat, lng) => setState(() {
              _lat = lat;
              _lng = lng;
            }),
          ),
          const SizedBox(height: 22),
          _MatchPreview(
            category: _category,
            matches: matches,
            selectedNgoId: _preferredNgoId,
            onSelect: (ngoId) => setState(
              () => _preferredNgoId = _preferredNgoId == ngoId ? null : ngoId,
            ),
          ),
          const SizedBox(height: 20),
          AppCard(
            child: SwitchListTile(
              value: _scheduleEnabled,
              onChanged: (value) => setState(() => _scheduleEnabled = value),
              title: const Text(
                'Schedule this donation',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: const Text(
                'Save it for later or repeat it automatically.',
                style: TextStyle(fontSize: 11),
              ),
              secondary: Icon(
                Icons.event_repeat,
                color: context.palette.primary,
              ),
            ),
          ),
          if (_scheduleEnabled) ...[
            const SizedBox(height: 14),
            _ScheduleFields(
              recurrence: _recurrence,
              days: _days,
              startDate: _startDate,
              time: _time,
              autoMatch: _autoMatch,
              autoQueue: _autoQueue,
              onRecurrence: (value) => setState(() => _recurrence = value),
              onDay: (day) => setState(() {
                if (_days.contains(day) && _days.length > 1) {
                  _days.remove(day);
                } else {
                  _days.add(day);
                }
              }),
              onPickDate: _pickDate,
              onPickTime: _pickTime,
              onAutoMatch: (value) => setState(() => _autoMatch = value),
              onAutoQueue: (value) => setState(() => _autoQueue = value),
            ),
          ],
          const SizedBox(height: 26),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        color: context.scheme.onPrimary,
                        strokeWidth: 2,
                      ),
                    )
                  : Icon(
                      _scheduleEnabled
                          ? Icons.event_available
                          : Icons.send_outlined,
                    ),
              label: Text(_scheduleEnabled ? 'Save schedule' : 'Post donation'),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Donations are saved locally first and queued for sync.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: context.palette.textLight),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (picked != null) setState(() => _startDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }
}

/// Type-in-your-own-words helper. It only fills the form after the donor taps
/// an item, so a wrong guess never posts itself.
class _QuickTextCard extends StatelessWidget {
  const _QuickTextCard({
    required this.controller,
    required this.parsing,
    required this.result,
    required this.usedTitle,
    required this.aiEnabled,
    required this.onRead,
    required this.onUse,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool parsing;
  final ParseOutcome? result;
  final String? usedTitle;
  final bool aiEnabled;
  final VoidCallback onRead;
  final ValueChanged<ParsedDonation> onUse;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: palette.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Type it in your own words',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'One line is enough, for example: "2 boxes of pasta and a gently '
            'used jacket". We fill the fields, you check them.',
            style: TextStyle(
              fontSize: 11,
              color: palette.textLight,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: controller,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: '20 kg of rice and gently used blankets',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: parsing ? null : onRead,
                  icon: parsing
                      ? const SizedBox(
                          height: 14,
                          width: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.text_snippet_outlined, size: 16),
                  label: Text(parsing ? 'Reading...' : 'Read my text'),
                ),
              ),
              if (result != null)
                TextButton(onPressed: onClear, child: const Text('Clear')),
            ],
          ),
          if (result != null) ...[
            const SizedBox(height: 4),
            Text(
              result!.message ?? result!.sourceLabel,
              style: TextStyle(fontSize: 10, color: palette.textLight),
            ),
            const SizedBox(height: 6),
            if (result!.items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'No item found. Type the item name, such as rice or blankets.',
                  style: TextStyle(fontSize: 11, color: palette.textLight),
                ),
              ),
            for (final item in result!.items)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: palette.primarySoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        iconForCategory(item.category),
                        size: 16,
                        color: palette.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${quantityLabel(item.quantity, item.unit)} · '
                            '${item.category.label}',
                            style: TextStyle(
                              fontSize: 10,
                              color: palette.textLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (usedTitle == item.title)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle,
                              size: 14,
                              color: palette.success,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'In the form',
                              style: TextStyle(
                                fontSize: 10,
                                color: palette.success,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      TextButton(
                        onPressed: () => onUse(item),
                        child: const Text('Use'),
                      ),
                  ],
                ),
              ),
            if (result!.items.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Each item is one donation. Use the first item, post it, then '
                  'post the next one.',
                  style: TextStyle(fontSize: 10, color: palette.textLight),
                ),
              ),
          ],
          const SizedBox(height: 4),
          Text(
            aiEnabled
                ? 'The AI reader runs on a free proxy. If it is offline, the '
                      'built-in word list reads your text.'
                : 'The built-in word list reads your text on this device.',
            style: TextStyle(fontSize: 10, color: palette.textLight),
          ),
        ],
      ),
    );
  }
}

class _MatchPreview extends StatelessWidget {
  const _MatchPreview({
    required this.category,
    required this.matches,
    required this.selectedNgoId,
    required this.onSelect,
  });

  final ItemCategory category;
  final List<ScoredMatch> matches;
  final String? selectedNgoId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) {
      return AppCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.search_off, color: context.palette.textLight),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No verified NGO is currently requesting ${category.label.toLowerCase()}. '
                  'You can still post it and we will match it as soon as a request appears.',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.palette.textLight,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Smart matches for ${category.label}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Ranked offline by urgency, quantity coverage and distance. '
          'Tap a match to make it your preferred NGO.',
          style: TextStyle(fontSize: 11, color: context.palette.textLight),
        ),
        const SizedBox(height: 10),
        for (final match in matches)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: MatchCard(
              match: match,
              selected: match.ngo.id == selectedNgoId,
              onTap: () => onSelect(match.ngo.id),
            ),
          ),
      ],
    );
  }
}

class _ScheduleFields extends StatelessWidget {
  const _ScheduleFields({
    required this.recurrence,
    required this.days,
    required this.startDate,
    required this.time,
    required this.autoMatch,
    required this.autoQueue,
    required this.onRecurrence,
    required this.onDay,
    required this.onPickDate,
    required this.onPickTime,
    required this.onAutoMatch,
    required this.onAutoQueue,
  });

  final ScheduleRecurrence recurrence;
  final Set<int> days;
  final DateTime startDate;
  final TimeOfDay time;
  final bool autoMatch;
  final bool autoQueue;
  final ValueChanged<ScheduleRecurrence> onRecurrence;
  final ValueChanged<int> onDay;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;
  final ValueChanged<bool> onAutoMatch;
  final ValueChanged<bool> onAutoQueue;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Repeat', style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in ScheduleRecurrence.values)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: recurrence == option,
                    selectedColor: context.palette.primarySoft,
                    onSelected: (_) => onRecurrence(option),
                  ),
              ],
            ),
            if (recurrence == ScheduleRecurrence.weekly ||
                recurrence == ScheduleRecurrence.biweekly) ...[
              const SizedBox(height: 12),
              const Text('Days', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (var day = 1; day <= 7; day++)
                    FilterChip(
                      label: Text(_dayLabel(day)),
                      selected: days.contains(day),
                      onSelected: (_) => onDay(day),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onPickDate,
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(
                      'Start ${formatDate(startDate)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onPickTime,
                    icon: const Icon(Icons.schedule, size: 16),
                    label: Text(
                      formatMinutesOfDay(time.hour * 60 + time.minute),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: autoMatch,
              onChanged: onAutoMatch,
              title: const Text(
                'Auto-match NGOs',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Rank and save NGO matches for every generated donation.',
                style: TextStyle(fontSize: 10),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: autoQueue,
              onChanged: onAutoQueue,
              title: const Text(
                'Auto-queue donations',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Queue donations automatically instead of leaving drafts.',
                style: TextStyle(fontSize: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _dayLabel(int day) => switch (day) {
    DateTime.monday => 'M',
    DateTime.tuesday => 'T',
    DateTime.wednesday => 'W',
    DateTime.thursday => 'T',
    DateTime.friday => 'F',
    DateTime.saturday => 'S',
    DateTime.sunday => 'S',
    _ => '?',
  };
}
