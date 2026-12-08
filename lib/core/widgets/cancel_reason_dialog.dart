import 'package:flutter/material.dart';

/// Predefined reasons shown when a donation is cancelled. NGOs and
/// administrators see the chosen reason alongside the cancelled donation.
const List<String> donationCancelReasons = [
  'Items are no longer available',
  'Pickup time or location no longer works',
  'Donated through another channel',
  'The NGO could not be reached',
  'I created this donation by mistake',
  'Other',
];

/// Asks the donor (or administrator) why they are cancelling and returns the
/// chosen reason, or `null` when the dialog is dismissed.
Future<String?> showCancelReasonDialog(
  BuildContext context, {
  String title = 'Reason for cancellation',
  String confirmLabel = 'Cancel donation',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) =>
        _CancelReasonDialog(title: title, confirmLabel: confirmLabel),
  );
}

class _CancelReasonDialog extends StatefulWidget {
  const _CancelReasonDialog({required this.title, required this.confirmLabel});

  final String title;
  final String confirmLabel;

  @override
  State<_CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<_CancelReasonDialog> {
  final _otherCtrl = TextEditingController();
  String _selected = donationCancelReasons.first;

  bool get _isOther => _selected == 'Other';

  String get _reason => _isOther ? _otherCtrl.text.trim() : _selected;

  @override
  void dispose() {
    _otherCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canCancel = _reason.isNotEmpty;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This is shared with the NGO and administrators so they can '
              'release any reserved items.',
            ),
            const SizedBox(height: 8),
            for (final reason in donationCancelReasons)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  _selected == reason
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                ),
                title: Text(reason),
                onTap: () => setState(() => _selected = reason),
              ),
            if (_isOther)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _otherCtrl,
                  autofocus: true,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Tell us what happened',
                    hintText: 'e.g. The pickup address was wrong',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep donation'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
          onPressed: canCancel ? () => Navigator.pop(context, _reason) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
