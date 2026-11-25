import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/pending_attachment.dart';
import 'package:shepaw/widgets/chat/chat_input_area.dart';

PendingAttachment _item({
  required String id,
  required PendingAttachmentType type,
  String? name,
}) {
  final fileName =
      name ?? (type == PendingAttachmentType.image ? '$id.png' : '$id.txt');
  return PendingAttachment(
    id: id,
    file: File(fileName),
    fileName: fileName,
    fileSize: 1,
    type: type,
  );
}

void main() {
  test('pending image gallery skips non-images and uses the tapped index', () {
    final attachments = [
      _item(id: 'doc', type: PendingAttachmentType.file),
      _item(id: 'a', type: PendingAttachmentType.image, name: 'a.png'),
      _item(id: 'b', type: PendingAttachmentType.file, name: 'b.pdf'),
      _item(id: 'c', type: PendingAttachmentType.image, name: 'c.jpg'),
    ];

    final first = pendingImageGallery(attachments, 'a');
    final second = pendingImageGallery(attachments, 'c');

    expect(first?.index, 0);
    expect(first?.images.map((item) => item.title), ['a.png', 'c.jpg']);
    expect(second?.index, 1);
    expect(second?.images.map((item) => item.title), ['a.png', 'c.jpg']);
  });

  test('pending image gallery returns null when the tap is not an image', () {
    final attachments = [
      _item(id: 'doc', type: PendingAttachmentType.file),
      _item(id: 'a', type: PendingAttachmentType.image),
    ];

    expect(pendingImageGallery(attachments, 'doc'), isNull);
    expect(pendingImageGallery(attachments, 'missing'), isNull);
    expect(pendingImageGallery(<PendingAttachment>[], 'a'), isNull);
  });
}
