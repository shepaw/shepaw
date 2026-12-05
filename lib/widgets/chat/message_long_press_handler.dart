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
/// 菜单在「气泡内轻点」/「气泡外按下」/ 系统返回 / 桌面 Esc 时收起并取消
/// 选区；列表滚动只收起浮层、保留选区（长气泡要交替滚动与拖手柄才能选中
/// 跨屏片段）。选区态下气泡外「轻点」、系统返回、Esc（仅本路由为 current
/// 时）与气泡滚出视口是最终收尾入口；按住拖动一律视为拖手柄 / 滑列表，
/// 不取消。这样即使气泡占满整屏，也总能一键取消菜单。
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

  /// 菜单动作取用的选区文字缓存，由 SelectionArea.onSelectionChanged 上报。
  SelectedContent? _selectedContent;
  bool _hasLiveSelection = false;

  /// 瞬时空选区上报后的宽限窗口：一个在途检查，滚动顺延它而不是叠加回调。
  bool _selectionGrace = false;
  bool _graceCheckPending = false;
  int _graceGeneration = 0;
  late final LongPressGestureRecognizer _longPressRecognizer;
  bool _textSelectionEnabled = false;
  bool _menuActive = false;
  MessageMenuHandle? _menuOverlay;

  /// 「选区态」= 滚动收了浮层，菜单已收但 SelectionArea / 选区仍在。
  /// 由已有状态派生，避免第四个布尔量在多个收起路径里手工同步。此态下全局
  /// pointer 路由 / Esc early handler / PopScope 依旧挂着，负责最终收尾；
  /// Esc 只在自己所在路由为 current 时才拦。没有这些入口，空闲气泡会一直
  /// 包着 SelectionArea，抢走聊天页抽屉的横滑手势。
  bool get _selectionOnly =>
      _textSelectionEnabled && !_menuActive && _menuOverlay == null;

  /// 长按尝试的代次。任何收起都作废在途的 postFrame 链，免得用户在
  /// _afterFrames 落地前按了返回，菜单又被显示回来。
  int _menuEpoch = 0;

  /// closeMenu 已开始收尾、onDismiss 还没到：这期间 didChangeDependencies
  /// 不能把 onWillClose 刚停掉的滚动监听又挂回去。
  bool _menuClosing = false;

  /// clearSelection 会回调 onSelectionChanged，避免收尾过程自我递归。
  bool _tearingDown = false;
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

  /// 「气泡内免关区」的边距。Material / Cupertino 的选区水滴手柄画在末行
  /// 文字下方，点击中心常落在气泡底边外 28–40px；菜单打开态下气泡外的
  /// PointerDown 会立刻收起，所以底部多留一截给「全选后直接拖底端手柄」。
  static const _guardMargin = 28.0;
  static const _guardBottomMargin = 48.0;

  ScrollPosition? _menuScrollPosition;
  double? _menuScrollOrigin;

  /// 滚动监听期间缓存视口，避免每个滚动通知都做一次 InheritedWidget 查找
  /// 和子树 render object 遍历。
  RenderBox? _menuViewportBox;

  /// 选区态的离屏判断已排进 postFrame，避免一次 fling 排进几十条回调。
  bool _visibilityCheckPending = false;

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
    // 会话切换 / 子树换到另一个 Scrollable 时重新挂监听，否则旧的
    // ScrollPosition 被 dispose 后再也不会触发离屏收尾。
    if (!_menuClosing &&
        (_menuActive || _selectionOnly) &&
        Scrollable.maybeOf(context)?.position != _menuScrollPosition) {
      _startScrollWatch();
    }
  }

  @override
  void didUpdateWidget(MessageLongPressHandler oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 流式 chunk 换了正文，旧的选区文字与范围不再可信。菜单开着时保留
    // 浮层（动作闭包本来就用 getMessage 取实时正文），只作废旧文字让动作
    // 回退整条；选区态没有可见菜单可依，下一帧完整收尾。
    if (oldWidget.message.content != widget.message.content &&
        _textSelectionEnabled) {
      _selectedContent = null;
      _hasLiveSelection = false;
      if (_selectionOnly) {
        final epoch = _menuEpoch;
        _afterFrames(1, () {
          // 若这段时间内用户已开始新的长按，交给新的代次，别吞掉这次操作。
          if (epoch == _menuEpoch) _dismissMenu(clearSelection: true);
        });
      }
    }
  }

  @override
  void deactivate() {
    // 气泡被 sliver 列表停用（滚出视口、换会话）时，全局 pointer 路由和
    // early key handler 是挂在单例上的，必须在这里清掉；重新 activate 时
    // 也不该带着旧的选区态复活。
    _menuEpoch++;
    // 作废所有在途 postFrame 链：deactivate 期间 State 仍 mounted，回调会照常
    // 跑，不能让它们带着旧代次/旧 pending 标记影响重新 activate 后的新状态。
    _graceGeneration++;
    _removeGlobalDismissRoute();
    _stopScrollWatch();
    _removeMenuOverlay();
    // Focus widget 被停用时会把 FocusNode reparent 到根，不清焦点的话它
    // 会继续占着 primaryFocus。选区本身随 Region 一起离树，不用再派
    // ClearSelectionEvent（deactivate 期间派发可能触发 build 断言）。
    _selectionFocusNode.unfocus();
    _menuActive = false;
    _textSelectionEnabled = false;
    _hasLiveSelection = false;
    _selectionGrace = false;
    _graceCheckPending = false;
    _visibilityCheckPending = false;
    // onWillClose → onDismiss 窗口内被停用并复活时，不清这个标记会让
    // 后续 didChangeDependencies 一直跳过 _startScrollWatch()。
    _menuClosing = false;
    _selectedContent = null;
    _menuPanelRect = null;
    _lastTriggerPosition = null;
    _pendingTapDown.clear();
    _pendingTapDrag.clear();
    super.deactivate();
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
    _menuOverlay?.remove();
    _menuOverlay = null;
  }

  /// 收浮层的唯一入口。
  ///
  /// clearSelection=false（列表滚动）只摘浮层，SelectionArea、焦点与选区
  /// 全部保留：长气泡靠「滚动把远端手柄带进视口 → 拖手柄收窄 → 再长按唤回
  /// 菜单」交替完成，若顺手 clearSelection，跨屏片段永远选不出来。滚动监听
  /// 也留着，气泡滚出可视区时负责收尾。
  /// clearSelection=true（气泡内轻点 / Esc / 系统返回 / 菜单动作执行完）
  /// 再拆选区、卸载 SelectionArea、摘掉全局 dismiss 路由。
  /// 滚动发生在「长按已挂 SelectionArea、但 selectAll 的 postFrame 链还没
  /// 落地」这两帧里时并没有选区可留，也按完整收尾处理，避免留下幽灵选区态。
  /// [removeOverlay] 为 false 时浮层已由 closeMenu 用同一个幂等句柄摘掉。
  void _dismissMenu({
    required bool clearSelection,
    bool removeOverlay = true,
  }) {
    if (!mounted) return;
    final clear = clearSelection ||
        !_hasLiveSelection ||
        _selectionAreaKey.currentState == null;
    _menuEpoch++;
    _graceGeneration++;
    _menuClosing = false;
    if (removeOverlay) {
      _removeMenuOverlay();
    } else {
      _menuOverlay = null;
    }
    _menuPanelRect = null;
    _lastTriggerPosition = null;
    _pendingTapDown.clear();
    _pendingTapDrag.clear();
    if (!clear) {
      // 代次已变，挂在旧代次上的空选区宽限回调不会再执行，这里主动清掉，
      // 免得 _selectionGrace 一直抑制「无选区则收尾」的兜底。
      _selectionGrace = false;
      // 此时必有可保留的选区，全局路由继续挂到最终收尾。
      if (_menuActive) setState(() => _menuActive = false);
      return;
    }

    _stopScrollWatch();
    _removeGlobalDismissRoute();
    if (_textSelectionEnabled) {
      _tearingDown = true;
      _selectionAreaKey.currentState?.selectableRegion.clearSelection();
      _selectionFocusNode.unfocus();
      _tearingDown = false;
    }
    _selectedContent = null;
    _hasLiveSelection = false;
    _selectionGrace = false;
    if (_menuActive || _textSelectionEnabled) {
      setState(() {
        _menuActive = false;
        _textSelectionEnabled = false;
      });
    }
  }

  /// closeMenu 的 onDismiss 回调：浮层已被菜单自己摘掉。[epoch] 标识是哪
  /// 一次长按创建的浮层，避免迟到的回调把新一代的菜单/选区一起拆掉。
  void _onMenuDismissed([int? epoch]) {
    // onDismiss 可能晚到：浮层已被滚动收起、用户又开始新的长按。此时只能
    // 补挂被 onWillClose 停掉的滚动监听，不能 bump 代次或拆当前状态。
    if (_menuOverlay == null || (epoch != null && epoch != _menuEpoch)) {
      _menuClosing = false;
      if (_selectionOnly) _startScrollWatch();
      return;
    }
    _dismissMenu(clearSelection: true, removeOverlay: false);
  }

  void _dismissActiveMenu() => _dismissMenu(clearSelection: true);

  /// 菜单动作即将关闭浮层：先停滚动监听，否则 afterClose 里引用回复 /
  /// 打开编辑器引发的同步滚动会在这段窗口里再次触发收浮层。迟到于新一代
  /// 菜单的回调不能停掉当前这一代的监听。
  void _onMenuWillClose([int? epoch]) {
    if (epoch == null || epoch == _menuEpoch) {
      _menuClosing = true;
      _stopScrollWatch();
    }
  }

  /// SelectionArea 上报选区（源头是 Region 的 getSelectedContent）。选区态下
  /// 用户轻点 / 系统清空选区时收尾，恢复空闲气泡不包 SelectionArea 的状态。
  void _onSelectionChanged(SelectedContent? content) {
    if (_tearingDown) return;
    _selectedContent = content;
    _hasLiveSelection = content?.plainText.isNotEmpty ?? false;
    if (!_selectionOnly) return;
    if (_hasLiveSelection) {
      _selectionGrace = false;
      return;
    }
    // 手柄拖到两端重合会瞬时上报空选区；给两帧宽限再复核，别在拖拽中途
    // 把 Region 和手柄一起卸掉。滚动会重排这个窗口，但不会取消收尾。
    _scheduleEmptySelectionTeardown();
  }

  void _scheduleEmptySelectionTeardown() {
    _selectionGrace = true;
    // 一次 fling 有几十条滚动通知：只顺延同一个在途检查的窗口，不叠加回调。
    _graceGeneration++;
    if (_graceCheckPending) return;
    _graceCheckPending = true;
    _runGraceCheck();
  }

  void _runGraceCheck() {
    final epoch = _menuEpoch;
    final generation = _graceGeneration;
    _afterFrames(2, () {
      if (!mounted || !_selectionOnly || !_selectionGrace) {
        _graceCheckPending = false;
        return;
      }
      if (epoch != _menuEpoch || generation != _graceGeneration) {
        // 代次变了或用户还在滚动：顺延检查，别在拖拽中途拆 Region。
        _runGraceCheck();
        return;
      }
      _graceCheckPending = false;
      if (_hasLiveSelection) {
        _selectionGrace = false;
        return;
      }
      _selectionGrace = false;
      _dismissMenu(clearSelection: true);
    });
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
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // Esc early handler 是 FocusManager 全局的：只有自己所在路由仍是
    // current 时才拦，免得聊天页被弹窗 / 预览页盖住后吃掉对方的 Esc
    //（菜单开着也一样）。
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return KeyEventResult.ignored;
    if (!_menuActive && !_textSelectionEnabled) {
      return KeyEventResult.ignored;
    }
    // 选区态若焦点已被输入框的斜杠 / 表情 / 提及面板拿走，Esc 该留给面板，
    // 别被这个看不见的选区抢先 handled 掉。
    if (!_menuActive && !_selectionFocusNode.hasFocus) {
      return KeyEventResult.ignored;
    }
    _dismissActiveMenu();
    return KeyEventResult.handled;
  }

  /// 菜单打开后监听所属消息列表的滚动；超过 6px 容差就只收起浮层。
  /// 容差是给挂载 SelectionArea / requestFocus 引起的微小布局抖动留的。
  void _startScrollWatch() {
    _stopScrollWatch();
    final scrollable = Scrollable.maybeOf(context);
    final position = scrollable?.position;
    if (position == null) return;
    _menuScrollPosition = position;
    _menuScrollOrigin = position.pixels;
    _menuViewportBox = scrollable!.context.findRenderObject() as RenderBox?;
    position.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    if (!mounted) return;
    final position = _menuScrollPosition;
    final origin = _menuScrollOrigin;
    if (position == null || origin == null) return;
    final delta = (position.pixels - origin).abs();
    if (!_menuActive) {
      // 每条通知都重新定基准，并用 _visibilityCheckPending 把一次 fling 的
      // 几十条通知合并成每帧一次几何判断（不按位移节流，免得小幅滚动把
      // 气泡推出视口却漏检）。判断必须放到 postFrame：滚动通知先于
      // relayout，此刻 _anchorRect 还是上一帧的旧位置。滚动通知本身已
      // 申请了帧，但如果监听者来自不再驱动布局的 ScrollPosition，仍要
      // 兜底申请一帧，否则 _visibilityCheckPending 会永久卡住。
      _menuScrollOrigin = position.pixels;
      // 滚动说明用户还在操作这条选区，重排「空选区两帧后收尾」的窗口，
      // 而不是取消它（真正清空的选区仍必须收尾）。
      if (_selectionGrace) _scheduleEmptySelectionTeardown();
      if (_visibilityCheckPending) return;
      _visibilityCheckPending = true;
      final epoch = _menuEpoch;
      _afterFrames(1, () {
        _visibilityCheckPending = false;
        if (!mounted || epoch != _menuEpoch || _menuActive) return;
        if (!_anchorIsVisible()) _dismissActiveMenu();
      });
      return;
    }
    if (delta <= 6.0) return;
    // 浮层已被别的路径摘掉时，这条滚动通知不该再走一遍收起。
    if (!(_menuOverlay?.mounted ?? false)) return;
    // 程序化跳底 / 流式 chunk 也会移动列表；锚点已经失效，浮层该收。
    // 但选区要留着，否则长气泡滚一次就再也选不到跨屏片段。
    _dismissMenu(clearSelection: false);
  }

  /// 气泡是否还和消息列表视口相交。选区态下用它决定何时彻底收尾；
  /// 拿不到锚点（气泡已离屏/停用）视为不可见，拿不到视口时保守返回 true。
  bool _anchorIsVisible() {
    final rect = _anchorRect();
    if (rect == null) return false;
    var viewport = _menuViewportBox;
    if (viewport == null || !viewport.attached) {
      viewport =
          Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
      _menuViewportBox = viewport;
    }
    if (viewport == null || !viewport.attached || !viewport.hasSize) {
      return true;
    }
    return rect.overlaps(viewport.localToGlobal(Offset.zero) & viewport.size);
  }

  void _stopScrollWatch() {
    _menuScrollPosition?.removeListener(_onScrollChanged);
    _menuScrollPosition = null;
    _menuScrollOrigin = null;
    _menuViewportBox = null;
    _visibilityCheckPending = false;
  }

  void _forgetTap(int pointer) {
    _pendingTapDown.remove(pointer);
    _pendingTapDrag.remove(pointer);
  }

  void _recordTapDown(PointerDownEvent event) {
    _pendingTapDown[event.pointer] = event.position;
    _pendingTapDrag[event.pointer] = 0;
  }

  void _handleGlobalPointer(PointerEvent event) {
    // 选区态（滚动收了浮层）也要继续接 pointer：气泡外按下是最后的收尾
    // 入口，否则 SelectionArea 会永久挂在空闲气泡上。
    if (!_menuActive && !_textSelectionEnabled) return;

    // 触发长按/右键的那根手指的 down 发生在浮层挂载之前，全局路由没收到，
    // 因此它没有 pending 记录；它随后的 move/up 天然不会触发收起，不需要
    // 200ms 墙钟宽限期，也不需要额外的 pointer-id 黑名单（Android 会复用
    // pointer id，黑名单反而可能吞掉下一次真正的轻点）。
    // Panel bounds are reported post-frame. If they are not ready yet, do not
    // treat the tap as "outside" — otherwise the Copy button is dismissed on
    // PointerDown before GestureDetector.onTap can run.
    // 只有菜单还开着才用面板边界：已摘浮层的 pending _reportBounds 会回传
    // 旧矩形，选区态下它会把「气泡外按下」误判成菜单内点击而漏掉收尾。
    final panelRect = _menuActive ? _menuPanelRect : null;
    if (_menuActive && panelRect == null) return;

    if (event is PointerDownEvent) {
      final onMenu =
          panelRect != null && panelRect.inflate(12).contains(event.position);
      final onMessage =
          _dismissGuardRect()?.contains(event.position) ?? false;
      _forgetTap(event.pointer);
      if (onMenu) return; // 交给菜单自己的按钮处理
      if (!onMessage) {
        if (_menuActive) {
          _dismissActiveMenu(); // 菜单开着：气泡外按下保持原有的立即关闭
          return;
        }
        // 选区态下气泡外按下按位移分账：纯轻点是取消，按住拖动是滑动列表
        // 去够远端手柄，不能拆选区。系统选区的 TapRegion 在部分场景下不
        // 上报清空，所以这条显式取消路径不能省。
        _recordTapDown(event);
        return;
      }
      // 选区态下气泡内也按位移分账：轻点取消，拖手柄 / 双击选词交给
      // SelectionArea；记录位移还能让「其它手指在拖」的保护生效。
      // 气泡内：先记下，抬起时再按位移区分轻点与拖动选区手柄。
      _recordTapDown(event);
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
        _dismissActiveMenu(); // 纯轻点（气泡内或气泡外）：取消菜单与选区
      }
      return;
    }
    if (event is PointerCancelEvent) {
      _forgetTap(event.pointer);
    }
  }

  /// 气泡矩形 + 手柄保护区：左右 / 顶部维持 28，底部放宽到 48（见
  /// [_guardBottomMargin]）。只用于「菜单打开时气泡外按下立即收起」的判定，
  /// 选区态的轻点/拖拽分账仍照常走 pendingTap 记录。
  Rect? _dismissGuardRect() {
    final rect = _anchorRect();
    if (rect == null) return null;
    return Rect.fromLTRB(
      rect.left - _guardMargin,
      rect.top - _guardMargin,
      rect.right + _guardMargin,
      rect.bottom + _guardBottomMargin,
    );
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
    // addPostFrameCallback 不申请帧，而这里会被链式调用（_onLongPress →
    // _showMenu → _selectAllText、以及 _showMenu 的锚点重试）。若调用点恰好
    // 没有脏帧，回调会永远挂着：再长按唤不回菜单、首次长按也不会全选。
    SchedulerBinding.instance.scheduleFrame();
  }

  void _showMenu({int retries = 3, required int epoch}) {
    if (!mounted || epoch != _menuEpoch || (_menuOverlay?.mounted ?? false)) {
      return;
    }

    final rect = _anchorRect();
    if (rect == null) {
      if (retries > 0) {
        _afterFrames(1, () => _showMenu(retries: retries - 1, epoch: epoch));
      } else if (epoch == _menuEpoch) {
        // 锚点始终拿不到（离屏 / Offstage / 零尺寸）：没有菜单，就不能把
        // SelectionArea 和 PopScope 拦截留在一个无出口的状态里。
        _dismissMenu(clearSelection: true);
      }
      return;
    }

    // 守卫已保证没有在用的浮层，只需丢掉旧面板矩形。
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
      onDismiss: () => _onMenuDismissed(epoch),
      onWillClose: () => _onMenuWillClose(epoch),
      onPanelBoundsChanged: (panelRect) {
        // 浮层已摘或已换代时忽略 pending 的 _reportBounds，免得旧矩形把
        // 下一次「菜单外按下」误判成菜单内点击。
        if (!mounted || _menuOverlay == null || epoch != _menuEpoch) return;
        _menuPanelRect = panelRect;
      },
      // Region 已卸载时不再拿缓存的选区文字当结果，回退整条消息。
      getSelectedContent: () =>
          _selectionAreaKey.currentState == null ? null : _selectedContent,
      onConvertToJadeSlip:
          widget.onConvertToJadeSlip ?? _openQuickCreateFromMessage,
      getMessage: () => widget.message,
    );
    _installGlobalDismissRoute();
    // 触发长按的手指（选区态下它的 down 会被全局路由记成待定轻点）
    // 不该在抬起时把刚显示的菜单关掉。
    _pendingTapDown.clear();
    _pendingTapDrag.clear();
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
    final epoch = ++_menuEpoch;
    // 新的长按尝试作废上一段空选区宽限，别让 _selectionGrace 一直挂住。
    _selectionGrace = false;

    if (widget.hasSelectableText) {
      // 滚动只收浮层后选区仍在，再长按是「唤回菜单」；此时不能 selectAll，
      // 否则刚收窄的片段又被整条覆盖。选区已被系统清空时仍全选给出反馈。
      // _selectedContent 与 _hasLiveSelection 都由 SelectionArea 上报驱动；
      // SDK 没有公开可读的实时选区，这里要求 Region 仍在树上且缓存文字
      // 未被流式 chunk 置空，才敢跳过 selectAll。
      final keepSelection = _selectionOnly &&
          _selectionAreaKey.currentState != null &&
          _hasLiveSelection &&
          (_selectedContent?.plainText.isNotEmpty ?? false);
      if (!_textSelectionEnabled) {
        setState(() => _textSelectionEnabled = true);
      }
      // Show menu first so the first long-press always gets feedback.
      _afterFrames(1, () {
        if (!mounted || epoch != _menuEpoch) return;
        _showMenu(epoch: epoch);
        if (!keepSelection) {
          _afterFrames(2, () {
            if (epoch == _menuEpoch) _selectAllText();
          });
        }
      });
    } else {
      _showMenu(epoch: epoch);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTint = Theme.of(context).colorScheme.primary.withValues(
          alpha: 0.14,
        );

    return PopScope<Object?>(
      // 菜单或选区态下按一次系统返回先收起，再按才退出聊天页；二者都没有
      // 时 canPop: true，零副作用。
      canPop: !_menuActive && !_textSelectionEnabled,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && (_menuActive || _textSelectionEnabled)) {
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
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                LongPressGestureRecognizer>(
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
                onSelectionChanged: _onSelectionChanged,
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
