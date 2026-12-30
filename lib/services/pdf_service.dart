import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'notification_service.dart';

/// Supported export formats
enum ExportFormat { pdf, text, both }

/// Where to save exported files
enum SaveLocation { temp, documents }

class PdfService {
  /// Builds PDF and/or TXT exports according to user preferences
  /// and returns the files that were written.
  static Future<List<File>> buildDocument(List<String> pages,
      {Directory? directory}) async {
    final prefs = await SharedPreferences.getInstance();

    // 1) Export format
    final fmt     = ExportFormat.values[prefs.getInt('exportFormat') ?? 0];
    final pattern = prefs.getString('fileNamePattern') ?? 'OCR_{date}_{time}';

    // 2) Save location
    final loc     = SaveLocation.values[prefs.getInt('saveLocation') ?? 0];
    final dir = directory ??
        ((loc == SaveLocation.documents)
            ? await getApplicationDocumentsDirectory()
            : await getTemporaryDirectory());

    // 3) Generate base filename
    final now  = DateTime.now();
    final date = DateFormat('yyyyMMdd').format(now);
    final time = DateFormat('HHmmss').format(now);
    var baseName = pattern
        .replaceAll('{date}', date)
        .replaceAll('{time}', time)
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    if (baseName.isEmpty) baseName = 'OCR_${date}_$time';

    final files = <File>[];

    // 4) Create PDF if needed
    if (fmt == ExportFormat.pdf || fmt == ExportFormat.both) {
      // The built-in PDF fonts can't render Turkish characters.
      final doc = pw.Document(
        theme: pw.ThemeData.withFont(
          base: pw.Font.ttf(
              await rootBundle.load('assets/fonts/Roboto-Regular.ttf')),
          bold: pw.Font.ttf(
              await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
        ),
      );
      for (var i = 0; i < pages.length; i++) {
        doc.addPage(
          pw.MultiPage(
            maxPages: 100,
            build: (_) => [
              pw.Text(
                'Page ${i + 1}',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 8),
              for (final line in pages[i].split('\n'))
                pw.Text(line.isEmpty ? ' ' : line,
                    overflow: pw.TextOverflow.span),
            ],
          ),
        );
      }
      files.add(await File('${dir.path}/$baseName.pdf')
          .writeAsBytes(await doc.save()));
    }

    // 5) Create TXT if needed
    if (fmt == ExportFormat.text || fmt == ExportFormat.both) {
      files.add(await File('${dir.path}/$baseName.txt')
          .writeAsString(pages.join('\n\n')));
    }

    await NotificationService.notify(NotificationKind.export,
        'Exported ${files.map((f) => f.uri.pathSegments.last).join(', ')}');

    return files;
  }
}
