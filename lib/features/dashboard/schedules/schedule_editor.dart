import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/enums.dart';
import '../../../core/formatting.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../domain/models/schedule.dart';
import '../../../domain/models/user.dart';
import '../../../styles/app_styles.dart';

/// Creates a new donation schedule or edits an existing one.
class ScheduleEditorScreen extends ConsumerStatefulWidget {
  const ScheduleEditorScreen({super.key, required this.user, this.schedule});

  final AppUser user;
  final DonationSchedule? schedule;

  @override
  ConsumerState<ScheduleEditorScreen> createState() =>
      _ScheduleEditorScreenState();
}

class _ScheduleEditorScreenState extends ConsumerState<ScheduleEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController(text: '1');
  final _unitCtrl = TextEditingController(text: 'items');
  final _addressCtrl = TextEditingController();

  late ItemCategory _category;
  late ScheduleRecurrence _recurrence;
  late Set<int> _days;
  late DateTime _startDate;
  DateTime? _endDate;
  late TimeOfDay _time;
  late bool _autoMatch;
  late bool _autoQueue;
  bool _saving = false;

  bool get _isEditing => widget.schedule != null;

  @override
  void initState() {
    super.initState();
    final schedule = widget.schedule;
    _category = schedule?.category ?? ItemCategory.food;
    _recurrence = schedule?.recurrence ?? ScheduleRecurrence.weekly;
    _days = {...?schedule?.daysOfWeek};
    if (_days.isEmpty) _days = {DateTime.monday};
    _startDate = schedule?.startsOn ?? DateTime.now();
    _endDate = schedule?.endsOn;
    final minutes = schedule?.timeMinutes ?? 9 * 60;
    _time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    _autoMatch = schedule?.autoMatch ?? true;
    _autoQueue = schedule?.autoQueue ?? false;
    _titleCtrl.text = schedule?.title ?? '';
    _descriptionCtrl.text = schedule?.description ?? '';
    _quantityCtrl.text = '${schedule?.quantity ?? 1}';
    _unitCtrl.text = schedule?.unit ?? 'items';
    _addressCtrl.text =
        schedule?.pickupAddress ?? widget.user.address ?? '';
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descriptionCtrl.dispose();
    _quantityCtrl.dispose();
    _unitCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  int get _quantity => int.tryParse(_quantityCtrl.text.trim()) ?? 0;

  bool get _needsDays =>
      _recurrence == ScheduleRecurrence.weekly ||
      _recurrence == ScheduleRecurrence.biweekly;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_quantity <= 0) {
      showMessage(context, 'Quantity must be greater than zero.');
      return;
    }
    if (_endDate != null && _endDate!.isBefore(_startDate)) {
      showMessage(context, 'The end date must be after the start date.');
      return;
    }

    setState(() => _saving = true);
    try {
      final repository = ref.read(scheduleRepositoryProvider);
      if (_isEditing) {
        final existing = widget.schedule!;
        final updated = existing.copyWith(
          title: _titleCtrl.text.trim(),
          category: _category,
          description: _descriptionCtrl.text.trim(),
          quantity: _quantity,
          unit: _unitCtrl.text.trim(),
          pickupAddress: _addressCtrl.text.trim(),
          recurrence: _recurrence,
          timeMinutes: _time.hour * 60 + _time.minute,
          startsOn: _startDate,
          endsOn: _endDate,
          clearEndsOn: _endDate == null,
          autoMatch: _autoMatch,
          autoQueue: _autoQueue,
          daysOfWeek: _needsDays ? _days.toList() : const [],
          dayOfMonth: _recurrence == ScheduleRecurrence.monthly
              ? _startDate.day
              : null,
        );
        await repository.updateSchedule(updated, actorId: widget.user.id);
        if (!mounted) return;
        Navigator.of(context).pop();
        showMessage(context, 'Schedule updated.');
        return;
      }

      final schedule = await repository.createSchedule(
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
        endsOn: _endDate,
        daysOfWeek: _needsDays ? _days.toList() : const [],
        dayOfMonth: _recurrence == ScheduleRecurrence.monthly
            ? _startDate.day
            : null,
        autoMatch: _autoMatch,
        autoQueue: _autoQueue,
        lat: widget.user.lat,
        lng: widget.user.lng,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(
        context,
        'Schedule saved. Next run ${formatDateTime(schedule.nextRunAt)}.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate({required bool start}) async {
    final initial = start ? _startDate : (_endDate ?? _startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing ? 'Edit schedule' : 'New schedule',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'What should we repeat?',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Scheduled donations are generated automatically while the app is open.',
              style: TextStyle(color: AppColors.textLight, height: 1.4),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _titleCtrl,
              textCapitalization: TextCapitalization.sentences,
              validator: (value) => (value ?? '').trim().isEmpty
                  ? 'Add a short title for this schedule.'
                  : null,
              decoration: const InputDecoration(
                labelText: 'Schedule title',
                hintText: 'e.g. Weekly packed meals',
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Category',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            CategoryChips(
              selected: _category,
              onSelected: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descriptionCtrl,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'What are you giving, and how should it be packed?',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _quantityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Quantity'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _unitCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Unit',
                      hintText: 'items / boxes',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _addressCtrl,
              decoration: const InputDecoration(
                labelText: 'Pickup location',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Repeat',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in ScheduleRecurrence.values)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: _recurrence == option,
                    selectedColor: AppColors.primarySoft,
                    onSelected: (_) => setState(() => _recurrence = option),
                  ),
              ],
            ),
            if (_needsDays) ...[
              const SizedBox(height: 12),
              const Text(
                'Days',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (var day = 1; day <= 7; day++)
                    FilterChip(
                      label: Text(_weekdayLetter(day)),
                      selected: _days.contains(day),
                      onSelected: (_) => setState(() {
                        if (_days.contains(day) && _days.length > 1) {
                          _days.remove(day);
                        } else {
                          _days.add(day);
                        }
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(start: true),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(
                      'Starts ${formatDate(_startDate)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.schedule, size: 16),
                    label: Text(
                      formatMinutesOfDay(_time.hour * 60 + _time.minute),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(start: false),
                    icon: const Icon(Icons.event_busy_outlined, size: 16),
                    label: Text(
                      _endDate == null
                          ? 'No end date'
                          : 'Ends ${formatDate(_endDate)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                if (_endDate != null)
                  IconButton(
                    tooltip: 'Clear end date',
                    onPressed: () => setState(() => _endDate = null),
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _autoMatch,
              onChanged: (value) => setState(() => _autoMatch = value),
              title: const Text(
                'Auto-match NGOs',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Rank NGO requests for every generated donation.',
                style: TextStyle(fontSize: 10),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _autoQueue,
              onChanged: (value) => setState(() => _autoQueue = value),
              title: const Text(
                'Auto-queue donations',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Queue generated donations instead of saving drafts.',
                style: TextStyle(fontSize: 10),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.event_available),
                label: Text(
                  _isEditing ? 'Save changes' : 'Create schedule',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _weekdayLetter(int day) => switch (day) {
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
