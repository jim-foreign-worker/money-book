import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';

import 'cloud.dart';

/// 첨부 사진 파일 동기화(로그인했을 때만).
/// - 올리기: 이 기기에서 찍은 사진 중 아직 안 올린 것. 사진 행(attachments)이 서버에 올라간 뒤에 올린다
///   (서버 저장소 권한이 그 행을 보고 허락하므로).
/// - 받기: 다른 기기·가족이 올린 사진 중 이 기기에 없는 것(썸네일과 원본).
/// - 정리: 다른 기기에서 지워 사진 행이 사라진 파일은 이 기기에서도 지운다.
/// 서버의 파일 삭제는 서버가 한다(storage_trash → storage-cleanup).
class PhotoSync {
  PhotoSync(this.db, this.cloud, {Future<String> Function()? folder, this.retryEvery = const Duration(minutes: 5)})
      : _folder = folder ?? _defaultFolder;

  final PowerSyncDatabase db;
  final CloudService cloud;
  final Future<String> Function() _folder;
  final Duration retryEvery;

  StreamSubscription<void>? _changes;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;

  /// 아직 서버에 없던 사진(올린 기기가 아직 못 올림): 다음 주기에 다시 본다.
  final _notYet = <String>{};

  static Future<String> _defaultFolder() async => p.join((await getApplicationSupportDirectory()).path, 'attachments');

  bool get started => _changes != null;

  void start() {
    if (started) return;
    _changes = db
        .watch('SELECT (SELECT COUNT(*) FROM attachments) AS a, (SELECT COUNT(*) FROM attachment_files) AS f, '
            '(SELECT COUNT(*) FROM ps_crud) AS c')
        .listen((_) => _kick());
    _timer = Timer.periodic(retryEvery, (_) {
      _notYet.clear();
      _kick();
    });
  }

  Future<void> stop() async {
    await _changes?.cancel();
    _changes = null;
    _timer?.cancel();
    _timer = null;
    await _running;
  }

  void _kick() {
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await runOnce();
      } catch (e) {
        debugPrint('photo sync stopped ${e.runtimeType}'); // 인터넷 등: 다음 변경이나 주기에 다시
      }
    } while (_again && started);
  }

  @visibleForTesting
  Future<void> runOnce() async {
    if (cloud.currentUser == null) return;
    await _upload();
    await _download();
    await _cleanUp();
  }

  Future<void> _upload() async {
    final rows = await db.getAll(
        'SELECT f.id, f.image_path, f.thumb_path, a.storage_path, a.thumb_path AS remote_thumb '
        'FROM attachment_files f JOIN attachments a ON a.id = f.id '
        'WHERE COALESCE(f.uploaded, 0) = 0 '
        "AND NOT EXISTS (SELECT 1 FROM ps_crud c WHERE json_extract(c.data, '\$.id') IN (a.id, a.transaction_id))");
    for (final r in rows) {
      final id = r['id'] as String;
      final pairs = [
        (r['image_path'] as String?, r['storage_path'] as String?),
        (r['thumb_path'] as String?, r['remote_thumb'] as String?),
      ];
      try {
        for (final (local, remote) in pairs) {
          if (local == null || remote == null || remote.isEmpty) continue;
          final file = File(local);
          if (!await file.exists()) continue; // 이 기기에서 파일이 사라졌다: 올릴 것이 없다
          await cloud.uploadPhoto(remote, await file.readAsBytes());
        }
      } on CloudException catch (e) {
        if (e.message == CloudService.rejected) continue; // 서버가 이 사진만 거부(예: 사진 행이 거부됨): 다른 사진은 계속
        rethrow;
      }
      await db.execute('UPDATE attachment_files SET uploaded = 1 WHERE id = ?', [id]);
    }
  }

  Future<void> _download() async {
    final rows = await db.getAll('SELECT a.id, a.storage_path, a.thumb_path FROM attachments a '
        'WHERE NOT EXISTS (SELECT 1 FROM attachment_files f WHERE f.id = a.id) ORDER BY a.created_at DESC');
    final dir = await _folder();
    for (final r in rows) {
      final id = r['id'] as String;
      if (_notYet.contains(id)) continue;
      final remoteThumb = r['thumb_path'] as String? ?? '';
      final thumb = remoteThumb.isEmpty ? null : await cloud.downloadPhoto(remoteThumb);
      final full = await cloud.downloadPhoto(r['storage_path'] as String);
      if (full == null) {
        _notYet.add(id);
        continue;
      }
      await Directory(dir).create(recursive: true);
      final imagePath = p.join(dir, '$id.jpg');
      await File(imagePath).writeAsBytes(full, flush: true);
      String? thumbPath;
      if (thumb != null) {
        thumbPath = p.join(dir, '${id}_thumb.jpg');
        await File(thumbPath).writeAsBytes(thumb, flush: true);
      }
      // 받는 사이 사진 행이 지워졌으면 파일만 남지 않게 정리 단계가 지운다.
      await db.execute('INSERT OR REPLACE INTO attachment_files (id, image_path, thumb_path, uploaded) VALUES (?, ?, ?, 1)',
          [id, imagePath, thumbPath]);
    }
  }

  Future<void> _cleanUp() async {
    final rows = await db.getAll('SELECT f.id, f.image_path, f.thumb_path FROM attachment_files f '
        'WHERE NOT EXISTS (SELECT 1 FROM attachments a WHERE a.id = f.id)');
    for (final r in rows) {
      for (final path in [r['image_path'] as String?, r['thumb_path'] as String?]) {
        if (path == null) continue;
        try {
          await File(path).delete();
        } catch (_) {}
      }
      await db.execute('DELETE FROM attachment_files WHERE id = ?', [r['id']]);
    }
  }
}
