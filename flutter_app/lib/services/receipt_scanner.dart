import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/local_day.dart';
import '../core/receipt/receipt_parser.dart';
import 'photo_tools.dart';

/// 영수증 사진 한 장을 읽은 결과. 입력 화면에 미리 채워 보여 주고, 저장은 사용자가 한다.
class ReceiptScan {
  const ReceiptScan({required this.photo, required this.lines, required this.draft, required this.ocrAvailable});

  final PreparedPhoto photo;
  final List<String> lines;
  final ReceiptDraft draft;

  /// 이 기기에서 글자 인식을 했는지(데스크톱은 아직 사진만 첨부).
  final bool ocrAvailable;
}

class ReceiptScanException implements Exception {
  const ReceiptScanException(this.code);

  /// 'unreadableImage' — 화면에서 번역한다.
  final String code;
}

/// 영수증 사진을 거래에 함께 저장할지. 마지막에 고른 대로 이 기기에 기억하고, 처음에는 저장하지 않는다.
abstract final class ReceiptPhotoChoice {
  static const _key = 'keepReceiptPhoto';

  static Future<bool> load() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  static Future<void> save(bool value) async => (await SharedPreferences.getInstance()).setBool(_key, value);
}

/// 기기 안에서만 글자를 읽는다(Android 는 ML Kit, iOS·Mac 은 Vision — iOS 용 ML Kit 은 한국어를 못 읽는다). 사진은 밖으로 보내지 않는다.
abstract final class ReceiptScanner {
  static bool get canRecognize => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  static const _appleChannel = MethodChannel('moneybook/ocr');

  static Future<ReceiptScan> scan(Uint8List data, {LocalDay? today}) async {
    final photo = await PhotoTools.prepare(data);
    if (photo == null) throw const ReceiptScanException('unreadableImage');
    var lines = <String>[];
    if (canRecognize) {
      // ML Kit 은 파일 경로로 받는다. 방향을 바로잡은 사진으로 읽는다.
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'receipt_scan.jpg'));
      await file.writeAsBytes(photo.full, flush: true);
      if (Platform.isMacOS || Platform.isIOS) {
        try {
          final pieces = await _appleChannel.invokeListMethod<Map<Object?, Object?>>('recognize', {'path': file.path}) ?? [];
          lines = groupIntoLines([
            for (final p in pieces)
              (
                text: p['text'] as String,
                top: (p['top'] as num).toDouble(),
                bottom: (p['bottom'] as num).toDouble(),
                left: (p['left'] as num).toDouble(),
              ),
          ]);
        } finally {
          try {
            await file.delete();
          } catch (_) {}
        }
        final draft = ReceiptParser.parse(lines, today: today ?? LocalDay.today());
        return ReceiptScan(photo: photo, lines: lines, draft: draft, ocrAvailable: true);
      }
      final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
      try {
        final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
        lines = groupIntoLines([
          for (final block in result.blocks)
            for (final line in block.lines)
              if (line.text.trim().isNotEmpty)
                (text: line.text, top: line.boundingBox.top, bottom: line.boundingBox.bottom, left: line.boundingBox.left),
        ]);
      } finally {
        await recognizer.close();
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    final draft = ReceiptParser.parse(lines, today: today ?? LocalDay.today());
    return ReceiptScan(photo: photo, lines: lines, draft: draft, ocrAvailable: canRecognize);
  }

  /// 글자 조각을 같은 높이끼리 한 줄로 합친다("합계 ........ 14,000"이 한 줄이 되도록).
  /// 화면 좌표(위가 0). 위에서 아래로, 같은 줄 안에서는 왼쪽부터.
  static List<String> groupIntoLines(List<({String text, double top, double bottom, double left})> pieces) {
    final sorted = [...pieces]..sort((a, b) => ((a.top + a.bottom) / 2).compareTo((b.top + b.bottom) / 2));
    final lines = <List<({String text, double top, double bottom, double left})>>[];
    for (final piece in sorted) {
      final last = lines.isEmpty ? null : lines.last.last;
      if (last != null) {
        final lastMid = (last.top + last.bottom) / 2, mid = (piece.top + piece.bottom) / 2;
        final height = [last.bottom - last.top, piece.bottom - piece.top].reduce((a, b) => a < b ? a : b);
        if ((lastMid - mid).abs() < height * 0.6) {
          lines.last.add(piece);
          continue;
        }
      }
      lines.add([piece]);
    }
    return [
      for (final line in lines) (([...line]..sort((a, b) => a.left.compareTo(b.left))).map((e) => e.text).join(' ')),
    ];
  }
}
