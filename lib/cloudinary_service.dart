// Uploads a worker document (e.g. Aadhaar photo/PDF) to Cloudinary
// using an unsigned upload preset — no API secret is needed in the app.
// The file itself is stored on Cloudinary; only its URL is saved in
// Supabase (worker_documents). Works on web and mobile.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config/cloudinary_config.dart';

class CloudinaryService {
  /// Uploads [bytes] as [fileName] and returns the secure URL of the
  /// stored file. Throws a readable error when Cloudinary is not
  /// configured yet or the upload fails.
  static Future<String> uploadDocument({
    required List<int> bytes,
    required String fileName,
  }) async {
    if (!CloudinaryConfig.isConfigured) {
      throw StateError(
        'Document upload is not set up yet. Ask the manager to add the Cloudinary details.',
      );
    }
    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/${CloudinaryConfig.cloudName}/upload',
    );
    final request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = CloudinaryConfig.uploadPreset
      ..fields['folder'] = CloudinaryConfig.folder
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200) {
      String detail = '';
      try {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final error = decoded['error'] as Map<String, dynamic>?;
        detail = (error?['message'] as String?) ?? '';
      } catch (_) {}
      throw StateError(
        'Upload failed${detail.isNotEmpty ? ': $detail' : '. Please try again.'}',
      );
    }
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final url = decoded['secure_url'] as String?;
    if (url == null || url.isEmpty) {
      throw StateError('Upload failed. Please try again.');
    }
    return url;
  }
}
