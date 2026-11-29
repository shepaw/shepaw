/// Pouch v4 通用两层 Scope 模型（对应 Rust `crates/pouch/src/v4/scope.rs`）。
///
/// 内核不再硬编码 17 种业务 `ScopeKind` 枚举，而是采用 **4 种安全隔离原语
/// [PouchIsolation] + 开放 [domain] 标签 + 深度 <= 2**：
/// - 裸根：`system`（`PouchIsolation.system`）、`files`（`PouchIsolation.shared`）
/// - 一级根：`<domain>:<id>`（`domain` = `^[a-z][a-z0-9_]{0,23}$`，`id` = `^[A-Za-z0-9_.-]{1,128}$`；
///   `domain == 'app'` 时校验反向域名形态，隔离级为 `PouchIsolation.sandbox`）
/// - 二级子 Scope：`<root_domain>:<root_id>:<sub_domain>:<sub_id>`（最多 4 段，总长 `<= 192` 字节，
///   自动推导 `parentId = '<root_domain>:<root_id>'`）
///
/// 第一方系统应用收口（ADR-3）：
/// - 玉简：[PouchScope.slipApp] (`app:com.shepaw.slip`)
/// - 指令：[PouchScope.instructionApp] (`app:com.shepaw.instruction`)
/// - 技能：[PouchScope.skillApp] (`app:com.shepaw.skill`)
/// - 流程模板：[PouchScope.flowApp] (`app:com.shepaw.flow`)
library;

/// Scope ID 总长度上限（字节）。
const int maxPouchScopeIdBytes = 192;

/// 单个 domain 名称长度上限（字节）。
const int maxPouchDomainBytes = 24;

/// 单个 id 段长度上限（字节）。
const int maxPouchIdBytes = 128;

/// 应用 id 长度上限（字节）。
const int maxAppIdLength = 128;

final RegExp _domainPattern = RegExp(r'^[a-z][a-z0-9_]{0,23}$');
final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_.-]{1,128}$');
final RegExp _appIdPattern =
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*(\.[A-Za-z0-9][A-Za-z0-9_-]*)+$');

/// 领域名校验（与 Rust `is_domain` 对齐）。
bool isValidPouchDomain(String value) =>
    value.isNotEmpty &&
    value.length <= maxPouchDomainBytes &&
    _domainPattern.hasMatch(value);

/// 通用 ID 段校验（与 Rust `is_id` 对齐；不再保留 `shared`/`member` 等旧关键字）。
bool isValidPouchScopeId(String value) =>
    value.isNotEmpty &&
    value != '.' &&
    value != '..' &&
    value.length <= maxPouchIdBytes &&
    _idPattern.hasMatch(value);

/// 应用反向域名 ID 校验（与 Rust `is_app_id` 对齐）。
bool isValidAppId(String value) =>
    value.length <= maxAppIdLength && _appIdPattern.hasMatch(value);

/// 4 种内核安全隔离原语（对应 Rust `v4::Isolation`）。
enum PouchIsolation {
  system('system', '系统'),
  shared('shared', '共享'),
  workspace('workspace', '工作区'),
  sandbox('sandbox', '沙箱');

  const PouchIsolation(this.wire, this.label);

  final String wire;
  final String label;

  static PouchIsolation? tryParse(String? raw) => switch (raw) {
        'system' => PouchIsolation.system,
        'shared' => PouchIsolation.shared,
        'workspace' => PouchIsolation.workspace,
        'sandbox' => PouchIsolation.sandbox,
        _ => null,
      };
}

/// 浏览器顶层分组家族。
enum PouchScopeFamily {
  fixed('分区'),
  group('群'),
  agent('助手'),
  flow('工作流'),
  app('应用'),
  other('其他');

  const PouchScopeFamily(this.label);

  final String label;
}

/// 解析后的通用 Pouch v4 Scope。
class PouchScope {
  const PouchScope._({
    required this.id,
    required this.isolation,
    required this.domain,
    required this.ownerId,
    required this.rootDomain,
    required this.rootId,
    this.parentId,
  });

  /// 规范形式，对应服务端 `scopes.id` 与 URI 的 `<scope>` 段。
  final String id;

  /// 内核安全隔离级别。
  final PouchIsolation isolation;

  /// 领域标签：一级为根 domain（如 `group`/`agent`/`flow`/`app`），
  /// 二级为 sub_domain（如 `session`）。
  final String domain;

  /// 归属 ID：裸根为空串，一级为 `<id>`，二级为 `<sub_id>`。
  final String ownerId;

  /// 根领域（`system`/`files`/`group`/`agent`/`flow`/`app` 等）。
  final String rootDomain;

  /// 根归属 ID（裸根为空串；二级子 scope 保留父级的 `<root_id>`）。
  final String rootId;

  /// 父 Scope 规范 ID（仅二级子 Scope 有值）。
  final String? parentId;

