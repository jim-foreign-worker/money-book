import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../l10n/tr.dart';
import '../../services/photo_tools.dart';
import '../../ui/components.dart';

/// 입력 화면에서 다루는 사진 한 장. 이미 저장된 첨부이거나, 이번에 새로 고른 사진이다.
class EditorPhoto {
  EditorPhoto({this.existing, this.prepared, this.isReceipt = false});

  final Attachment? existing;
  final PreparedPhoto? prepared;
  final bool isReceipt;

  Widget thumbnail({double size = 84}) {
    if (prepared != null) return Image.memory(prepared!.thumbnail, width: size, height: size, fit: BoxFit.cover);
    final path = existing?.thumbPath ?? existing?.imagePath;
    if (path != null) {
      return Image.file(File(path), width: size, height: size, fit: BoxFit.cover,
          errorBuilder: (_, _, _) => SizedBox(width: size, height: size));
    }
    return SizedBox(width: size, height: size);
  }

  Widget full() {
    if (prepared != null) return Image.memory(prepared!.full);
    final path = existing?.imagePath ?? existing?.thumbPath;
    return path == null ? const SizedBox() : Image.file(File(path));
  }
}

bool get cameraAvailable => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// 사진 고르기: 촬영(휴대폰) · 사진 보관함 · 파일. 여러 장이면 [multiple].
Future<List<Uint8List>> pickImages(BuildContext context, {required String source, bool multiple = true}) async {
  final picker = ImagePicker();
  switch (source) {
    case 'camera':
      final shot = await picker.pickImage(source: ImageSource.camera);
      if (shot == null) return [];
      final bytes = await shot.readAsBytes();
      // 촬영한 원본은 앱의 임시 폴더에 남는다. 저장하지 않기로 한 영수증이 남지 않게 바로 지운다.
      try {
        await File(shot.path).delete();
      } catch (_) {}
      return [bytes];
    case 'photos':
      if (multiple) {
        final files = await picker.pickMultiImage();
        return [for (final f in files) await f.readAsBytes()];
      }
      final one = await picker.pickImage(source: ImageSource.gallery);
      return one == null ? [] : [await one.readAsBytes()];
    default:
      if (!multiple) {
        final one = await FilePicker.pickFile(type: FileType.image);
        return one == null ? [] : [await one.readAsBytes()];
      }
      final files = await FilePicker.pickFiles(type: FileType.image);
      return [for (final f in files) await f.readAsBytes()];
  }
}

/// 사진 첨부 구역: 영수증뿐 아니라 음식·물건 사진 등 아무 사진이나 여러 장.
class PhotoAttachmentsSection extends StatefulWidget {
  const PhotoAttachmentsSection({super.key, required this.photos, required this.onChanged});

  final List<EditorPhoto> photos;
  final ValueChanged<List<EditorPhoto>> onChanged;

  @override
  State<PhotoAttachmentsSection> createState() => _PhotoAttachmentsSectionState();
}

class _PhotoAttachmentsSectionState extends State<PhotoAttachmentsSection> {
  bool loading = false;

  Future<void> _add(String source) async {
    final room = PhotoTools.maxPhotos - widget.photos.length;
    if (room <= 0) return;
    setState(() => loading = true);
    try {
      final data = await pickImages(context, source: source);
      final added = <EditorPhoto>[];
      for (final bytes in data.take(room)) {
        final prepared = await PhotoTools.prepare(bytes);
        if (prepared != null) added.add(EditorPhoto(prepared: prepared));
      }
      if (added.isNotEmpty) widget.onChanged([...widget.photos, ...added]);
    } catch (_) {
      if (mounted) showMessage(context, tr(context, '사진을 불러오지 못했습니다.'));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = widget.photos.length >= PhotoTools.maxPhotos;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(tr(context, '사진')),
      if (widget.photos.isNotEmpty)
        SizedBox(
          height: 92,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final photo in widget.photos)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stack(children: [
                    GestureDetector(
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PhotoViewer(photo: photo))),
                      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: photo.thumbnail()),
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr(context, '사진 삭제'),
                        icon: const Icon(Icons.cancel, color: Colors.white, shadows: [Shadow(blurRadius: 4)]),
                        onPressed: () => widget.onChanged([...widget.photos]..remove(photo)),
                      ),
                    ),
                    if (photo.isReceipt)
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                          child: Text(tr(context, '영수증'),
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ),
                  ]),
                ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (cameraAvailable)
            TextButton.icon(
                onPressed: full || loading ? null : () => _add('camera'), icon: const Icon(Icons.photo_camera_outlined), label: Text(tr(context, '촬영'))),
          TextButton.icon(
              onPressed: full || loading ? null : () => _add('photos'),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(tr(context, '사진 추가'))),
          TextButton.icon(
              onPressed: full || loading ? null : () => _add('files'), icon: const Icon(Icons.folder_outlined), label: Text(tr(context, '파일'))),
          if (loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
      ),
      SectionFooter(tr(context, '영수증, 음식 사진 등 최대 %lld장. 사진은 줄여서 저장합니다.', [PhotoTools.maxPhotos])),
    ]);
  }
}

/// 사진 크게 보기.
class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.photo});

  final EditorPhoto photo;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: InteractiveViewer(maxScale: 6, child: Center(child: photo.full())),
      );
}
