import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../models/message.dart';
import '../jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import '../jade_slip_quick_create/quick_create_actions.dart';
import 'message_context_menu.dart';

/// Handles long-press on a message: disables system text actions, shows a
/// WeChat-style floating menu, and enables full-text selection with handles.
///
/// 菜单只在「气泡内轻点」/「气泡外按下」/ 列表滚动 / 系统返回 / 桌面 Esc
/// 时收起；在气泡内按住拖动是调整选区手柄，不关闭菜单。这样即使气泡占满
/// 整屏，也总能一键取消菜单。
class MessageLongPressHandler extends StatefulWidget {
  final Message message;
  final bool isGroupMode;
  final String? channelId;
  final bool hasSelectableText;
  final Widget Function({
    required bool textSelectionEnabled,
    required bool menuActive,
    required GlobalKey<SelectionAreaState> selectionAreaKey,
    required FocusNode selectionFocusNode,
    required ValueChanged<SelectedContent?> onSelectionChanged,
  }) builder;
  final void Function(String? selectedText) onReply;
  final VoidCallback? onViewTrace;
  final void Function(String content)? onDistillInstruction;

  /// 测试注入：不打开默认的一话新建弹层，只把提取出的种子交回。
  final JadeSlipConvertRequest? onConvertToJadeSlip;

  const MessageLongPressHandler({
    super.key,
    required this.message,
    required this.isGroupMode,
    this.channelId,
    required this.hasSelectableText,
    required this.builder,
    required this.onReply,
    this.onViewTrace,
    this.onDistillInstruction,
    this.onConvertToJadeSlip,
  });

  @override
  State<MessageLongPressHandler> createState() =>
      _MessageLongPressHandlerState();
}

class _MessageLongPressHandlerState extends State<MessageLongPressHandler> {
  final _anchorKey = GlobalKey();
  final _selectionAreaKey = GlobalKey<SelectionAreaState>();
  final _selectionFocusNode = FocusNode();
  SelectedContent? _selectedContent;
  late final LongPressGestureRecognizer _longPressRecognizer;
  bool _textSelectionEnabled = false;
  bool _menuActive = false;
  OverlayEntry? _menuOverlay;
  Rect? _menuPanelRect;
  PointerRoute? _globalDismissRoute;

  /// 触发长按 / 右键的触点：超大气泡用它就近锚定菜单。
  Offset? _lastTriggerPosition;

  /// 气泡内「待定轻点」按 pointer 分账：多点触控时第二根手指不会顶掉
  /// 第一根正在拖的选区手柄；每根手指单独记录按下点与最大位移。
  final Map<int, Offset> _pendingTapDown = <int, Offset>{};
  final Map<int, double> _pendingTapDrag = <int, double>{};

  /// 判定「轻点」允许的抖动上限。选区手柄微调常常只有 5–15px，若沿用
  /// kTouchSlop(18) 会把微调误判成轻点、把选区一起清掉。
  static const _tapSlop = 6.0;

  ScrollPosition? _menuScrollPosition;
  double? _menuScrollOrigin;

  /// 菜单打开期间用 FocusManager 的 early key handler 拦 Esc。返回
  /// KeyEventResult.handled 会让 FocusManager 跳过整条焦点树，避免同一次
  /// Esc 顺带关掉输入框的 / 面板、表情面板或页面级 Shortcuts。
  /// 用同一个函数对象注册/反注册，避免 tear-off 比较带来的隐患。
  late final KeyEventResult Function(KeyEvent) _keyEventHandler =
      _handleKeyEvent;

