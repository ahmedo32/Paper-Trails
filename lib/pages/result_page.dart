import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:google_ml_kit/google_ml_kit.dart' as ml_kit;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

import '../models/ocr_result.dart';
import '../services/pdf_service.dart';
import '../services/db_helper.dart';
import '../services/image_source_picker.dart';
import '../services/notification_service.dart';
import '../services/text_cleanup.dart';
import '../pages/crop_page.dart';
import '../services/ocr_client.dart';

/// Data holder for a page's OCR text and metadata
class PageData {
  final String text;
  final String imagePath;
  final String? lectureCode;
  final String? note;
  final List<String>? tags;
  PageData({
    required this.text,
    required this.imagePath,
    this.lectureCode,
    this.note,
    this.tags,
  });
}

/// Result of the "Save Page" dialog: page data + whether to close
class SavePageResult {
  final PageData page;
  final bool close;
  SavePageResult(this.page, this.close);
}

/// Dialog for editing OCR text and metadata
class SavePageDialog extends StatefulWidget {
  final String initialText;
  final String imagePath;

  /// The last saved page, used to prefill the metadata fields.
  final PageData? previous;

  /// Whether this page is already in the database.
  final bool saved;

  const SavePageDialog({
    super.key,
    required this.initialText,
    required this.imagePath,
    this.previous,
    this.saved = false,
  });

  @override
  State<SavePageDialog> createState() => _SavePageDialogState();
}

class _SavePageDialogState extends State<SavePageDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _text = TextEditingController(text: widget.initialText);
  late final _lecture =
      TextEditingController(text: widget.previous?.lectureCode ?? '');
  late final _note = TextEditingController(text: widget.previous?.note ?? '');
  late final _tags =
      TextEditingController(text: widget.previous?.tags?.join(', ') ?? '');

  @override
  void dispose() {
    _text.dispose();
    _lecture.dispose();
    _note.dispose();
    _tags.dispose();
    super.dispose();
  }

  void _submit({required bool close}) {
    if (!_formKey.currentState!.validate()) return;
    final lecture = _lecture.text.trim().toUpperCase();
    final note = _note.text.trim();
    final page = PageData(
      text: _text.text.trim(),
      imagePath: widget.imagePath,
      lectureCode: lecture.isEmpty ? null : lecture,
      note: note.isEmpty ? null : note,
      tags: _tags.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList(),
    );
    Navigator.pop(context, SavePageResult(page, close));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.saved ? 'Page Saved' : 'Save Page'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _text,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(labelText: 'OCR Text'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _lecture,
                decoration: const InputDecoration(labelText: 'Lecture Code'),
                textCapitalization: TextCapitalization.characters,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _note,
                decoration:
                    const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _tags,
                decoration: const InputDecoration(
                    labelText: 'Tags (comma-separated)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.saved ? 'Close' : 'Cancel'),
        ),
        TextButton(
          onPressed: () => _submit(close: false),
          child: const Text('Add Page'),
        ),
        FilledButton(
          onPressed: () => _submit(close: true),
          child: const Text('Save & Close'),
        ),
      ],
    );
  }
}

/// Top action bar with image editing, text editing, and document sharing
class ActionBar extends StatelessWidget {
  final VoidCallback? onEditImage;
  final VoidCallback? onEditText;
  final VoidCallback? onShareDocument;

  const ActionBar({
    super.key,
    required this.onEditImage,
    required this.onEditText,
    required this.onShareDocument,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      alignment: WrapAlignment.center,
      children: [
        FilledButton.tonalIcon(
          onPressed: onEditImage,
          icon: const Icon(Icons.crop),
          label: const Text('Edit Image'),
        ),
        FilledButton.icon(
          onPressed: onEditText,
          icon: const Icon(Icons.edit),
          label: const Text('Edit Text/Save'),
        ),
        FilledButton.tonalIcon(
          onPressed: onShareDocument,
          icon: const Icon(Icons.share),
          label: const Text('Share Document'),
        ),
      ],
    );
  }
}

