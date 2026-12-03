/// P2-E1-5：把主机 `get` 的 `audit_before` 游标接到审计视图。
///
/// 主机是唯一分页权威（`install.rs::get` → `list_audit_paged`）：本页只把
/// 回包里更早的 `app_audit` 行追加进视图，不新增 management op、不自己造帧、
/// 不在 App 侧重算游标。每个应用各持一份游标，避免「全部应用」合并视图里
/// 拿 A 应用的时间线去翻 B 应用的页。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import 'miniapp_audit_view.dart';

/// 「我的应用」页推入的审计路由。`details` 是打开时 `get` 的回包，
/// 一应用一份；[MiniAppAuditView] 本身仍然只负责展示与回调。
class MiniAppAuditPage extends StatefulWidget {
  const MiniAppAuditPage({
    super.key,
    required this.service,
    required this.details,
    this.title,
    this.pageSize = 50,
  });

  final MiniAppInstallService service;
  final List<MiniAppInstalledApp> details;
  final String? title;
  final int pageSize;

  @override
  State<MiniAppAuditPage> createState() => _MiniAppAuditPageState();
}

class _MiniAppAuditPageState extends State<MiniAppAuditPage> {
  late List<Map<String, Object?>> _rows;
  late bool _hasMore;
  late int? _total;
  late int? _before;
  final Map<String, int?> _cursors = <String, int?>{};

  @override
  void initState() {
    super.initState();
    _rows = <Map<String, Object?>>[
      for (final detail in widget.details) ...detail.audit,
    ];
    for (final detail in widget.details) {
      _cursors[detail.appId] = detail.auditBefore;
    }
    // 只认主机 `audit_has_more`：audit_total 是跨全部页的总数，拿它和
    // 「这一页的行数」比会永远判定还有更多，按钮就永远翻不到底。
    _hasMore = widget.details.any((detail) => detail.auditHasMore);
    // 总数只作展示：一旦置 null，视图的 hasMore 就完全由 _hasMore 决定，
    // 不会出现「提示还有更多、却没有按钮可点」的死提示。
    _total = _hasMore && widget.details.length == 1
        ? widget.details.first.auditTotal
        : null;
    _before = widget.details.length == 1 ? widget.details.first.auditBefore : null;
  }

  /// 分页权威在主机：`list_audit_paged` 的 `has_more` 是「过滤后还剩多少行」，
  /// 与 `audit_total`（全量行数）不是一回事。
  static bool _detailHasMore(MiniAppInstalledApp detail) => detail.auditHasMore;

  /// [requestedBefore] 是视图从当前行算出的兜底游标；单应用时直接用它，
  /// 多应用时只认每个应用自己的游标，绝不拿合并视图的最小时间戳去翻页。
  Future<void> _loadMore(int requestedBefore) async {
    final single = widget.details.length == 1;
    final requests = <Future<MiniAppInstalledApp>>[];
    for (final detail in widget.details) {
      final cursor = _cursors[detail.appId] ?? (single ? requestedBefore : null);
      if (cursor == null) continue;
      requests.add(widget.service.detail(
        detail.appId,
        auditBefore: cursor,
        auditLimit: widget.pageSize,
      ));
    }
    if (requests.isEmpty) {
      if (mounted) {
        setState(() {
          _hasMore = false;
          _total = null;
        });
      }
      return;
    }
    // 全部成功才改状态：任一台失败让视图的 SnackBar 报错，不留下半页数据。
    final pages = await Future.wait(requests);
    final seen = <String>{
      for (final row in _rows)
        if (row['id'] is String && (row['id']! as String).isNotEmpty)
          row['id']! as String,
    };
    final added = <Map<String, Object?>>[];
    var stillMore = false;
    var progressed = false;
    for (final page in pages) {
      final key = page.appId;
      final previousCursor = _cursors[key];
      stillMore = stillMore || _detailHasMore(page);
      if (page.auditBefore != previousCursor) progressed = true;
      var pageRows = 0;
      for (final row in page.audit) {
        final id = row['id'];
        if (id is String && id.isNotEmpty && !seen.add(id)) continue;
        added.add(row);
        pageRows++;
      }
      if (pageRows > 0) progressed = true;
      _cursors[key] = page.auditBefore;
      if (single) _before = page.auditBefore;
    }
    // 游标没前进且没有新行时收口，避免按钮一直点却永远翻不动。
    final more = progressed && stillMore && added.isNotEmpty;
    if (!mounted) return;
    setState(() {
      // 追加而非替换：新页严格早于游标，视图自己会按时间倒序重排。
      _rows = <Map<String, Object?>>[..._rows, ...added];
      _hasMore = more;
      _total = more && single ? pages.first.auditTotal : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.details.first.withAuditPage(
      rows: _rows,
      hasMore: _hasMore,
      total: _total,
      before: _before,
    );
    return MiniAppAuditView(
      app: primary,
      entries: _rows,
      title: widget.title,
      onLoadMore: _hasMore ? _loadMore : null,
    );
  }
}
