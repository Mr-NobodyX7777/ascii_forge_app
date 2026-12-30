// One import for the rest of the app. On the web there is no ffmpeg, so a stub is used there.
export 'ffmpeg_types.dart';
export 'ffmpeg_service_stub.dart' if (dart.library.io) 'ffmpeg_service_io.dart';
