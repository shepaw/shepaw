import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/attachment_data.dart';
import 'package:shepaw/models/pending_attachment.dart';
import 'package:shepaw/models/store_attachment_ref.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/store_protocol.dart';

void main() {
  group('AttachmentData Tests', () {
    late AttachmentData imageAttachment;
    late AttachmentData fileAttachment;

    setUp(() {
      imageAttachment = AttachmentData(
        fileName: 'photo.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: 2 * 1024 * 1024, // 2 MB
        bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]), // JPEG header
        semanticType: 'image',
      );

      fileAttachment = AttachmentData(
        fileName: 'document.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 512,
        bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
        semanticType: 'document',
      );
    });

    test('should store fields correctly', () {
      expect(imageAttachment.fileName, 'photo.jpg');
      expect(imageAttachment.mimeType, 'image/jpeg');
      expect(imageAttachment.sizeBytes, 2 * 1024 * 1024);
      expect(imageAttachment.semanticType, 'image');
      expect(imageAttachment.extraMetadata, isNull);
    });

    test('isImage should return true for image semantic type', () {
      expect(imageAttachment.isImage, true);
      expect(fileAttachment.isImage, false);
    });

    test('base64Data should encode bytes correctly', () {
      final expected = base64Encode([0xFF, 0xD8, 0xFF, 0xE0]);
      expect(imageAttachment.base64Data, expected);
    });

    test('exceedsSizeLimit should check 20MB limit', () {
      expect(imageAttachment.exceedsSizeLimit, false);

      final largeAttachment = AttachmentData(
        fileName: 'big.bin',
        mimeType: 'application/octet-stream',
        sizeBytes: 21 * 1024 * 1024, // 21 MB
        bytes: Uint8List(0),
        semanticType: 'file',
      );
      expect(largeAttachment.exceedsSizeLimit, true);

      final exactLimit = AttachmentData(
        fileName: 'exact.bin',
        mimeType: 'application/octet-stream',
        sizeBytes: 20 * 1024 * 1024, // exactly 20 MB
        bytes: Uint8List(0),
        semanticType: 'file',
      );
      expect(exactLimit.exceedsSizeLimit, false);
    });

    group('textDescription', () {
      test('should format image description', () {
        expect(imageAttachment.textDescription, '[Image: photo.jpg (2.0 MB)]');
      });

      test('should format document description', () {
        expect(fileAttachment.textDescription, '[Document: document.pdf (512 B)]');
      });

      test('should format audio description', () {
        final audio = AttachmentData(
          fileName: 'voice.mp3',
          mimeType: 'audio/mp3',
          sizeBytes: 100 * 1024,
          bytes: Uint8List(0),
          semanticType: 'audio',
        );
        expect(audio.textDescription, '[Audio: voice.mp3 (100.0 KB)]');
      });

      test('should format video description', () {
        final video = AttachmentData(
          fileName: 'clip.mp4',
          mimeType: 'video/mp4',
          sizeBytes: 5 * 1024 * 1024,
          bytes: Uint8List(0),
          semanticType: 'video',
        );
        expect(video.textDescription, '[Video: clip.mp4 (5.0 MB)]');
      });

      test('should default to File for unknown semantic type', () {
        final unknown = AttachmentData(
          fileName: 'data.bin',
          mimeType: 'application/octet-stream',
          sizeBytes: 256,
          bytes: Uint8List(0),
          semanticType: 'unknown',
        );
        expect(unknown.textDescription, '[File: data.bin (256 B)]');
      });

      test('should include duration from extraMetadata', () {
        final audioWithDuration = AttachmentData(
          fileName: 'recording.m4a',
          mimeType: 'audio/m4a',
          sizeBytes: 50 * 1024,
          bytes: Uint8List(0),
          semanticType: 'audio',
          extraMetadata: {'duration_ms': 15000},
        );
        expect(audioWithDuration.textDescription,
            '[Audio: recording.m4a (50.0 KB, 15s)]');
      });

      test('should not include duration when zero', () {
        final audioNoDuration = AttachmentData(
          fileName: 'clip.mp3',
          mimeType: 'audio/mp3',
          sizeBytes: 1024,
          bytes: Uint8List(0),
          semanticType: 'audio',
          extraMetadata: {'duration_ms': 0},
        );
        expect(audioNoDuration.textDescription, '[Audio: clip.mp3 (1.0 KB)]');
      });

      test('should include pouch_uri markdown link without CLI lecture', () {
        final storeFile = AttachmentData(
          fileName: 'note.txt',
          mimeType: 'text/plain',
          sizeBytes: 12,
          bytes: Uint8List.fromList('hello'.codeUnits),
          semanticType: 'document',
          extraMetadata: {
            'pouch_uri':
                'pouch://files/docs/note.txt',
          },
        );
        final desc = storeFile.textDescription;
        expect(desc, contains('[Document: note.txt (12 B)]'));
        expect(
            desc,
            contains(
                '[note.txt](pouch://files/docs/note.txt)'));
        expect(desc, isNot(contains('shepaw pouch read')));
        expect(desc, isNot(contains('[implicit]')));
      });
    });

    group('toJson', () {
      test('should produce correct JSON', () {
        final json = imageAttachment.toJson();

        expect(json['file_name'], 'photo.jpg');
        expect(json['mime_type'], 'image/jpeg');
        expect(json['size'], 2 * 1024 * 1024);
        expect(json['data'], imageAttachment.base64Data);
        expect(json['type'], 'image');
        expect(json.containsKey('extra'), false);
      });

      test('should include extra metadata when present', () {
        final withExtra = AttachmentData(
          fileName: 'a.mp3',
          mimeType: 'audio/mp3',
          sizeBytes: 100,
          bytes: Uint8List(0),
          semanticType: 'audio',
          extraMetadata: {'duration_ms': 5000},
        );

        final json = withExtra.toJson();
        expect(json['extra'], {'duration_ms': 5000});
      });
    });

    group('fromJson / listFromJson', () {
      test('round-trips toJson → fromJson', () {
        final restored = AttachmentData.fromJson(imageAttachment.toJson());
        expect(restored.fileName, imageAttachment.fileName);
        expect(restored.mimeType, imageAttachment.mimeType);
        expect(restored.sizeBytes, imageAttachment.sizeBytes);
        expect(restored.semanticType, imageAttachment.semanticType);
        expect(restored.bytes, imageAttachment.bytes);
      });

      test('listFromJson returns null for empty / invalid', () {
        expect(AttachmentData.listFromJson(null), isNull);
        expect(AttachmentData.listFromJson([]), isNull);
        expect(AttachmentData.listFromJson('nope'), isNull);
      });

      test('listFromJson skips malformed entries', () {
        final list = AttachmentData.listFromJson([
          imageAttachment.toJson(),
          'bad',
          42,
        ]);
        expect(list, isNotNull);
        expect(list!.length, 1);
        expect(list.first.fileName, 'photo.jpg');
      });

      test('fromJson supports peer ref without data', () {
        final ref = AttachmentData.fromJson({
          'file_id': 'abc123',
          'file_name': 'photo.jpg',
          'mime_type': 'image/jpeg',
          'size': 100,
          'type': 'image',
        });
        expect(ref.fileId, 'abc123');
        expect(ref.hasBytes, false);
        expect(ref.sizeBytes, 100);
      });
    });

    test('isAudio and audioFormat derive from name / mime', () {
      final m4a = AttachmentData(
        fileName: 'voice.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 100,
        bytes: Uint8List.fromList([1, 2, 3]),
        semanticType: 'audio',
      );
      expect(m4a.isAudio, isTrue);
      expect(m4a.isImage, isFalse);
      expect(m4a.audioFormat, 'm4a');

      final mp3 = AttachmentData(
        fileName: 'clip.bin',
        mimeType: 'audio/mpeg',
        sizeBytes: 10,
        bytes: Uint8List(0),
        semanticType: 'audio',
      );
      expect(mp3.audioFormat, 'mp3');
    });

    group('toPeerRefJson', () {
      test('omits data payload', () {
        final ref = imageAttachment.toPeerRefJson('fid001');
        expect(ref['file_id'], 'fid001');
        expect(ref['file_name'], 'photo.jpg');
        expect(ref.containsKey('data'), false);
      });

      test('stripClientStoreUri drops local store keys', () {
        final att = AttachmentData(
          fileName: 'a.txt',
          mimeType: 'text/plain',
          sizeBytes: 1,
          bytes: Uint8List.fromList([1]),
          semanticType: 'file',
          extraMetadata: {
            'pouch_uri': 'pouch://runtime/dev1/a/ch/attachments/x',
            'pouch_uri_scoped': 'pouch://p1/agent:a1/files/attachments/x',
            'implicit_prompt': 'hint',
            'pouch_uris': ['pouch://runtime/dev1/a/ch/attachments/x'],
            'duration_ms': 12,
          },
        );
        final ref = att.toPeerRefJson('fid', stripClientStoreUri: true);
        final extra = ref['extra'] as Map<String, dynamic>;
        expect(extra.containsKey('pouch_uri'), isFalse);
        expect(extra.containsKey('pouch_uri_scoped'), isFalse);
        expect(extra.containsKey('implicit_prompt'), isFalse);
        expect(extra.containsKey('pouch_uris'), isFalse);
        expect(extra['duration_ms'], 12);
      });
    });

    group('peerRefListFromJson', () {
      test('keeps only entries with file_id', () {
        final refs = AttachmentData.peerRefListFromJson([
          {'file_id': 'a', 'file_name': 'x.jpg'},
          {'file_name': 'no-id'},
          'bad',
        ]);
        expect(refs, isNotNull);
        expect(refs!.length, 1);
        expect(refs.first['file_id'], 'a');
      });
    });

    group('size limits', () {
      test('exceedsSizeLimit checks 20MB', () {
        expect(imageAttachment.exceedsSizeLimit, false);
        final large = AttachmentData(
          fileName: 'big.bin',
          mimeType: 'application/octet-stream',
          sizeBytes: AttachmentData.maxSizeBytes + 1,
          bytes: Uint8List(0),
          semanticType: 'file',
        );
        expect(large.exceedsSizeLimit, true);
      });
    });
  });

  group('PendingAttachment Tests', () {
    group('inferType', () {
      test('should detect image types', () {
        final imageExtensions = [
          'photo.jpg', 'pic.jpeg', 'image.png',
          'anim.gif', 'bitmap.bmp', 'modern.webp',
        ];

        for (final path in imageExtensions) {
          expect(
            PendingAttachment.inferType(path),
            PendingAttachmentType.image,
            reason: 'Expected "$path" to be detected as image',
          );
        }
      });

      test('should detect image types case-insensitively', () {
        expect(PendingAttachment.inferType('photo.JPG'), PendingAttachmentType.image);
        expect(PendingAttachment.inferType('pic.PNG'), PendingAttachmentType.image);
      });

      test('should detect non-image types as file', () {
        final fileExtensions = [
          'doc.pdf', 'sheet.xlsx', 'code.dart',
          'archive.zip', 'video.mp4', 'audio.mp3',
          'data.json', 'readme.txt',
        ];

        for (final path in fileExtensions) {
          expect(
            PendingAttachment.inferType(path),
            PendingAttachmentType.file,
            reason: 'Expected "$path" to be detected as file',
          );
        }
      });
    });

    group('formatFileSize', () {
      test('should format bytes', () {
        expect(PendingAttachment.formatFileSize(0), '0 B');
        expect(PendingAttachment.formatFileSize(100), '100 B');
        expect(PendingAttachment.formatFileSize(1023), '1023 B');
      });

      test('should format kilobytes', () {
        expect(PendingAttachment.formatFileSize(1024), '1.0 KB');
        expect(PendingAttachment.formatFileSize(1536), '1.5 KB');
        expect(PendingAttachment.formatFileSize(10240), '10.0 KB');
      });

      test('should format megabytes', () {
        expect(PendingAttachment.formatFileSize(1024 * 1024), '1.0 MB');
        expect(PendingAttachment.formatFileSize(5 * 1024 * 1024), '5.0 MB');
      });

      test('should format gigabytes', () {
        expect(PendingAttachment.formatFileSize(1024 * 1024 * 1024), '1.0 GB');
        expect(PendingAttachment.formatFileSize(2 * 1024 * 1024 * 1024), '2.0 GB');
      });
    });

    group('PendingAttachmentType enum', () {
      test('should have image and file values', () {
        expect(PendingAttachmentType.values.length, 2);
        expect(PendingAttachmentType.values, contains(PendingAttachmentType.image));
        expect(PendingAttachmentType.values, contains(PendingAttachmentType.file));
      });
    });
  });

  group('StoreAttachmentRef 地址', () {
    const pouchId = 'a95b5782-4d50-45d2-83e1-8e40954d1239';
    const groupId = '0d576a96-ac07-4c9f-a2c5-7c37f8db4987';

    test('v2 引用仍生成两段式地址', () {
      const ref = StoreAttachmentRef(
        deviceId: 'dev',
        space: StoreSpace.files,
        path: 'docs/a.md',
        displayName: 'a.md',
        sizeBytes: 3,
      );

      expect(ref.isScoped, isFalse);
      expect(ref.storeUri, 'pouch://files/docs/a.md');
    });

    test('scoped 引用生成 v4 三段式地址，且不走本机解析', () async {
      final ref = StoreAttachmentRef.scoped(
        pouchId: pouchId,
        scope: PouchScope.group(groupId).id,
        path: 'shared/files/新建 文档.md',
        displayName: '新建 文档.md',
        sizeBytes: 22,
      );

      expect(ref.isScoped, isTrue);
      expect(
        ref.storeUri,
        startsWith('pouch://$pouchId/group:$groupId/shared/files/'),
      );
      expect(
        PouchV2Uri.tryParse(ref.storeUri)?.path,
        'shared/files/新建 文档.md',
      );
      expect(await ref.resolveLocalFile(), isNull);
    });
  });
}
