import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Picks a photo downscaled enough to crop and upload quickly.
/// Returns null if the user cancels or access is denied.
Future<XFile?> pickScanImage(BuildContext context, ImageSource source) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    return await ImagePicker().pickImage(
      source: source,
      maxWidth: 2400,
      maxHeight: 2400,
      imageQuality: 90,
    );
  } on PlatformException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not get an image: ${e.message ?? e.code}')),
    );
    return null;
  }
}
