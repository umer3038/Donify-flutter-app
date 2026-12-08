import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../styles/app_styles.dart';
import '../location_service.dart';
import 'app_widgets.dart';

/// Pickup address input with three ways to choose a location:
///
///  * the address saved on the profile (pre-filled by the caller),
///  * the device GPS ("Use my current location"),
///  * a manual address search that also resolves coordinates.
///
/// The field reports coordinates through [onCoordinatesChanged]. Typing a
/// different address clears the pin so a stale coordinate is never attached to
/// a new address.
class PickupLocationField extends ConsumerStatefulWidget {
  const PickupLocationField({
    super.key,
    required this.controller,
    required this.onCoordinatesChanged,
    this.initialLat,
    this.initialLng,
    this.label = 'Pickup location',
    this.hint = 'Where should the NGO collect it?',
  });

  final TextEditingController controller;
  final void Function(double? lat, double? lng) onCoordinatesChanged;
  final double? initialLat;
  final double? initialLng;
  final String label;
  final String hint;

  @override
  ConsumerState<PickupLocationField> createState() =>
      _PickupLocationFieldState();
}

class _PickupLocationFieldState extends ConsumerState<PickupLocationField> {
  late double? _lat = widget.controller.text.isEmpty ? null : widget.initialLat;
  late double? _lng = widget.controller.text.isEmpty ? null : widget.initialLng;
  late String? _resolvedLabel = widget.controller.text.isEmpty
      ? null
      : widget.controller.text;
  bool _busy = false;

  bool get _hasPin => _lat != null && _lng != null;

  void _applyPlace(GeoPlace place) {
    widget.controller.text = place.label;
    setState(() {
      _lat = place.lat;
      _lng = place.lng;
      _resolvedLabel = place.label;
    });
    widget.onCoordinatesChanged(place.lat, place.lng);
  }

  void _onTextChanged(String value) {
    if (value == _resolvedLabel) return;
    setState(() {
      _lat = null;
      _lng = null;
      _resolvedLabel = null;
    });
    widget.onCoordinatesChanged(null, null);
  }

  Future<void> _useCurrentLocation() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final place = await ref.read(locationServiceProvider).currentPlace();
      if (!mounted) return;
      _applyPlace(place);
      showMessage(context, 'Using your current location.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() async {
    if (_busy) return;
    final place = await showDialog<GeoPlace>(
      context: context,
      builder: (_) =>
          _AddressSearchDialog(initialQuery: widget.controller.text),
    );
    if (place == null || !mounted) return;
    _applyPlace(place);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: widget.controller,
          onChanged: _onTextChanged,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.location_on_outlined),
            hintText: widget.hint,
            helperText: _hasPin
                ? 'Nearby NGOs within 10 km are notified when you post.'
                : 'Search, use GPS, or type the address.',
            helperMaxLines: 2,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _useCurrentLocation,
                icon: _busy
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, size: 18),
                label: const Text(
                  'Use my current location',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _search,
                icon: const Icon(Icons.search, size: 18),
                label: const Text(
                  'Search address',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
        if (_hasPin)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.pin_drop_outlined, size: 14, color: palette.primary),
                const SizedBox(width: 4),
                Text(
                  'Pin set: ${_lat!.toStringAsFixed(4)}, '
                  '${_lng!.toStringAsFixed(4)}',
                  style: TextStyle(fontSize: 11, color: palette.textLight),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AddressSearchDialog extends ConsumerStatefulWidget {
  const _AddressSearchDialog({this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<_AddressSearchDialog> createState() =>
      _AddressSearchDialogState();
}

class _AddressSearchDialogState extends ConsumerState<_AddressSearchDialog> {
  late final _queryCtrl = TextEditingController(
    text: widget.initialQuery ?? '',
  );
  List<GeoPlace> _results = const [];
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await ref
          .read(locationServiceProvider)
          .search(_queryCtrl.text);
      if (!mounted) return;
      setState(() => _results = results);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is Exception ? error.toString() : '$error');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      title: const Text('Search for an address'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _queryCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Street, area or landmark',
                hintText: 'e.g. 12 Oxford Street, Accra',
              ),
              onSubmitted: (_) => _run(),
            ),
            const SizedBox(height: 10),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(),
              )
            else if (_error != null)
              Text(
                _error!,
                style: TextStyle(fontSize: 12, color: palette.danger),
              )
            else if (_results.isEmpty)
              Text(
                'Type at least 3 characters and tap Search.',
                style: TextStyle(fontSize: 12, color: palette.textLight),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final place = _results[index];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.place_outlined, size: 18),
                      title: Text(
                        place.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onTap: () => Navigator.pop(context, place),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _searching ? null : _run,
          child: const Text('Search'),
        ),
      ],
    );
  }
}
