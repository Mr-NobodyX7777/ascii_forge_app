import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'save.dart';

const int _maxBytes = 60 * 1024 * 1024;

/// Downloads an image from a web link. Throws a [FormatException] with a
/// plain-language message when something goes wrong.
Future<PickedFile> fetchImage(String input) async {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Paste a link first.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
    throw const FormatException('That does not look like a web link.');
  }

  http.Response res;
  try {
    res = await http
        .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': 'Mozilla/5.0 ASCII-Forge'})
        .timeout(const Duration(seconds: 30));
  } on TimeoutException {
    throw const FormatException('The download took too long.');
  } catch (e) {
    throw FormatException(
      kIsWeb
          ? 'The browser blocked this download: most websites do not let other sites fetch their images. '
              'The Android and desktop apps do not have this limit. Or save the image and use "Open image".'
          : 'Could not download the image: $e',
    );
  }

  if (res.statusCode != 200) {
    throw FormatException('The website answered with error ${res.statusCode}.');
  }
  if (res.bodyBytes.length > _maxBytes) {
    throw const FormatException('That image is larger than 60 MB.');
  }
  final Uint8List bytes = res.bodyBytes;

  var name = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
  if (name.isEmpty || !name.contains('.')) name = 'web_image.jpg';
  return PickedFile(name, bytes);
}
