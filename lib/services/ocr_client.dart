import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class OCRClient {
  OCRClient({http.Client? client, String? endpoint})
      : _client = client ?? http.Client(),
        _endpoint = endpoint ?? dotenv.env['BACKEND_URL'];

  final http.Client _client;
  final String? _endpoint;

  /// Returns null if the backend can't be reached or fails,
  /// so the caller can fall back to on-device OCR.
  Future<String?> extractText(Uint8List imageBytes) async {
    final endpoint = _endpoint;
    if (endpoint == null || endpoint.isEmpty) return null;
    try {
      final resp = await _client
          .post(
            Uri.parse(endpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'image': base64Encode(imageBytes)}),
          )
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      return data['text'] as String?;
    } catch (_) {
      return null;
    }
  }
}
