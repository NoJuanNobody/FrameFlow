import 'package:gal/gal.dart';

/// Saves a finished video into the device photo library.
abstract class GallerySaver {
  const GallerySaver();

  /// Asks for add-only photo access. Throws [GalleryAccessDenied] if refused.
  Future<void> ensureAccess();

  /// Copies [path] into the camera roll. Does not request access itself.
  Future<void> saveVideo(String path);
}

class GalleryAccessDenied implements Exception {
  const GalleryAccessDenied();

  @override
  String toString() => 'Photo library access was denied.';
}

/// [GallerySaver] backed by the `gal` package.
///
/// Videos go into a FrameFlow album when the platform allows it.
class GalGallerySaver implements GallerySaver {
  GalGallerySaver({
    Future<bool> Function()? hasAccess,
    Future<bool> Function()? requestAccess,
    Future<void> Function(String path)? putVideo,
    Future<void> Function()? open,
  }) : _hasAccess = hasAccess ?? (() => Gal.hasAccess()),
       _requestAccess = requestAccess ?? (() => Gal.requestAccess()),
       _putVideo = putVideo ?? ((path) => Gal.putVideo(path, album: 'FrameFlow')),
       _open = open ?? Gal.open;

  final Future<bool> Function() _hasAccess;
  final Future<bool> Function() _requestAccess;
  final Future<void> Function(String path) _putVideo;
  final Future<void> Function() _open;

  @override
  Future<void> ensureAccess() async {
    if (await _hasAccess()) return;
    final granted = await _requestAccess();
    if (!granted) throw const GalleryAccessDenied();
  }

  @override
  Future<void> saveVideo(String path) {
    return _putVideo(path);
  }

  Future<void> openAlbum() => _open();
}
