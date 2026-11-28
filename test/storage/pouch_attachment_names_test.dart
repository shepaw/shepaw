import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/pouch_attachment_names.dart';

void main() {
  final hash = 'a' * 64;

  test('主机附件引用里的 file_name 映射到 sha256', () {
    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      <String, dynamic>{
        'metadata': jsonEncode(<String, dynamic>{
          'attachments': <Map<String, dynamic>>[
            <String, dynamic>{
              'pouch_uri': 'pouch://p1/agent:a1:session:s1/attachments/$hash',
              'file_name': '季度报告.pdf',
              'type': 'file',
            },
          ],
        }),
      },
    ]);

    expect(names['agent:a1:session:s1']![hash], '季度报告.pdf');
  });

  test('本机乐观消息的顶层 pouch_uri + name 也能映射', () {
    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      <String, dynamic>{
        'metadata': <String, dynamic>{
          'pouch_uri': 'pouch://p1/group:g1:shared/chat/$hash',
          'name': '合影.jpg',
          'type': 'image',
        },
      },
    ]);

    expect(names['group:g1:shared']![hash], '合影.jpg');
  });

  test('source_url 里的袋子地址也能带回原名', () {
    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      <String, dynamic>{
        'metadata': <String, dynamic>{
          'source_url': 'pouch://p1/agent:a1:session:s1/attachments/$hash',
          'name': '语音.m4a',
        },
      },
    ]);

    expect(names['agent:a1:session:s1']![hash], '语音.m4a');
  });

  test('非 sha256 叶子、坏 JSON、缺名字都跳过', () {
    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      <String, dynamic>{
        'metadata': jsonEncode(<String, dynamic>{
          'attachments': <Map<String, dynamic>>[
            <String, dynamic>{
              'pouch_uri':
                  'pouch://p1/agent:a1:session:s1/attachments/photo.jpg',
              'file_name': 'photo.jpg',
            },
          ],
        }),
      },
      <String, dynamic>{'metadata': '{not json'},
      <String, dynamic>{
        'metadata': <String, dynamic>{
          'pouch_uri': 'pouch://p1/agent:a1:session:s1/attachments/$hash',
        },
      },
    ]);

    expect(names, isEmpty);
  });

  test('同一份文件被多条消息引用时保留先出现的名字', () {
    Map<String, dynamic> row(String name) => <String, dynamic>{
          'metadata': <String, dynamic>{
            'pouch_uri': 'pouch://p1/agent:a1:session:s1/attachments/$hash',
            'name': name,
          },
        };

    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      row('第一次的名字.png'),
      row('后来的名字.png'),
    ]);

    expect(names['agent:a1:session:s1']![hash], '第一次的名字.png');
  });

  test('同一个 hash 在不同 scope 下保留各自的文件名', () {
    Map<String, dynamic> row(String scope, String name) => <String, dynamic>{
          'metadata': <String, dynamic>{
            'pouch_uri': 'pouch://p1/$scope/attachments/$hash',
            'name': name,
          },
        };

    final names = pouchAttachmentNames(<Map<String, dynamic>>[
      row('group:g1:shared', '群 A.png'),
      row('group:g2:shared', '群 B.png'),
    ]);

    expect(names['group:g1:shared']![hash], '群 A.png');
    expect(names['group:g2:shared']![hash], '群 B.png');
  });
}
