// Worker photo picker: Camera / Gallery chooser + square 1:1 crop.
//
// Used by the New Worker dialog and the worker profile screen.
// Works on web and Android:
//   - Picking uses image_picker (camera + gallery). On web, the camera
//     choice falls back to the file picker when the browser cannot
//     provide a camera.
//   - Cropping uses crop_your_image (pure Dart, no native code), so the
//     same square crop works on both platforms. The avatar is shown
//     round, so the crop is 1:1 with a circle preview.
// The photo is always optional: cancelling at any step returns null.
// A cancelled pick never throws; a real failure is a StateError with
// a user-facing message.
import 'dart:async';
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Shows the Camera / Gallery chooser, picks a photo, then opens the
/// square crop screen. Returns (fileName, croppedBytes), or null when
/// the user cancels at any step.
Future<(String, Uint8List)?> pickWorkerPhoto(BuildContext context) async {
  final source = await _choosePhotoSource(context);
  if (source == null) return null;

  final picker = ImagePicker();
  XFile? file;
  try {
    if (source == ImageSource.camera) {
      try {
        file = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
      } catch (_) {
        // Browsers without a camera cannot satisfy the camera source:
        // fall back to the gallery/file picker instead of failing.
        file = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
      }
    } else {
      file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
    }
  } catch (_) {
    throw StateError('Could not pick a photo. Please try again.');
  }
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) return null;
  final name = file.name.isNotEmpty ? file.name : 'photo.jpg';
  if (!context.mounted) return null;

  return _cropPhoto(context, bytes, name);
}

/// Camera / Gallery chooser. Returns null when cancelled.
Future<ImageSource?> _choosePhotoSource(BuildContext context) {
  return showDialog<ImageSource>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Add photo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('Take photo'),
            onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

/// Square 1:1 crop screen. Drag to move, pinch to zoom; the circle
/// preview matches the round avatar. Returns (fileName, croppedBytes),
/// or null when cancelled.
Future<(String, Uint8List)?> _cropPhoto(
  BuildContext context,
  Uint8List bytes,
  String fileName,
) {
  return showDialog<(String, Uint8List)>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final controller = CropController();
      final result = Completer<Uint8List?>();
      bool cropping = false;
      String? error;
      return StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Crop photo'),
          content: SizedBox(
            width: double.maxFinite,
            height: 340,
            child: Column(
              children: [
                const Text(
                  'Drag to move, pinch to zoom. The photo is shown square.',
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Crop(
                    image: bytes,
                    controller: controller,
                    aspectRatio: 1,
                    interactive: true,
                    withCircleUi: true,
                    onCropped: (CropResult r) {
                      switch (r) {
                        case CropSuccess(:final croppedImage):
                          if (!result.isCompleted) {
                            result.complete(croppedImage);
                          }
                        case CropFailure(:final cause):
                          if (!result.isCompleted) {
                            result.completeError(cause);
                          }
                      }
                    },
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: cropping
                  ? null
                  : () async {
                      setState(() => cropping = true);
                      try {
                        controller.crop();
                        final cropped = await result.future;
                        if (ctx.mounted && cropped != null) {
                          Navigator.of(ctx).pop((fileName, cropped));
                        } else if (ctx.mounted) {
                          setState(() => cropping = false);
                        }
                      } catch (_) {
                        if (ctx.mounted) {
                          setState(() {
                            cropping = false;
                            error =
                                'Could not crop the photo. Please try again.';
                          });
                        }
                      }
                    },
              child: const Text('Crop photo'),
            ),
          ],
        ),
      );
    },
  );
}
