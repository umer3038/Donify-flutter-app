import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/pickup_location_field.dart';
import '../../domain/models/cooldown.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

class RequestDonationScreen extends ConsumerStatefulWidget {
  const RequestDonationScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<RequestDonationScreen> createState() =>
      _RequestDonationScreenState();
}

class _RequestDonationScreenState extends ConsumerState<RequestDonationScreen> {
  final _titleCtrl = TextEditingController();
  final _quantityCtrl = TextEditingController(text: '10');
  final _unitCtrl = TextEditingController(text: 'items');
  final _descriptionCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  ItemCategory _category = ItemCategory.food;
  Urgency _urgency = Urgency.normal;
  DateTime? _neededBy;
  bool _saving = false;
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _addressCtrl.text = widget.user.address ?? '';
    _lat = widget.user.lat;
    _lng = widget.user.lng;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _quantityCtrl.dispose();
    _unitCtrl.dispose();
    _descriptionCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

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
      // The readable address is still saved if geocoding is unavailable.
    }
  }

  Future<void> _submit() async {
    final ngoId = widget.user.ngoId;
    if (ngoId == null) {
      showMessage(context, 'No NGO profile is linked to this account.');
      return;
    }
    if (_titleCtrl.text.trim().isEmpty) {
      showMessage(context, 'Give the request a short title.');
      return;
    }
    final quantity = int.tryParse(_quantityCtrl.text.trim()) ?? 0;
    if (quantity <= 0) {
      showMessage(context, 'Quantity must be greater than zero.');
      return;
    }

    setState(() => _saving = true);
    try {
      await _ensureCoordinates();
      await ref
          .read(ngoRepositoryProvider)
          .createRequest(
            ngoId: ngoId,
            title: _titleCtrl.text,
            category: _category,
            description: _descriptionCtrl.text,
            quantityRequested: quantity,
            unit: _unitCtrl.text,
            urgency: _urgency,
            neededBy: _neededBy,
            pickupAddress: _addressCtrl.text,
            lat: _lat,
            lng: _lng,
            actorId: widget.user.id,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showMessage(context, 'Request published to the Donify community.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickNeededBy() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 3)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 180)),
    );
    if (picked != null) setState(() => _neededBy = picked);
  }

  @override
  Widget build(BuildContext context) {
    final ngoId = widget.user.ngoId;
    final cooldowns = ngoId == null
        ? const <CategoryCooldown>[]
        : ref.watch(ngoCooldownsProvider(ngoId)).asData?.value ??
              const <CategoryCooldown>[];
    CategoryCooldown? categoryCooldown;
    for (final cooldown in cooldowns) {
      if (cooldown.category == _category) {
        categoryCooldown = cooldown;
        break;
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Request support',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.palette.amber,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.palette.amberBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.timer_outlined, color: context.palette.amberText),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Urgent requests are matched first. Donors see your request with clear reasons when their item fits.',
                    style: TextStyle(
                      color: context.palette.amberText,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'What does your community need?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _titleCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Request title',
              hintText: 'e.g. Meal boxes for the weekend kitchen',
            ),
          ),
          const SizedBox(height: 14),
          const Text('Category', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          CategoryChips(
            selected: _category,
            onSelected: (category) => setState(() => _category = category),
          ),
          if (categoryCooldown != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.palette.amber,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.palette.amberBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.hourglass_bottom,
                    size: 18,
                    color: context.palette.amberText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${_category.label} requests are paused until '
                      '${formatTime(categoryCooldown.expiresAt)} because a '
                      '${_category.label.toLowerCase()} request was recently '
                      'accepted. Choose another category or come back later.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: context.palette.amberText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _quantityCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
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
          DropdownButtonFormField<Urgency>(
            initialValue: _urgency,
            decoration: const InputDecoration(labelText: 'Urgency'),
            items: [
              for (final urgency in Urgency.values)
                DropdownMenuItem(
                  value: urgency,
                  child: Text('${urgency.label} urgency'),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _urgency = value);
            },
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _pickNeededBy,
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Needed by',
                prefixIcon: Icon(Icons.event_outlined),
              ),
              child: Text(
                _neededBy == null ? 'Select a date' : formatDate(_neededBy),
              ),
            ),
          ),
          const SizedBox(height: 14),
          PickupLocationField(
            controller: _addressCtrl,
            initialLat: widget.user.lat,
            initialLng: widget.user.lng,
            label: 'Collection location',
            hint: 'Where should donors bring the items?',
            onCoordinatesChanged: (lat, lng) => setState(() {
              _lat = lat;
              _lng = lng;
            }),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _descriptionCtrl,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Tell donors what to know',
              hintText: 'Share delivery details, sizes or preferred items',
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _saving || categoryCooldown != null ? null : _submit,
              icon: _saving
                  ? SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        color: context.scheme.onPrimary,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.campaign_outlined),
              label: const Text('Publish request'),
            ),
          ),
        ],
      ),
    );
  }
}
