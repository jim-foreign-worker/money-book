import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/data/schema.dart';
import 'package:money_book/services/cloud.dart';
import 'package:money_book/services/photo_sync.dart';
import 'package:powersync/powersync.dart';

import '../features/account/fake_cloud.dart';

void main() {
  late Directory dir;
  late PowerSyncDatabase db;
  late LedgerRepository repo;
  late FakeCloud cloud;
  late PhotoSync sync;
  late String txn;

  /// 서버에 올라간 것으로 치고 대기열을 비운다.
  Future<void> serverAcceptsAll() async {
    while (true) {
      final tx = await db.getNextCrudTransaction();
      if (tx == null) return;
      await tx.complete();
    }
  }

  Future<String> photoFile(String name, List<int> bytes) async {
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mbphoto');
    db = PowerSyncDatabase(schema: schema, path: '${dir.path}/test.db');
    await db.initialize();
    final household = await LedgerRepository.ensureDefaults(db, baseCurrency: CurrencyCode.krw, owner: 'u1');
    repo = LedgerRepository(db, household, userId: 'u1');
    final account = (await repo.watchAccounts().first).first.id;
    txn = newId();
    await db.execute(
        "INSERT INTO transactions (id, household_id, account_id, day_number, kind, amount, created_by, created_at, updated_at) "
        "VALUES (?, ?, ?, 20000, 'expense', '1000', 'u1', '2026-12-07', '2026-12-07')",
        [txn, household, account]);
    cloud = FakeCloud()..signInAs(const CloudUser(id: 'u1'));
    sync = PhotoSync(db, cloud, folder: () async => '${dir.path}/downloaded');
  });

  tearDown(() async {
    await sync.stop();
    await db.close();
    await dir.delete(recursive: true);
  });

  test('사진 행이 서버에 올라간 뒤에 파일을 올리고, 한 번만 올린다', () async {
    final image = await photoFile('a.jpg', [1, 2, 3]);
    final thumb = await photoFile('a_thumb.jpg', [4]);
    await repo.addAttachment(transactionId: txn, imagePath: image, thumbPath: thumb);
    final a = (await repo.watchAttachments(txn).first).single;

    await sync.runOnce();
    expect(cloud.calls.where((c) => c.startsWith('upload')), isEmpty, reason: '사진 행이 아직 서버에 없다');

    await serverAcceptsAll();
    await sync.runOnce();
    final base = '${repo.householdId}/$txn/${a.id}';
    expect(cloud.storage.keys, unorderedEquals(['$base.jpg', '${base}_thumb.jpg']));
    expect(cloud.storage['$base.jpg'], Uint8List.fromList([1, 2, 3]));

    cloud.calls.clear();
    await sync.runOnce();
    expect(cloud.calls.where((c) => c.startsWith('upload')), isEmpty, reason: '이미 올렸다');
  });

  test('예전 버전이 저장한 사진도 촬영 위치를 빼고 올린다', () async {
    final old = img.Image(width: 8, height: 8);
    old.exif.gpsIfd.setGpsLocation(latitude: 37.5, longitude: 127.0);
    final bytes = img.encodeJpg(old);
    expect(img.decodeJpg(bytes)!.exif.gpsIfd.gpsLatitude, isNotNull);
    await repo.addAttachment(transactionId: txn, imagePath: await photoFile('o.jpg', bytes), thumbPath: await photoFile('o_t.jpg', bytes));
    await serverAcceptsAll();
    await sync.runOnce();
    expect(cloud.storage, hasLength(2));
    for (final uploaded in cloud.storage.values) {
      expect(img.decodeJpg(uploaded)!.exif.isEmpty, isTrue);
    }
  });

  test('서버가 거부한 사진은 건너뛰고 다른 사진은 올린다', () async {
    await repo.addAttachment(transactionId: txn, imagePath: await photoFile('x.jpg', [9]), thumbPath: await photoFile('x_t.jpg', [9]));
    await repo.addAttachment(transactionId: txn, imagePath: await photoFile('y.jpg', [8]), thumbPath: await photoFile('y_t.jpg', [8]));
    await serverAcceptsAll();
    cloud.failNext = const CloudException(CloudService.rejected);
    await sync.runOnce();
    expect(cloud.storage.length, 2, reason: '거부된 한 장(사진+썸네일 중 첫 파일에서 멈춤)을 빼고 다른 한 장');
    final left = await db.getAll('SELECT id FROM attachment_files WHERE COALESCE(uploaded, 0) = 0');
    expect(left, hasLength(1));
  });

  test('다른 기기에서 올린 사진을 받고, 그 사진이 지워지면 이 기기 파일도 지운다', () async {
    // 다른 기기가 만든 사진 행(동기화로 내려온 것처럼 attachments 에만 있다)
    final id = newId();
    final base = '${repo.householdId}/$txn/$id';
    await db.execute(
        'INSERT INTO attachments (id, household_id, transaction_id, storage_path, thumb_path, is_receipt, sort_order, created_at) '
        "VALUES (?, ?, ?, ?, ?, 0, 0, '2026-12-07')",
        [id, repo.householdId, txn, '$base.jpg', '${base}_thumb.jpg']);
    await serverAcceptsAll();

    await sync.runOnce();
    expect(await db.getAll('SELECT * FROM attachment_files'), isEmpty, reason: '아직 서버에 파일이 없다');

    cloud.storage['$base.jpg'] = Uint8List.fromList([7, 7]);
    cloud.storage['${base}_thumb.jpg'] = Uint8List.fromList([7]);
    await sync.runOnce();
    expect(await db.getAll('SELECT * FROM attachment_files'), isEmpty, reason: '없던 사진은 다음 주기까지 다시 묻지 않는다');

    final again = PhotoSync(db, cloud, folder: () async => '${dir.path}/downloaded'); // 다음 주기(또는 앱 다시 시작)
    await again.runOnce();
    final row = await db.get('SELECT * FROM attachment_files WHERE id = ?', [id]);
    expect(row['uploaded'], 1);
    expect(await File(row['image_path'] as String).readAsBytes(), [7, 7]);
    expect(await File(row['thumb_path'] as String).readAsBytes(), [7]);
    final shown = (await repo.watchAttachments(txn).first).single;
    expect(shown.imagePath, row['image_path']);

    // 다른 기기에서 지웠다(동기화로 행이 사라짐)
    await db.execute('DELETE FROM attachments WHERE id = ?', [id]);
    await again.runOnce();
    expect(await db.getAll('SELECT * FROM attachment_files'), isEmpty);
    expect(File(row['image_path'] as String).existsSync(), isFalse);
  });

  test('거부된 사진은 다른 변경 때마다 다시 올리지 않는다', () async {
    await repo.addAttachment(transactionId: txn, imagePath: await photoFile('r.jpg', [9]), thumbPath: await photoFile('r_t.jpg', [9]));
    await serverAcceptsAll();
    cloud.failNext = const CloudException(CloudService.rejected);
    await sync.runOnce();
    cloud.calls.clear();
    await sync.runOnce();
    expect(cloud.calls.where((c) => c.startsWith('upload')), isEmpty);
  });

  test('썸네일이 아직 없으면 기다렸다 함께 받고, 계속 없으면 원본만 받는다. 다시 묻는 간격은 늘어난다', () async {
    var now = DateTime(2026, 12, 7, 9);
    final timed = PhotoSync(db, cloud, folder: () async => '${dir.path}/downloaded', clock: () => now);
    final id = newId();
    final base = '${repo.householdId}/$txn/$id';
    await db.execute(
        'INSERT INTO attachments (id, household_id, transaction_id, storage_path, thumb_path, is_receipt, sort_order, created_at) '
        "VALUES (?, ?, ?, ?, ?, 0, 0, '2026-12-07')",
        [id, repo.householdId, txn, '$base.jpg', '${base}_thumb.jpg']);
    await serverAcceptsAll();
    cloud.storage['$base.jpg'] = Uint8List.fromList([5]); // 원본만 올라온 사이

    Future<int> downloadsAfter(Duration wait) async {
      now = now.add(wait);
      cloud.calls.clear();
      await timed.runOnce();
      return cloud.calls.where((c) => c.startsWith('download')).length;
    }

    expect(await downloadsAfter(Duration.zero), 2);
    expect(await db.getAll('SELECT * FROM attachment_files'), isEmpty, reason: '썸네일 없이 저장하지 않는다');
    expect(await downloadsAfter(const Duration(minutes: 4)), 0, reason: '5분 안에는 다시 묻지 않는다');
    expect(await downloadsAfter(const Duration(minutes: 2)), 2);
    expect(await downloadsAfter(const Duration(minutes: 6)), 0, reason: '두 번째부터는 10분');
    expect(await downloadsAfter(const Duration(minutes: 5)), 2);
    expect(await db.getAll('SELECT * FROM attachment_files'), isEmpty);
    expect(await downloadsAfter(const Duration(minutes: 20)), 2, reason: '세 번 기다렸으니 원본만 받는다');
    final row = await db.get('SELECT * FROM attachment_files WHERE id = ?', [id]);
    expect(row['thumb_path'], isNull);
    expect(await File(row['image_path'] as String).readAsBytes(), [5]);
  });

  test('로그인하지 않았으면 아무것도 하지 않는다', () async {
    await repo.addAttachment(transactionId: txn, imagePath: await photoFile('z.jpg', [1]), thumbPath: await photoFile('z_t.jpg', [1]));
    await serverAcceptsAll();
    await cloud.signOut();
    cloud.calls.clear();
    await sync.runOnce();
    expect(cloud.calls, isEmpty);
  });

  test('앱 폴더 경로가 바뀌면 옛 경로의 사진을 새 폴더에서 찾는다', () async {
    final folder = Directory('${dir.path}/new/attachments')..createSync(recursive: true);
    File('${folder.path}/a.jpg').writeAsBytesSync([1]);
    File('${folder.path}/a_thumb.jpg').writeAsBytesSync([2]);
    final here = await photoFile('b.jpg', [3]);
    Future<void> add(String id, String image, String? thumb) =>
        db.execute('INSERT INTO attachment_files (id, image_path, thumb_path, uploaded) VALUES (?, ?, ?, 0)', [id, image, thumb]);
    await add('moved', '/old/attachments/a.jpg', '/old/attachments/a_thumb.jpg');
    await add('here', here, null); // 옛 자리에 그대로 있는 파일은 건드리지 않는다
    await add('lost', '/old/attachments/c.jpg', null); // 어디에도 없으면 그대로 둔다

    await repairPhotoPaths(db, folder.path);

    final rows = {for (final r in await db.getAll('SELECT * FROM attachment_files')) r['id']: r};
    expect(rows['moved']!['image_path'], '${folder.path}/a.jpg');
    expect(rows['moved']!['thumb_path'], '${folder.path}/a_thumb.jpg');
    expect(rows['moved']!['uploaded'], 0);
    expect(rows['here']!['image_path'], here);
    expect(rows['lost']!['image_path'], '/old/attachments/c.jpg');
  });
}
