import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../styles/app_styles.dart';
import 'app_widgets.dart';

/// Largest picture we keep. Firestore limits one field to 1 MiB, and the
/// picture is stored base64-encoded inside a document field, so stay well
/// below that limit.
const int _maxPhotoBytes = 600 * 1024;

/// Opens the device gallery and returns the chosen picture as a `data:` URI.
///
/// The picture is shrunk to at most [maxSide] pixels, so the same text column
/// holds it on every platform (web, Android, iOS) without a file server.
/// Returns null when the user cancels or the picture cannot be used; in that
/// case a short message is shown, so callers need no error text of their own.
Future<String?> pickPhotoWithPrompt(
  BuildContext context, {
  int maxSide = 512,
  int quality = 80,
}) async {
  try {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: maxSide.toDouble(),
      maxHeight: maxSide.toDouble(),
      imageQuality: quality,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    if (bytes.length > _maxPhotoBytes) {
      if (context.mounted) {
        showMessage(
          context,
          'That picture is too large. Choose a smaller one.',
        );
      }
      return null;
    }
    final mime = (file.mimeType ?? _mimeForName(file.name)).toLowerCase();
    return 'data:$mime;base64,${base64Encode(bytes)}';
  } catch (_) {
    if (context.mounted) {
      showMessage(context, 'Could not open that picture. Try another one.');
    }
    return null;
  }
}

String _mimeForName(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}

/// Decodes the base64 part of a `data:` URI. Returns null for other values.
Uint8List? _decodePhotoBytes(String? photo) {
  final value = photo?.trim() ?? '';
  if (!value.startsWith('data:')) return null;
  final comma = value.indexOf(',');
  if (comma < 0 || comma == value.length - 1) return null;
  try {
    return base64Decode(value.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// Shows a stored photo. Accepts a `data:` URI or an older http(s) link, and
/// shows nothing when the value cannot be read.
class PhotoImage extends StatelessWidget {
  const PhotoImage({
    super.key,
    required this.photo,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  final String photo;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final value = photo.trim();
    final bytes = _decodePhotoBytes(value);
    if (bytes != null) {
      return Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return Image.network(
        value,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Round profile picture. Shows the stored photo, or the first letter of the
/// name when there is none.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.photoUrl,
    this.radius = 38,
  });

  final String name;
  final String? photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = radius * 2;
    final photo = photoUrl?.trim() ?? '';
    final showPhoto =
        photo.startsWith('data:') ||
        photo.startsWith('http://') ||
        photo.startsWith('https://');
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.primarySoft,
        shape: BoxShape.circle,
      ),
      child: !showPhoto
          ? Text(
              initial,
              style: TextStyle(
                fontSize: radius * 0.72,
                fontWeight: FontWeight.w800,
                color: palette.primary,
              ),
            )
          : PhotoImage(photo: photo, width: size, height: size),
    );
  }
}
