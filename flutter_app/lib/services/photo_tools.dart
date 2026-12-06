import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/repository.dart';

/// 첨부 사진 준비: 방향(EXIF)을 바로잡고 줄여서 JPEG 으로 저장한다. Swift PhotoTools 대응.
class PreparedPhoto {
  const PreparedPhoto({required this.full, required this.thumbnail});

  final Uint8List full;
  final Uint8List thumbnail;
}

abstract final class PhotoTools {
  static const fullPixel = 2048;
  static const thumbnailPixel = 300;
  static const maxPhotos = 10;

  /// 무거운 작업이라 별도 isolate 에서. 읽을 수 없는 사진이면 null.
  static Future<PreparedPhoto?> prepare(Uint8List data) => compute(_prepare, data);

  static PreparedPhoto? _prepare(Uint8List data) {
    final decoded = img.decodeImage(data);
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);
    return PreparedPhoto(
      full: _jpeg(oriented, fullPixel, 80),
      thumbnail: _jpeg(oriented, thumbnailPixel, 70),
    );
  }

  static Uint8List _jpeg(img.Image image, int maxPixel, int quality) {
    final longest = image.width > image.height ? image.width : image.height;
    final resized = longest <= maxPixel
        ? image
        : image.width >= image.height
            ? img.copyResize(image, width: maxPixel, interpolation: img.Interpolation.average)
            : img.copyResize(image, height: maxPixel, interpolation: img.Interpolation.average);
    return img.encodeJpg(resized, quality: quality);
  }

  /// 앱 지원 폴더 attachments/ 아래에 저장하고 경로를 돌려준다.
  static Future<({String imagePath, String thumbPath})> save(PreparedPhoto photo) async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'attachments'));
    await dir.create(recursive: true);
    final id = newId();
    final imagePath = p.join(dir.path, '$id.jpg');
    final thumbPath = p.join(dir.path, '${id}_thumb.jpg');
    await File(imagePath).writeAsBytes(photo.full, flush: true);
    await File(thumbPath).writeAsBytes(photo.thumbnail, flush: true);
    return (imagePath: imagePath, thumbPath: thumbPath);
  }

  /// 첨부를 지운 뒤 파일도 지운다(없으면 무시).
  static Future<void> deleteFiles(String? imagePath, String? thumbPath) async {
    for (final path in [imagePath, thumbPath]) {
      if (path == null) continue;
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }
}
