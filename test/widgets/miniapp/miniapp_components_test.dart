import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';
import 'package:shepaw/widgets/miniapp/miniapp_renderer.dart';
import 'package:shepaw/widgets/miniapp/miniapp_theme.dart';

import 'miniapp_test_session.dart';

Future<MiniAppSession> _pump(
  WidgetTester tester,
  Object? tree, {
  Map<String, Object?> data = const <String, Object?>{},
  Map<String, MiniAppBinding> bindings = const <String, MiniAppBinding>{},
  List<String> allowedImageHosts = const <String>[],
  bool networkImagesAllowed = false,
}) async {
  final session = testSession(
    tree: tree,
    data: data,
    bindings: bindings,
    allowedImageHosts: allowedImageHosts,
    networkImagesAllowed: networkImagesAllowed,
  );
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: MiniAppRenderer(session: session)),
    ),
  );
  await tester.pump();
  return session;
}

void main() {
  testWidgets('view 渲染子节点', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'view',
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': 'view 内容'},
      ],
    });
    expect(find.text('view 内容'), findsOneWidget);
  });

  testWidgets('row 横向排列并应用 gap', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'row',
      'gap': 8,
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': '左'},
        <String, Object?>{'type': 'text', 'text': '右'},
      ],
    });
    final left = tester.getTopLeft(find.text('左'));
    final right = tester.getTopLeft(find.text('右'));
    expect(left.dy, right.dy);
    expect(right.dx - left.dx, greaterThan(0));
  });

  testWidgets('column 纵向排列并应用 gap', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'column',
      'gap': 6,
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': '上'},
        <String, Object?>{'type': 'text', 'text': '下'},
      ],
    });
    final top = tester.getTopLeft(find.text('上'));
    final bottom = tester.getTopLeft(find.text('下'));
    expect(top.dx, bottom.dx);
    expect(bottom.dy, greaterThan(top.dy));
  });

  testWidgets('text 应用字号 / 字重 / maxLines', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'text',
      'text': '标题',
      'size': 20,
      'weight': 700,
      'maxLines': 2,
    });
    final text = tester.widget<Text>(find.text('标题'));
    expect(text.style?.fontSize, 20);
    expect(text.style?.fontWeight, FontWeight.w700);
    expect(text.maxLines, 2);
  });

  testWidgets('image 渲染 Image 与 fit', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'image',
      'src': 'assets/test.png',
      'mode': 'contain',
      'radius': 8,
    });
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    expect(find.byType(ClipRRect), findsOneWidget);
  });

  testWidgets('网络图片未在 manifest 白名单时不发起网络加载', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'image',
      'src': 'https://evil.example/pixel.png',
      'radius': 8,
    });
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    expect(find.byType(ClipRRect), findsOneWidget);
  });

  testWidgets('网络图片即使命中 network.allow 也必须有 net.request 权限', (tester) async {
    await _pump(
      tester,
      <String, Object?>{
        'type': 'image',
        'src': 'https://images.example/pixel.png',
      },
      allowedImageHosts: const <String>['images.example'],
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets('IPv6、整数 IP 与本地域名即使白名单命中也不加载', (tester) async {
    for (final source in <String>[
      'https://[::1]/pixel.png',
      'https://2130706433/pixel.png',
      'https://printer.local/pixel.png',
      'https://foo.localhost/pixel.png',
    ]) {
      await _pump(
        tester,
        <String, Object?>{'type': 'image', 'src': source},
        allowedImageHosts: const <String>[
          '::1',
          '2130706433',
          'printer.local',
          'foo.localhost',
        ],
        networkImagesAllowed: true,
      );
      expect(find.byType(Image), findsNothing, reason: source);
    }
  });

  testWidgets('button 点击派发 onTap', (tester) async {
    final session = await _pump(
      tester,
      <String, Object?>{
        'type': 'button',
        'text': '点我',
        'variant': 'primary',
        'onTap': <String, Object?>{
          'setData': <String, Object?>{'count': slot('s1')},
        },
      },
      data: <String, Object?>{'count': 0},
      bindings: <String, MiniAppBinding>{
        's1': binding(MiniAppBindingKind.local, 'state.count + 1'),
      },
    );
    expect(session.state['count'], 0);
    await tester.tap(find.text('点我'));
    await tester.pump();
    expect(session.state['count'], 1);
  });

  testWidgets('input 保留受控值并派发 onInput', (tester) async {
    final session = await _pump(
      tester,
      <String, Object?>{
        'type': 'input',
        'value': slot('s1'),
        'placeholder': '要做什么？',
        'onInput': <String, Object?>{
          'setData': <String, Object?>{'draft': slot('s2')},
        },
      },
      data: <String, Object?>{'draft': ''},
      bindings: <String, MiniAppBinding>{
        's1': binding(MiniAppBindingKind.path, 'state.draft'),
        's2': binding(MiniAppBindingKind.local, 'event.text'),
      },
    );
    await tester.enterText(find.byType(TextField), '买牛奶');
    await tester.pump();
    expect(session.state['draft'], '买牛奶');
    expect(find.text('买牛奶'), findsOneWidget);
  });

  testWidgets('list 渲染 items / item / empty', (tester) async {
    final tree = <String, Object?>{
      'type': 'list',
      'items': slot('s1'),
      'item': <String, Object?>{
        'type': 'text',
        'key': slot('s2'),
        'text': slot('s3'),
      },
      'empty': <String, Object?>{'type': 'text', 'text': '空空如也'},
    };
    final bindings = <String, MiniAppBinding>{
      's1': binding(MiniAppBindingKind.path, 'state.todos'),
      's2': binding(MiniAppBindingKind.path, 'item.id'),
      's3': binding(MiniAppBindingKind.path, 'item.text'),
    };
    await _pump(
      tester,
      tree,
      data: <String, Object?>{
        'todos': <Object?>[
          <String, Object?>{'id': 't1', 'text': '买牛奶'},
          <String, Object?>{'id': 't2', 'text': '写周报'},
        ],
      },
      bindings: bindings,
    );
    expect(find.text('买牛奶'), findsOneWidget);
    expect(find.text('写周报'), findsOneWidget);
    expect(find.text('空空如也'), findsNothing);

    await _pump(
      tester,
      tree,
      data: <String, Object?>{'todos': <Object?>[]},
      bindings: bindings,
    );
    expect(find.text('空空如也'), findsOneWidget);
  });

  testWidgets('主机保留的 item.* 原始绑定由 App 逐项求值', (tester) async {
    await _pump(
      tester,
      <String, Object?>{
        'type': 'list',
        'items': r'${state.todos}',
        'item': <String, Object?>{
          'type': 'text',
          'key': r'${item.id}',
          'text': r'标题：${item.text}',
        },
      },
      data: <String, Object?>{
        'todos': <Object?>[
          <String, Object?>{'id': 't1', 'text': '买牛奶'},
          <String, Object?>{'id': 't2', 'text': '写周报'},
        ],
      },
    );
    expect(find.text('标题：买牛奶'), findsOneWidget);
    expect(find.text('标题：写周报'), findsOneWidget);
    expect(find.text(r'${item.text}'), findsNothing);
  });

  testWidgets('card 渲染 title / subtitle / children', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'card',
      'title': '卡片标题',
      'subtitle': '卡片副标题',
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': '卡片内容'},
      ],
    });
    expect(find.text('卡片标题'), findsOneWidget);
    expect(find.text('卡片副标题'), findsOneWidget);
    expect(find.text('卡片内容'), findsOneWidget);
  });

  testWidgets('scroll 支持 horizontal', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'scroll',
      'direction': 'horizontal',
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': '横向滚动'},
      ],
    });
    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect(scroll.scrollDirection, Axis.horizontal);
    expect(find.text('横向滚动'), findsOneWidget);
  });

  testWidgets('empty 渲染图标与文案', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'empty',
      'text': '还没有待办',
      'icon': 'inbox',
    });
    expect(find.text('还没有待办'), findsOneWidget);
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
  });

  testWidgets('loading 渲染进度与文案', (tester) async {
    await _pump(tester, <String, Object?>{'type': 'loading', 'text': '加载中'});
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('加载中'), findsOneWidget);
  });

  testWidgets('visible 绑定为 null 时隐藏节点', (tester) async {
    await _pump(
      tester,
      <String, Object?>{'type': 'text', 'text': '不该出现', 'visible': slot('s1')},
      bindings: <String, MiniAppBinding>{
        's1': binding(MiniAppBindingKind.path, 'state.missing'),
      },
    );
    expect(find.text('不该出现'), findsNothing);
  });

  testWidgets('card 的 onTap 只派发一次', (tester) async {
    final session = await _pump(
      tester,
      <String, Object?>{
        'type': 'card',
        'onTap': <String, Object?>{
          'setData': <String, Object?>{'count': slot('s1')},
        },
        'children': <Object?>[
          <String, Object?>{'type': 'text', 'text': '点我'},
        ],
      },
      data: <String, Object?>{'count': 0},
      bindings: <String, MiniAppBinding>{
        's1': binding(MiniAppBindingKind.local, 'state.count + 1'),
      },
    );
    await tester.tap(find.text('点我'));
    await tester.pump();
    expect(session.state['count'], 1);
  });

  testWidgets('disabled 节点不派发 onTap', (tester) async {
    final session = await _pump(
      tester,
      <String, Object?>{
        'type': 'card',
        'disabled': true,
        'onTap': <String, Object?>{
          'setData': <String, Object?>{'count': 1},
        },
        'children': <Object?>[
          <String, Object?>{'type': 'text', 'text': '禁用'},
        ],
      },
      data: <String, Object?>{'count': 0},
    );
    await tester.tap(find.text('禁用'));
    await tester.pump();
    expect(session.state['count'], 0);
  });

  testWidgets('非法样式与单元素间距不抛异常', (tester) async {
    await _pump(tester, <String, Object?>{
      'type': 'column',
      'padding': <Object?>[12],
      'style': <String, Object?>{'background': 'red'},
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': '稳定'},
      ],
    });
    expect(find.text('稳定'), findsOneWidget);
  });

  testWidgets('8 位十六进制按 CSS RRGGBBAA 解析', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Text(
            '颜色',
            style: TextStyle(color: miniAppColor(context, '#11223380')),
          ),
        ),
      ),
    );
    final color = tester.widget<Text>(find.text('颜色')).style!.color!;
    expect((color.a * 255).round(), 0x80);
    expect((color.r * 255).round(), 0x11);
    expect((color.g * 255).round(), 0x22);
    expect((color.b * 255).round(), 0x33);
  });
}