  bool get isSubScope => parentId != null;
  bool get isSystem => id == 'system';
  bool get isFiles => id == 'files';
  bool get isGroup => rootDomain == 'group';
  bool get isAgent => rootDomain == 'agent';
  bool get isFlow => rootDomain == 'flow';
  bool get isApp => rootDomain == 'app';
  bool get isSession => isSubScope && domain == 'session';

  /// 浏览器展示用子段（如 `session:s1`）。
  String get segment => isSubScope ? '$domain:$ownerId' : ownerId;

  PouchScopeFamily get family {
    if (isolation == PouchIsolation.system ||
        isolation == PouchIsolation.shared) {
      return PouchScopeFamily.fixed;
    }
    return switch (rootDomain) {
      'group' => PouchScopeFamily.group,
      'agent' => PouchScopeFamily.agent,
      'flow' => PouchScopeFamily.flow,
      'app' => PouchScopeFamily.app,
      _ => PouchScopeFamily.other,
    };
  }

  /// 简洁可读展示名（无业务名表时的默认回退文案）。
  String get displayName {
    if (isSystem) return '系统';
    if (isFiles) return '文件';
    if (isApp) {
      return switch (ownerId) {
        'com.shepaw.slip' => '玉简',
        'com.shepaw.instruction' => '指令',
        'com.shepaw.skill' => '技能',
        'com.shepaw.flow' => '流程模板',
        _ => '应用 $ownerId',
      };
    }
    if (isSubScope) {
      final subLabel = domain == 'session' ? '会话' : domain;
      return '$subLabel $ownerId';
    }
    final rootLabel = switch (rootDomain) {
      'group' => '群',
      'agent' => '助手',
      'flow' => '工作流',
      _ => rootDomain,
    };
    return '$rootLabel $ownerId';
  }

  /// 父 Scope；一级/裸根为 null。
  PouchScope? get parent {
    final pid = parentId;
    return pid == null ? null : tryParse(pid);
  }

  String format() => id;

  @override
  String toString() => id;

  @override
  bool operator ==(Object other) => other is PouchScope && other.id == id;

  @override
  int get hashCode => id.hashCode;

  // ── 固定裸根 ──────────────────────────────────────────────────────────────
  static const system = PouchScope._(
    id: 'system',
    isolation: PouchIsolation.system,
    domain: 'system',
    ownerId: '',
    rootDomain: 'system',
    rootId: '',
  );

  static const files = PouchScope._(
    id: 'files',
    isolation: PouchIsolation.shared,
    domain: 'files',
    ownerId: '',
    rootDomain: 'files',
    rootId: '',
  );

  /// 顶层固定分区（v4 收敛为 `files` 与 `system`）。
  static const List<PouchScope> fixed = [files, system];

  // ── 第一方系统应用常量（ADR-3）────────────────────────────────────────────
  static const slipApp = PouchScope._(
    id: 'app:com.shepaw.slip',
    isolation: PouchIsolation.sandbox,
    domain: 'app',
    ownerId: 'com.shepaw.slip',
    rootDomain: 'app',
    rootId: 'com.shepaw.slip',
  );

  static const instructionApp = PouchScope._(
    id: 'app:com.shepaw.instruction',
    isolation: PouchIsolation.sandbox,
    domain: 'app',
    ownerId: 'com.shepaw.instruction',
    rootDomain: 'app',
    rootId: 'com.shepaw.instruction',
  );

  static const skillApp = PouchScope._(
    id: 'app:com.shepaw.skill',
    isolation: PouchIsolation.sandbox,
    domain: 'app',
    ownerId: 'com.shepaw.skill',
    rootDomain: 'app',
    rootId: 'com.shepaw.skill',
  );

  static const flowApp = PouchScope._(
    id: 'app:com.shepaw.flow',
    isolation: PouchIsolation.sandbox,
    domain: 'app',
    ownerId: 'com.shepaw.flow',
    rootDomain: 'app',
    rootId: 'com.shepaw.flow',
  );

  /// 常用构造器（与 Rust `v4/scope.rs` 辅助函数一致）。
  static PouchScope of(String domain, String id) => parse('$domain:$id');

  static PouchScope child(
    String rootDomain,
    String rootId,
    String subDomain,
    String subId,
  ) =>
      parse('$rootDomain:$rootId:$subDomain:$subId');

  static PouchScope group(String groupId) => of('group', groupId);

  static PouchScope groupSession(String groupId, String sessionId) =>
      child('group', groupId, 'session', sessionId);

  static PouchScope agent(String agentId) => of('agent', agentId);

  static PouchScope agentSession(String agentId, String sessionId) =>
      child('agent', agentId, 'session', sessionId);

  static PouchScope flow(String instanceId) => of('flow', instanceId);

