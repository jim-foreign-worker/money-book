import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../services/receipt_scanner.dart';
import '../../ui/components.dart';
import 'attachments.dart';

/// 영수증 단추: 촬영·사진·파일 중에서 고르면 글자를 읽어 [onScanned] 로 넘긴다. 거래 화면의 입력줄과 입력 화면이 함께 쓴다.
class ReceiptScanButton extends StatefulWidget {
  const ReceiptScanButton({super.key, required this.background, required this.onScanned});

  /// 단추가 놓인 곳의 바탕색([ReceiptCameraIcon]).
  final Color background;

  /// 읽은 내용과, 사진도 저장하기로 해 두었는지([ReceiptPhotoChoice]).
  final void Function(ReceiptScan scan, bool keepPhoto) onScanned;

  @override
  State<ReceiptScanButton> createState() => _ReceiptScanButtonState();
}

class _ReceiptScanButtonState extends State<ReceiptScanButton> {
  bool scanning = false;

  Future<void> _scan(String source) async {
    try {
      final data = await pickImages(context, source: source, multiple: false);
      if (data.isEmpty || !mounted) return;
      setState(() => scanning = true);
      final scan = await ReceiptScanner.scan(data.first);
      final keepPhoto = await ReceiptPhotoChoice.load();
      if (!mounted) return;
      setState(() => scanning = false);
      widget.onScanned(scan, keepPhoto);
    } on ReceiptScanException {
      if (mounted) _error(tr(context, '사진을 열 수 없습니다.'));
    } catch (e) {
      debugPrint('receipt scan failed: $e');
      if (mounted) _error(tr(context, '다시 시도하거나 거래를 직접 입력해 주세요. 카메라나 사진 권한이 꺼져 있는지도 확인해 주세요.'));
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  void _error(String message) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(c, '영수증을 읽지 못했습니다')),
          content: Text(message),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '확인')))],
        ),
      );

  @override
  Widget build(BuildContext context) => scanning
      ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
      : PopupMenuButton<String>(
          tooltip: tr(context, '영수증'),
          icon: ReceiptCameraIcon(background: widget.background),
          onSelected: _scan,
          itemBuilder: (c) => [
            if (cameraAvailable)
              PopupMenuItem(value: 'camera', child: ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr(c, '영수증 촬영')))),
            PopupMenuItem(value: 'photos', child: ListTile(leading: const Icon(Icons.photo_outlined), title: Text(tr(c, '사진에서 선택')))),
            PopupMenuItem(value: 'files', child: ListTile(leading: const Icon(Icons.folder_outlined), title: Text(tr(c, '파일에서 선택')))),
          ],
        );
}
