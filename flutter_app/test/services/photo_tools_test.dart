import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:money_book/services/photo_tools.dart';

/// 휴대폰 사진처럼 촬영 위치·시각·기기 정보와 방향이 든 JPEG.
Uint8List phonePhoto({int width = 60, int height = 40, int orientation = 1}) {
  final photo = img.Image(width: width, height: height);
  img.fill(photo, color: img.ColorRgb8(200, 30, 30));
  photo.exif.imageIfd['Make'] = 'TestMake';
  photo.exif.imageIfd['Model'] = 'TestModel';
  photo.exif.imageIfd['DateTime'] = '2026:12:28 10:00:00';
  photo.exif.imageIfd.orientation = orientation;
  photo.exif.gpsIfd.setGpsLocation(latitude: 37.5, longitude: 127.0);
  return img.encodeJpg(photo);
}

/// SOI 바로 뒤에 조각을 끼운다.
Uint8List withSegment(Uint8List jpeg, int marker, List<int> body) => Uint8List.fromList([
      ...jpeg.sublist(0, 2),
      0xFF, marker, (body.length + 2) >> 8, (body.length + 2) & 0xFF, ...body,
      ...jpeg.sublist(2),
    ]);

void main() {
  test('첨부 사진과 썸네일에 촬영 위치·기기 정보가 남지 않는다', () async {
    // 줄이지 않는 작은 사진과 줄이는 큰 사진 둘 다.
    for (final original in [phonePhoto(), phonePhoto(width: 2400, height: 1600)]) {
      expect(img.decodeJpg(original)!.exif.gpsIfd.gpsLatitude, isNotNull, reason: '시험 사진에는 위치가 있다');
      final ready = (await PhotoTools.prepare(original))!;
      for (final bytes in [ready.full, ready.thumbnail]) {
        expect(img.decodeJpg(bytes)!.exif.isEmpty, isTrue);
        expect(String.fromCharCodes(bytes), isNot(contains('TestM')));
      }
    }
  });

  test('돌려 찍은 사진은 정보를 지워도 바로 선다', () async {
    final ready = (await PhotoTools.prepare(phonePhoto(orientation: 6)))!;
    final photo = img.decodeJpg(ready.full)!;
    expect((photo.width, photo.height), (40, 60));
  });

  test('XMP·IPTC·주석은 빼고 색 프로필은 남기며, 그림은 그대로다', () {
    final plain = img.encodeJpg(img.Image(width: 16, height: 16));
    final icc = withSegment(plain, 0xE2, 'ICC_PROFILE\u0000profile'.codeUnits);
    var dirty = icc;
    for (final (marker, text) in [(0xE1, 'http://ns.adobe.com/xap/1.0/ GPS'), (0xED, 'Photoshop 3.0'), (0xFE, 'comment')]) {
      dirty = withSegment(dirty, marker, text.codeUnits);
    }
    expect(PhotoTools.withoutMetadata(dirty), icc);
  });

  test('JPEG 이 아니거나 잘린 파일은 건드리지 않는다', () {
    for (final bytes in [<int>[], [1, 2, 3], [0xFF, 0xD8, 0xFF, 0xE1, 0x40, 0x00, 1]]) {
      final data = Uint8List.fromList(bytes);
      expect(PhotoTools.withoutMetadata(data), data);
    }
  });
}
