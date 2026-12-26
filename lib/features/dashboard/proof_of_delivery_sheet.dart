import 'package:flutter/material.dart';

import '../../core/widgets/profile_avatar.dart';
import '../../styles/app_styles.dart';

/// What the NGO captured as proof of delivery.
class ProofOfDelivery {
  const ProofOfDelivery({this.photo, this.note});

  final String? photo;
  final String? note;

  bool get hasContent =>
      (photo?.isNotEmpty ?? false) || (note?.isNotEmpty ?? false);
}

/// Asks the NGO for a photo and/or a short note.
///
/// Returns null when the sheet is closed without saving. Set [requireContent]
/// to true when the caller needs at least one of the two.
Future<ProofOfDelivery?> showProofOfDeliverySheet(
  BuildContext context, {
  required String ctaLabel,
  required String message,
  String title = 'Proof of delivery',
  bool requireContent = false,
  bool requirePhoto = false,
}) {
  return showModalBottomSheet<ProofOfDelivery>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ProofSheet(
      title: title,
      message: message,
      ctaLabel: ctaLabel,
      requireContent: requireContent,
      requirePhoto: requirePhoto,
    ),
  );
}

class _ProofSheet extends StatefulWidget {
  const _ProofSheet({
    required this.title,
    required this.message,
    required this.ctaLabel,
    required this.requireContent,
    this.requirePhoto = false,
  });

  final String title;
  final String message;
  final String ctaLabel;
  final bool requireContent;
  final bool requirePhoto;

  @override
  State<_ProofSheet> createState() => _ProofSheetState();
}

class _ProofSheetState extends State<_ProofSheet> {
  final _noteCtrl = TextEditingController();
  String? _photo;
  bool _picking = false;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _hasContent =>
      (_photo?.isNotEmpty ?? false) || _noteCtrl.text.trim().isNotEmpty;

  bool get _canSave {
    if (widget.requirePhoto) return _photo?.isNotEmpty ?? false;
    if (widget.requireContent) return _hasContent;
    return true;
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    final photo = await pickPhotoWithPrompt(context, maxSide: 800, quality: 70);
    if (!mounted) return;
    setState(() {
      if (photo != null) _photo = photo;
      _picking = false;
    });
  }

  void _save() {
    final note = _noteCtrl.text.trim();
    Navigator.of(context).pop(
      ProofOfDelivery(photo: _photo, note: note.isEmpty ? null : note),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.message,
                style: TextStyle(fontSize: 12, color: palette.textLight),
              ),
              const SizedBox(height: 14),
              if (_photo != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: PhotoImage(
                    photo: _photo!,
                    width: double.infinity,
                    height: 180,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _picking ? null : _pick,
                    icon: _picking
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(
                      _photo == null ? 'Choose photo' : 'Change photo',
                    ),
                  ),
                  if (_photo != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _picking
                          ? null
                          : () => setState(() => _photo = null),
                      child: const Text('Remove'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                onChanged: (_) => setState(() {}),
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Short note (optional)',
                  hintText: 'e.g. 10 cartons of rice received in good condition.',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _canSave ? _save : null,
                        child: Text(widget.ctaLabel),
                      ),
                    ),
                  ),
                ],
              ),
              if (!_canSave) ...[
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    widget.requirePhoto
                        ? 'A photo is needed here.'
                        : 'A photo or a note is needed as proof.',
                    style: TextStyle(fontSize: 10, color: palette.textLight),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
