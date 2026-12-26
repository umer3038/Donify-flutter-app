import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/formatting.dart';
import '../../core/widgets/app_widgets.dart';
import '../../core/widgets/pickup_location_field.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../domain/models/ngo.dart';
import '../../domain/models/user.dart';
import '../../styles/app_styles.dart';

/// Editable donor profile (and the contact details of an NGO partner).
///
/// Donations and requests keep their own pickup address snapshot, so changing
/// these fields never rewrites history.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key, required this.user});

  final AppUser user;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _registrationCtrl = TextEditingController();
  String? _photoUrl;
  double? _lat;
  double? _lng;
  bool _saving = false;
  bool _pickingPhoto = false;
  Ngo? _ngo;

  bool get _isNgo => widget.user.isNgo;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.user.name;
    _phoneCtrl.text = widget.user.phone ?? '';
    _addressCtrl.text = widget.user.address ?? '';
    _photoUrl = widget.user.photoUrl;
    _lat = widget.user.lat;
    _lng = widget.user.lng;
    final ngoId = widget.user.ngoId;
    if (ngoId != null) {
      Future.microtask(() async {
        final ngo = await ref.read(ngoRepositoryProvider).findNgo(ngoId);
        if (!mounted || ngo == null) return;
        setState(() {
          _ngo = ngo;
          _nameCtrl.text = ngo.name;
          _phoneCtrl.text = ngo.phone ?? _phoneCtrl.text;
          _addressCtrl.text = ngo.address.isNotEmpty
              ? ngo.address
              : _addressCtrl.text;
          _photoUrl = ngo.photoUrl ?? _photoUrl;
          _registrationCtrl.text = ngo.registrationNumber ?? '';
          _lat = ngo.lat ?? _lat;
          _lng = ngo.lng ?? _lng;
        });
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _registrationCtrl.dispose();
    super.dispose();
  }

  /// Opens the device gallery and stores the chosen picture.
  Future<void> _choosePhoto() async {
    if (_pickingPhoto) return;
    setState(() => _pickingPhoto = true);
    final photo = await pickPhotoWithPrompt(context);
    if (!mounted) return;
    setState(() {
      if (photo != null) _photoUrl = photo;
      _pickingPhoto = false;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_nameCtrl.text.trim().isEmpty) {
      showMessage(context, 'Please enter a name.');
      return;
    }
    if (_addressCtrl.text.trim().isEmpty) {
      showMessage(context, 'Add the address where items are collected.');
      return;
    }
    setState(() => _saving = true);
    try {
      final photo = _photoUrl?.trim() ?? '';
      final photoValue = photo.isEmpty ? null : photo;
      if (_isNgo && widget.user.ngoId != null) {
        await ref
            .read(ngoRepositoryProvider)
            .updateNgoProfile(
              ngoId: widget.user.ngoId!,
              name: _nameCtrl.text,
              address: _addressCtrl.text,
              phone: _phoneCtrl.text,
              registrationNumber: _registrationCtrl.text,
              photoUrl: photoValue,
              lat: _lat,
              lng: _lng,
              actorId: widget.user.id,
            );
        await ref
            .read(authRepositoryProvider)
            .updateProfile(
              userId: widget.user.id,
              name: _nameCtrl.text,
              phone: _phoneCtrl.text,
              address: _addressCtrl.text,
              photoUrl: photoValue,
              lat: _lat,
              lng: _lng,
            );
      } else {
        await ref
            .read(authRepositoryProvider)
            .updateProfile(
              userId: widget.user.id,
              name: _nameCtrl.text,
              phone: _phoneCtrl.text,
              address: _addressCtrl.text,
              photoUrl: photoValue,
              lat: _lat,
              lng: _lng,
            );
      }
      if (!mounted) return;
      showMessage(context, 'Profile updated.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isNgo ? 'Edit organisation profile' : 'Edit profile',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Center(
            child: Column(
              children: [
                ProfileAvatar(
                  name: _nameCtrl.text,
                  photoUrl: _photoUrl,
                ),
                const SizedBox(height: 10),
                Text(
                  _isNgo ? 'Organisation logo' : 'Profile photo',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.textLight,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickingPhoto ? null : _choosePhoto,
                      icon: _pickingPhoto
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(
                        _photoUrl == null || _photoUrl!.isEmpty
                            ? 'Choose from device'
                            : 'Change photo',
                      ),
                    ),
                    if (_photoUrl != null && _photoUrl!.isNotEmpty)
                      TextButton.icon(
                        onPressed: _pickingPhoto
                            ? null
                            : () => setState(() => _photoUrl = null),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remove'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Pick a picture from your device. It is resized to 512 px '
                  'before it is saved.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: palette.textLight),
                ),
              ],
            ),
          ),
          if (!_isNgo) ...[
            const SizedBox(height: 18),
            AppCard(
              child: Row(
                children: [
                  Icon(Icons.stars_rounded, color: palette.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Level ${widget.user.computedLevel} · '
                          '${widget.user.points} points',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: widget.user.levelProgress,
                            minHeight: 6,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.user.pointsToNextLevel} points to '
                          'Level ${widget.user.computedLevel + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          TextField(
            controller: _nameCtrl,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: _isNgo ? 'Organisation name' : 'Full name',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
          ),
          if (_isNgo) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _registrationCtrl,
              decoration: const InputDecoration(
                labelText: 'Registration number',
                hintText: 'Official NGO registration',
              ),
            ),
          ],
          const SizedBox(height: 14),
          PickupLocationField(
            controller: _addressCtrl,
            initialLat: _lat,
            initialLng: _lng,
            label: _isNgo ? 'Collection address' : 'Home address',
            hint: _isNgo
                ? 'Where donors deliver items'
                : 'Used as the default pickup location',
            onCoordinatesChanged: (lat, lng) => setState(() {
              _lat = lat;
              _lng = lng;
            }),
          ),
          const SizedBox(height: 14),
          Text(
            'Email: ${widget.user.email}',
            style: TextStyle(fontSize: 12, color: palette.textLight),
          ),
          if (_ngo != null) ...[
            const SizedBox(height: 4),
            Text(
              'Verification: ${_ngo!.verificationStatus.label} · '
              'Joined ${formatDate(_ngo!.createdAt)}',
              style: TextStyle(fontSize: 12, color: palette.textLight),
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
                  : const Icon(Icons.save_outlined),
              label: const Text('Save profile'),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Changing your profile does not change donations or requests you '
            'already posted.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: palette.textLight),
          ),
        ],
      ),
    );
  }
}
