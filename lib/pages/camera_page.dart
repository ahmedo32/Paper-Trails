import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../pages/crop_page.dart';  // make sure this import is here
import '../services/image_source_picker.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  Future<void> _pickImage(ImageSource source) async {
    final XFile? picked = await pickScanImage(context, source);
    if (!mounted || picked == null) return;

    // 1) Wrap picked image in a File
    final File rawFile = File(picked.path);

    // 2) Open the crop UI
    final File? croppedFile = await Navigator.push<File?>(
      context,
      MaterialPageRoute(
        builder: (_) => CropPage(image: rawFile),
      ),
    );

    // 3) If the user actually cropped, go to your OCR/ResultPage
    if (croppedFile != null && mounted) {
      Navigator.pushNamed(
        context,
        '/result',
        arguments: croppedFile,
      );
    }
    // else: they cancelled the crop dialog, do nothing (stay here)
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pick or Take a Photo')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Take Photo'),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo),
                  label: const Text('Pick from Gallery'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