  /// v4 工作流运行统一拍平至实例单根 `flow:<iid>`。
  /// 兼容老的三段式输入 `flow:<fid>:instance:<iid>`，自动提取 `iid` 归一化为 `flow:<iid>`。
  static String? buildFlowRunScope(String instanceScope, String runId) {
    final trimmed = instanceScope.trim();
    if (trimmed.isEmpty) return null;
    final direct = tryParse(trimmed);
    if (direct != null && direct.isFlow && !direct.isSubScope) {
      return direct.id;
    }
    final parts = trimmed.split(':');
    if (parts.length == 4 &&
        parts[0] == 'flow' &&
        parts[2] == 'instance' &&
        isValidPouchScopeId(parts[3])) {
      return 'flow:${parts[3]}';
    }
    return null;
  }

  static PouchScope app(String appId) {
    if (!isValidAppId(appId)) {
      throw FormatException('bad_scope: invalid app id $appId');
    }
    return PouchScope._(
      id: 'app:$appId',
      isolation: PouchIsolation.sandbox,
      domain: 'app',
      ownerId: appId,
      rootDomain: 'app',
      rootId: appId,
    );
  }

  // ── 解析 ──────────────────────────────────────────────────────────────────

  /// 解析 v4 Scope 字符串，不合法返回 null（与 Rust `v4::parse_scope` 严格一致）。
  static PouchScope? tryParse(String text) {
    if (text.isEmpty || text.length > maxPouchScopeIdBytes) return null;
    final parts = text.split(':');
    if (parts.length == 1) {
      if (text == 'system') return system;
      if (text == 'files') return files;
      return null;
    }
    if (parts.length == 2) {
      final domain = parts[0];
      final id = parts[1];
      if (!isValidPouchDomain(domain) ||
          domain == 'system' ||
          domain == 'files') {
        return null;
      }
      if (domain == 'app') {
        if (!isValidAppId(id)) return null;
        return PouchScope._(
          id: text,
          isolation: PouchIsolation.sandbox,
          domain: 'app',
          ownerId: id,
          rootDomain: 'app',
          rootId: id,
        );
      }
      if (!isValidPouchScopeId(id)) return null;
      return PouchScope._(
        id: text,
        isolation: PouchIsolation.workspace,
        domain: domain,
        ownerId: id,
        rootDomain: domain,
        rootId: id,
      );
    }
    if (parts.length == 4) {
      final rootDomain = parts[0];
      final rootId = parts[1];
      final subDomain = parts[2];
      final subId = parts[3];
      if (!isValidPouchDomain(rootDomain) ||
          rootDomain == 'system' ||
          rootDomain == 'files' ||
          rootDomain == 'app' ||
          !isValidPouchScopeId(rootId) ||
          !isValidPouchDomain(subDomain) ||
          !isValidPouchScopeId(subId)) {
        return null;
      }
      return PouchScope._(
        id: text,
        isolation: PouchIsolation.workspace,
        domain: subDomain,
        ownerId: subId,
        rootDomain: rootDomain,
        rootId: rootId,
        parentId: '$rootDomain:$rootId',
      );
    }
    return null;
  }

  static PouchScope parse(String text) {
    final parsed = tryParse(text);
    if (parsed == null) {
      throw FormatException('bad_scope: $text');
    }
    return parsed;
  }
}

/// 一组同家族的 scope（浏览器侧栏分组）。
class PouchScopeGroup {
  const PouchScopeGroup({required this.family, required this.scopes});

  final PouchScopeFamily family;
  final List<PouchScope> scopes;

  String get label => family.label;

  String get subtitle => switch (family) {
        PouchScopeFamily.fixed => '袋子固定分区',
        PouchScopeFamily.group => '群与群会话',
        PouchScopeFamily.agent => '每个助手的工作区与会话',
        PouchScopeFamily.flow => '工作流实例与运行产物',
        PouchScopeFamily.app => '系统应用与扩展应用沙箱',
        PouchScopeFamily.other => '自定义领域空间',
      };
}

/// 按家族分组排序；固定分区固定为 `files`、`system` 排在最前。
List<PouchScopeGroup> groupPouchScopes(Iterable<PouchScope> scopes) {
  final buckets = <PouchScopeFamily, List<PouchScope>>{};
  for (final scope in scopes) {
    buckets.putIfAbsent(scope.family, () => <PouchScope>[]).add(scope);
  }
  final out = <PouchScopeGroup>[];
  for (final family in PouchScopeFamily.values) {
    final items = buckets[family];
    if (items == null || items.isEmpty) continue;
    if (family == PouchScopeFamily.fixed) {
      const order = {'files': 0, 'system': 1};
      items.sort((a, b) => (order[a.id] ?? 9).compareTo(order[b.id] ?? 9));
    } else {
      items.sort((a, b) => a.id.compareTo(b.id));
    }
    out.add(PouchScopeGroup(family: family, scopes: items));
  }
  return out;
}