/// Main OCR result page with multi-page support
class ResultPage extends StatefulWidget {
  const ResultPage({super.key});
  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  File? _image;
  String _ocrText = '';
  bool _loading = true;
  String? _error;
  bool _started = false;
  final List<PageData> _pages = [];

  /// Position of the current image in [_pages], if it has been added.
  int? _currentPage;
  double _textScale = 1.0;
  bool _autoSave = true;

  /// Database records already written, keyed by page position. [source] is the
  /// picked image and [stored] is the permanent copy the record points to.
  final Map<int, ({int id, String source, String stored, String timestamp})>
      _saved = {};

  /// Position the current image has, or will take, in [_pages].
  int get _slot => _currentPage ?? _pages.length;

  /// The page whose metadata applies to the current image until it's edited.
  PageData? get _previousPage {
    final index = _currentPage;
    if (index != null) return _pages[index];
    return _pages.isEmpty ? null : _pages.last;
  }

  int get _unsavedPages => Iterable<int>.generate(_pages.length)
      .where((i) => !_saved.containsKey(i))
      .length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() => _textScale = prefs.getDouble('textScaleFactor') ?? 1.0);
    });
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is File) {
      _image = args;
      _performOCR();
    } else {
      _ocrText = 'No image provided';
      _loading = false;
    }
  }

  Future<String> _recognizeOnDevice(File image) async {
    final recognizer = ml_kit.GoogleMlKit.vision.textRecognizer();
    try {
      final result = await recognizer
          .processImage(ml_kit.InputImage.fromFile(image));
      return cleanOcrText(result.text);
    } finally {
      await recognizer.close();
    }
  }

  Future<void> _performOCR() async {
    final image = _image;
    if (image == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      _autoSave = prefs.getBool('autoSave') ?? true;

      // Call OCR backend first
      final remote =
          await OCRClient().extractText(await image.readAsBytes());
      var text = remote?.trim() ?? '';

      // Fallback to on-device if the backend gave (almost) nothing
      if (text.length < 5) {
        try {
          final local = await _recognizeOnDevice(image);
          if (local.length > text.length) text = local;
        } catch (_) {
          if (remote == null) rethrow;
        }
      }

      if (!mounted) return;
      final saved = await _autoSaveScan(text);
      unawaited(NotificationService.notify(
        NotificationKind.ocrComplete,
        text.isEmpty
            ? 'No text was found in your scan.'
            : saved
                ? 'Your scan was read and saved.'
                : 'Your scanned text is ready.',
      ));
      if (!mounted) return;
      setState(() {
        _ocrText = text;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      unawaited(NotificationService.notify(
          NotificationKind.ocrComplete, 'Could not read your scan.'));
      setState(() {
        _ocrText = '';
        _error = 'Could not read the text: $e';
        _loading = false;
      });
      return;
    }
    await _showSavePageDialog();
  }

  /// Inserts the record for [slot], or updates the one already written.
  Future<void> _store(int slot, PageData page, PageData? metadata) async {
    final old = _saved[slot];
    final record = OCRResult(
      id: old?.id,
      imagePath: old != null && old.source == page.imagePath
          ? old.stored
          : await DBHelper.persistImage(page.imagePath),
      text: page.text,
      timestamp: old?.timestamp ??
          DateFormat('yyyy-MM-dd – HH:mm').format(DateTime.now()),
      lectureCode: metadata?.lectureCode,
      note: metadata?.note,
      tags: metadata?.tags,
    );

    var id = old?.id;
    if (id == null) {
      id = await DBHelper.insertResult(record);
    } else {
      await DBHelper.updateResult(record);
    }
    _saved[slot] = (
      id: id,
      source: page.imagePath,
      stored: record.imagePath,
      timestamp: record.timestamp,
    );
    if (old != null && old.stored != record.imagePath) {
      await DBHelper.deleteImageIfUnused(old.stored);
    }
  }

  /// Writes a fresh scan to the database when Auto-Save is on.
  /// Returns whether it was saved.
  Future<bool> _autoSaveScan(String text) async {
    if (!_autoSave || text.isEmpty) return false;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _store(_slot, PageData(text: text, imagePath: _image!.path),
          _previousPage);
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Auto-save failed: $e')));
      return false;
    }
  }

  Future<void> _cropImage() async {
    final File? cropped = await Navigator.push<File?>(
      context,
      MaterialPageRoute(builder: (_) => CropPage(image: _image!)),
    );
    if (cropped == null || !mounted) return;
    _image = cropped;
    await _performOCR();
  }

  /// The added pages with [current] replacing or following them.
  List<PageData> _pagesWith(PageData current) {
    final pages = [..._pages];
    final index = _currentPage;
    if (index == null) {
      pages.add(current);
    } else {
      pages[index] = current;
    }
    return pages;
  }

  Future<void> _showSavePageDialog() async {
    final result = await showDialog<SavePageResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SavePageDialog(
        initialText: _ocrText,
        imagePath: _image!.path,
        previous: _previousPage,
        saved: _saved[_slot]?.source == _image!.path,
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _ocrText = result.page.text);
    if (result.close) {
      await _saveAndClose(result.page);
    } else {
      await _addPage(result.page);
    }
  }

  Future<void> _saveAndClose(PageData current) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final pages = _pagesWith(current);
    setState(() => _loading = true);
    try {
      for (var i = 0; i < pages.length; i++) {
        await _store(i, pages[i], current);
      }
      messenger.showSnackBar(SnackBar(
          content: Text(pages.length == 1
              ? 'Record saved'
              : '${pages.length} pages saved')));
      if (mounted) navigator.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Save failed: $e')));
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addPage(PageData current) async {
    setState(() {
      final pages = _pagesWith(current);
      _currentPage ??= pages.length - 1;
      _pages
        ..clear()
        ..addAll(pages);
    });
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Page added (total: ${_pages.length})')),
    );
    if (_autoSave) {
      try {
        await _store(_slot, current, current);
      } catch (e) {
        messenger
            .showSnackBar(SnackBar(content: Text('Auto-save failed: $e')));
      }
      if (!mounted) return;
    }
    final XFile? next = await pickScanImage(context, ImageSource.camera);
    if (!mounted || next == null) return;
    _image = File(next.path);
    _currentPage = null;
    _ocrText = '';
    await _performOCR();
  }

  Future<void> _shareDocument() async {
    final messenger = ScaffoldMessenger.of(context);
    final current = _ocrText.isNotEmpty && _image != null;
    final pages = current
        ? _pagesWith(PageData(text: _ocrText, imagePath: _image!.path))
        : _pages;
    if (pages.isEmpty) {
      messenger
          .showSnackBar(const SnackBar(content: Text('No pages to share.')));
      return;
    }
    setState(() => _loading = true);
    try {
      final files = await PdfService.buildDocument(
          pages.map((p) => p.text).toList());
      await Share.shareXFiles(
        files.map((f) => XFile(f.path)).toList(),
        text: 'OCR Document',
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Share failed: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard pages?'),
        content: Text('$_unsavedPages added page(s) have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = _image != null;
    return PopScope(
      canPop: _unsavedPages == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('OCR Result')),
        body: SafeArea(
          child: Column(
            children: [
              if (_image != null)
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Image.file(_image!, fit: BoxFit.contain),
                  ),
                ),
              if (_loading)
                const Expanded(
                  flex: 3,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Processing…'),
                      ],
                    ),
                  ),
                )
              else ...[
                if (_error != null)
                  FilledButton.icon(
                    onPressed: _performOCR,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ActionBar(
                  onEditImage: hasImage ? _cropImage : null,
                  onEditText: hasImage ? _showSavePageDialog : null,
                  onShareDocument:
                      hasImage || _pages.isNotEmpty ? _shareDocument : null,
                ),
                const Divider(),
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        _error ?? _ocrText,
                        textScaler: TextScaler.linear(_textScale),
                      ),
                    ),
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
