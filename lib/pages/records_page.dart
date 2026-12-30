import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../services/db_helper.dart';
import '../services/pdf_service.dart';
import '../models/ocr_result.dart';

/// Applies the search box, lecture chip and sort order to [records].
List<OCRResult> filterRecords(
  List<OCRResult> records, {
  String query = '',
  String? lecture,
  bool newestFirst = true,
}) {
  final q = query.trim().toLowerCase();
  return records.where((r) {
    if (lecture != null && r.lectureCode != lecture) return false;
    if (q.isEmpty) return true;
    return [r.text, r.lectureCode, r.note, ...?r.tags]
        .any((field) => field?.toLowerCase().contains(q) ?? false);
  }).toList()
    ..sort((a, b) => newestFirst
        ? b.timestamp.compareTo(a.timestamp)
        : a.timestamp.compareTo(b.timestamp));
}

enum _RecordAction { share, edit, delete }

class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key});

  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  List<OCRResult> _records = [];
  String? _lectureFilter;
  bool _isLoading = true;
  String _searchQuery = '';
  bool _sortDescending = true;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshResults();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refreshResults() async {
    try {
      final records = await DBHelper.getResults();
      if (!mounted) return;
      setState(() {
        _records = records;
        if (!records.any((r) => r.lectureCode == _lectureFilter)) {
          _lectureFilter = null;
        }
      });
    } catch (e) {
      _showMessage('Failed to load records: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _editResult(OCRResult result) async {
    final updated = await showDialog<OCRResult>(
      context: context,
      builder: (_) => _EditRecordDialog(record: result),
    );
    if (updated == null) return;
    try {
      await DBHelper.updateResult(updated);
      await _refreshResults();
      _showMessage('Record updated');
    } catch (e) {
      _showMessage('Update failed: $e');
    }
  }

  Future<void> _deleteResult(OCRResult record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Record'),
        content: const Text('Are you sure you want to delete this record?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      await DBHelper.deleteResult(record);
      await _refreshResults();
      _showMessage('Record deleted');
    } catch (e) {
      _showMessage('Delete failed: $e');
    }
  }

  Future<void> _shareRecord(OCRResult record) async {
    try {
      final files = await PdfService.buildDocument([record.text]);
      await Share.shareXFiles(
        files.map((f) => XFile(f.path)).toList(),
        text: 'OCR from ${record.timestamp}',
      );
    } catch (e) {
      _showMessage('Error sharing: $e');
    }
  }

  void _showDetails(OCRResult r) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Record Details'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (r.lectureCode?.isNotEmpty == true)
                Text(
                  'Lecture: ${r.lectureCode!}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              const SizedBox(height: 8),
              Text('Date: ${r.timestamp}'),
              if (r.note?.isNotEmpty == true) Text('Note: ${r.note}'),
              if (r.tags?.isNotEmpty == true)
                Text('Tags: ${r.tags!.join(', ')}'),
              const SizedBox(height: 8),
              SelectableText(r.text),
              const SizedBox(height: 12),
              if (r.imagePath.isNotEmpty)
                Image.file(
                  File(r.imagePath),
                  height: 200,
                  fit: BoxFit.contain,
                  errorBuilder: (c, e, st) =>
                      const Text("Image couldn't be loaded."),
                )
              else
                const Text("No image available."),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<OCRResult> results) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (results.isEmpty) {
      return Center(
        child: Text(_records.isEmpty
            ? 'No OCR records yet.'
            : 'No records match your search.'),
      );
    }
    return ListView.separated(
      itemCount: results.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final r = results[index];
        final lecture = r.lectureCode?.isNotEmpty == true
            ? r.lectureCode!
            : 'Not specified';
        return ListTile(
          key: ValueKey(r.id),
          title: Text(r.text, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('Lecture: $lecture\nDate: ${r.timestamp}'),
          trailing: PopupMenuButton<_RecordAction>(
            onSelected: (action) => switch (action) {
              _RecordAction.share => _shareRecord(r),
              _RecordAction.edit => _editResult(r),
              _RecordAction.delete => _deleteResult(r),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: _RecordAction.share, child: Text('Share')),
              PopupMenuItem(value: _RecordAction.edit, child: Text('Edit')),
              PopupMenuItem(
                  value: _RecordAction.delete, child: Text('Delete')),
            ],
          ),
          onTap: () => _showDetails(r),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lectureCodes = _records
        .map((r) => r.lectureCode)
        .nonNulls
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    final results = filterRecords(
      _records,
      query: _searchQuery,
      lecture: _lectureFilter,
      newestFirst: _sortDescending,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Saved OCR Records')),
      body: Column(
        children: [
          if (lectureCodes.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final code in [null, ...lectureCodes])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(code ?? 'All'),
                        selected: _lectureFilter == code,
                        onSelected: (_) =>
                            setState(() => _lectureFilter = code),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search text, lecture, note or tag…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        setState(() => _searchQuery = value),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    _sortDescending
                        ? Icons.arrow_downward
                        : Icons.arrow_upward,
                  ),
                  tooltip: _sortDescending ? 'Newest First' : 'Oldest First',
                  onPressed: () =>
                      setState(() => _sortDescending = !_sortDescending),
                ),
              ],
            ),
          ),
          Expanded(child: _buildList(results)),
        ],
      ),
    );
  }
}

class _EditRecordDialog extends StatefulWidget {
  final OCRResult record;
  const _EditRecordDialog({required this.record});

  @override
  State<_EditRecordDialog> createState() => _EditRecordDialogState();
}

class _EditRecordDialogState extends State<_EditRecordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _text = TextEditingController(text: widget.record.text);
  late final _lecture =
      TextEditingController(text: widget.record.lectureCode ?? '');

  @override
  void dispose() {
    _text.dispose();
    _lecture.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final r = widget.record;
    final lecture = _lecture.text.trim().toUpperCase();
    Navigator.pop(
      context,
      OCRResult(
        id: r.id,
        imagePath: r.imagePath,
        text: _text.text.trim(),
        timestamp: r.timestamp,
        lectureCode: lecture.isEmpty ? null : lecture,
        note: r.note,
        tags: r.tags,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit OCR Record'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _text,
                minLines: 3,
                maxLines: 10,
                decoration: const InputDecoration(labelText: 'OCR Text'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Cannot be empty'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _lecture,
                decoration: const InputDecoration(labelText: 'Lecture Code'),
                textCapitalization: TextCapitalization.characters,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