  @override
  void initState() {
    super.initState();
    _longPressRecognizer = LongPressGestureRecognizer(
      duration: const Duration(milliseconds: 400),
      supportedDevices: const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
      },
    )..onLongPressStart = _onLongPressStart;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _longPressRecognizer.gestureSettings =
        MediaQuery.gestureSettingsOf(context);
  }

  @override
  void dispose() {
    _removeGlobalDismissRoute();
    _stopScrollWatch();
    _removeMenuOverlay();
    _longPressRecognizer.dispose();
    _selectionFocusNode.dispose();
    super.dispose();
  }

  void _removeMenuOverlay() {
    if (_menuOverlay?.mounted ?? false) {
      _menuOverlay!.remove();
    }
    _menuOverlay = null;
  }

  void _onMenuDismissed() {
    if (!mounted) return;
    _removeGlobalDismissRoute();
    _stopScrollWatch();
    _menuOverlay = null;
    _menuPanelRect = null;
    _lastTriggerPosition = null;
    _pendingTapDown.clear();
    _pendingTapDrag.clear();
    if (!_menuActive && !_textSelectionEnabled) return;

    if (_textSelectionEnabled) {
      _selectionAreaKey.currentState?.selectableRegion.clearSelection();
      _selectionFocusNode.unfocus();
    }
    _selectedContent = null;
    setState(() {
      _menuActive = false;
      _textSelectionEnabled = false;
    });
  }

  void _dismissActiveMenu() {
    if (_menuOverlay?.mounted ?? false) {
      _menuOverlay!.remove();
    }
    _onMenuDismissed();
  }

  void _installGlobalDismissRoute() {
    _removeGlobalDismissRoute();
    _globalDismissRoute = _handleGlobalPointer;
    WidgetsBinding.instance.pointerRouter.addGlobalRoute(_globalDismissRoute!);
    FocusManager.instance.addEarlyKeyEventHandler(_keyEventHandler);
  }

  void _removeGlobalDismissRoute() {
    if (_globalDismissRoute != null) {
      WidgetsBinding.instance.pointerRouter
          .removeGlobalRoute(_globalDismissRoute!);
      _globalDismissRoute = null;
    }
    FocusManager.instance.removeEarlyKeyEventHandler(_keyEventHandler);
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (!_menuActive) return KeyEventResult.ignored;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _dismissActiveMenu();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 菜单打开后监听所属消息列表的滚动；超过 6px 容差就收起。
  /// 容差是给挂载 SelectionArea / requestFocus 引起的微小布局抖动留的。
  void _startScrollWatch() {
    _stopScrollWatch();
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null) return;
    _menuScrollPosition = position;
    _menuScrollOrigin = position.pixels;
    position.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    if (!mounted) return;
    final position = _menuScrollPosition;
    final origin = _menuScrollOrigin;
    if (position == null || origin == null) return;
    if ((position.pixels - origin).abs() > 6.0) {
      // 程序化跳底 / 流式 chunk 也会移动列表；锚点已经失效，收起是对的。
      _dismissActiveMenu();
    }
  }

  void _stopScrollWatch() {
    _menuScrollPosition?.removeListener(_onScrollChanged);
    _menuScrollPosition = null;
    _menuScrollOrigin = null;
  }

  void _forgetTap(int pointer) {
    _pendingTapDown.remove(pointer);
    _pendingTapDrag.remove(pointer);
  }

  void _handleGlobalPointer(PointerEvent event) {
    if (!(_menuOverlay?.mounted ?? false)) return;

    // 触发长按/右键的那根手指的 down 发生在浮层挂载之前，全局路由没收到，
    // 因此它没有 pending 记录；它随后的 move/up 天然不会触发收起，不需要
    // 200ms 墙钟宽限期，也不需要额外的 pointer-id 黑名单（Android 会复用
    // pointer id，黑名单反而可能吞掉下一次真正的轻点）。
    // Panel bounds are reported post-frame. If they are not ready yet, do not
    // treat the tap as "outside" — otherwise the Copy button is dismissed on
    // PointerDown before GestureDetector.onTap can run.
    final panelRect = _menuPanelRect;
    if (panelRect == null) return;

    if (event is PointerDownEvent) {
      final onMenu = panelRect.inflate(12).contains(event.position);
      final onMessage =
          _anchorRect()?.inflate(28).contains(event.position) ?? false;
      _forgetTap(event.pointer);
      if (onMenu) return; // 交给菜单自己的按钮处理
      if (!onMessage) {
        _dismissActiveMenu(); // 气泡外：保持原有的立即关闭
        return;
      }
      // 气泡内：先记下，抬起时再按位移区分轻点与拖动选区手柄。
      _pendingTapDown[event.pointer] = event.position;
      _pendingTapDrag[event.pointer] = 0;
      return;
    }

    final down = _pendingTapDown[event.pointer];
    if (down == null) return;
    if (event is PointerMoveEvent) {
      // 记录整段手势的最大位移，避免「拖出去又拖回来」被当成轻点。
      final distance = (event.position - down).distance;
      _pendingTapDrag[event.pointer] =
          math.max(_pendingTapDrag[event.pointer] ?? 0, distance);
      return;
    }
    if (event is PointerUpEvent) {
      final dragged = _pendingTapDrag[event.pointer] ?? 0;
      _forgetTap(event.pointer);
      // 其它手指还在拖选区手柄时，不因这根手指的抬起把菜单和选区一起收掉。
      final othersDragging =
          _pendingTapDrag.values.any((distance) => distance > _tapSlop);
      if (dragged <= _tapSlop && !othersDragging) {
        _dismissActiveMenu(); // 纯轻点气泡：无论气泡多大都能取消
      }
      return;
    }
    if (event is PointerCancelEvent) {
      _forgetTap(event.pointer);
    }
  }

  Rect? _anchorRect() {
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final offset = box.localToGlobal(Offset.zero);
    return offset & box.size;
  }

  void _selectAllText() {
    final region = _selectionAreaKey.currentState?.selectableRegion;
    if (region == null) return;
    region.selectAll(SelectionChangedCause.longPress);
    _selectionFocusNode.requestFocus();
  }

  void _afterFrames(int count, VoidCallback action) {
    if (count <= 0) {
      action();
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _afterFrames(count - 1, action);
    });
  }

  void _showMenu({int retries = 3}) {
    if (!mounted || (_menuOverlay?.mounted ?? false)) return;

    final rect = _anchorRect();
    if (rect == null) {
      if (retries > 0) {
        _afterFrames(1, () => _showMenu(retries: retries - 1));
      }
      return;
    }

    _removeMenuOverlay();
    _menuPanelRect = null;
    _menuOverlay = showMessageContextMenu(
      context,
      message: widget.message,
      anchorRect: rect,
      anchorTapPosition: _lastTriggerPosition,
      isGroupMode: widget.isGroupMode,
      channelId: widget.channelId,
      onReply: widget.onReply,
      onViewTrace: widget.onViewTrace,
      onDistillInstruction: widget.onDistillInstruction == null
          ? null
          : (text) => widget.onDistillInstruction!(text),
      onDismiss: _onMenuDismissed,
      onPanelBoundsChanged: (panelRect) {
        _menuPanelRect = panelRect;
      },
      getSelectedContent: () => _selectedContent,
      onConvertToJadeSlip:
          widget.onConvertToJadeSlip ?? _openQuickCreateFromMessage,
      getMessage: () => widget.message,
    );
    _installGlobalDismissRoute();
    _startScrollWatch();
    if (!_menuActive) {
      setState(() => _menuActive = true);
    }
  }

  void _openQuickCreateFromMessage(JadeSlipQuickCreateSeed seed) {
    if (!mounted) return;
    unawaited(showJadeSlipQuickCreate(context, seed: seed));
  }

  void _onLongPressStart(LongPressStartDetails details) =>
      _onLongPress(details.globalPosition);

  void _onLongPress(Offset? triggerPosition) {
    if (_menuOverlay?.mounted ?? false) return;
    HapticFeedback.mediumImpact();
    _lastTriggerPosition = triggerPosition;

    if (widget.hasSelectableText) {
      if (!_textSelectionEnabled) {
        setState(() => _textSelectionEnabled = true);
      }
      // Show menu first so the first long-press always gets feedback.
      _afterFrames(1, () {
        if (!mounted) return;
        _showMenu();
        _afterFrames(2, _selectAllText);
      });
    } else {
      _showMenu();
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTint = Theme.of(context).colorScheme.primary.withValues(
          alpha: 0.14,
        );

    return PopScope<Object?>(
      // 菜单打开时按一次系统返回先收起菜单，再按才退出聊天页；菜单没开时
      // canPop: true，零副作用。
      canPop: !_menuActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _menuActive) {
          _dismissActiveMenu();
        }
      },
      child: Listener(
        key: _anchorKey,
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              (event.buttons & kSecondaryMouseButton) != 0) {
            _onLongPress(event.position);
          }
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.deferToChild,
          gestures: <Type, GestureRecognizerFactory>{
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => _longPressRecognizer,
              (_) {},
            ),
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              widget.builder(
                textSelectionEnabled: _textSelectionEnabled,
                menuActive: _menuActive,
                selectionAreaKey: _selectionAreaKey,
                selectionFocusNode: _selectionFocusNode,
                onSelectionChanged: (content) => _selectedContent = content,
              ),
              if (_menuActive)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: selectedTint,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
