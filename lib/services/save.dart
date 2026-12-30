import 'dart:io' show File, Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:share_plus/share_plus.dart';

/// Lets the person pick where to save, on every platform.
/// Returns true if something was (probably) saved, false if they cancelled.
Future<bool> saveBytes({
  required String fileName,
  required Uint8List bytes,
  required String extension,
}) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: 'Save $fileName',
    fileName: fileName,
    bytes: bytes, // required on mobile + web, ignored on desktop
    type: FileType.custom,
    allowedExtensions: [extension],
  );
  if (kIsWeb) return true; // the browser downloads it; no path comes back
  if (path == null) return false;
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    // desktop file_picker only returns the chosen path - writing is on us
    await File(path).writeAsBytes(bytes);
  }
  return true;
}

class PickedPath {
  final String path;
  final String name;
  const PickedPath(this.path, this.name);
}

/// Picks a video and returns its path on disk (nothing is loaded into memory).
Future<PickedPath?> pickVideoPath() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.video, withData: false);
  if (result == null || result.files.isEmpty) return null;
  final f = result.files.single;
  final path = f.path;
  if (path == null) return null;
  return PickedPath(path, f.name);
}

/// Saves a (possibly big) file from disk without loading it into memory.
/// Desktop: save dialog, then a plain file copy. Phone: the system share sheet, which can
/// "Save to Files / Downloads", Drive, WhatsApp... Throws on real errors so the UI can say so.
Future<bool> saveFileFromPath({
  required String path,
  required String fileName,
  required String extension,
}) async {
  if (kIsWeb) {
    final bytes = await File(path).readAsBytes();
    return saveBytes(fileName: fileName, bytes: bytes, extension: extension);
  }
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    final dest = await FilePicker.platform.saveFile(
      dialogTitle: 'Save $fileName',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [extension],
    );
    if (dest == null) return false;
    await File(path).copy(dest);
    return true;
  }
  final mime = switch (extension) {
    'gif' => 'image/gif',
    'mp4' => 'video/mp4',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'wav' => 'audio/wav',
    'flac' => 'audio/flac',
    _ => 'application/octet-stream',
  };
  final result = await Share.shareXFiles(
    [XFile(path, mimeType: mime, name: fileName)],
    subject: fileName,
  );
  return result.status != ShareResultStatus.dismissed;
}

class PickedFile {
  final String name;
  final Uint8List bytes;
  const PickedFile(this.name, this.bytes);
}

Future<PickedFile?> pickImageFile() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.image,
    withData: true, // gives us the bytes on every platform, including web
  );
  if (result == null || result.files.isEmpty) return null;
  final f = result.files.single;
  final bytes = f.bytes;
  if (bytes == null) return null;
  return PickedFile(f.name, bytes);
}
