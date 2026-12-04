import 'dart:convert';

import '../models/channel.dart';
import '../models/message.dart';
import '../services/messaging/host_attachment_sync.dart'
    show hostAttachmentRefs, stripAttachmentCaption;
import '../services/messaging/message_implicit_prompt.dart';

/// Utility functions for session/channel ID display.
class SessionUtils {
  SessionUtils._();

  /// 把消息内容拆成「第一句」与「剩余部分」，供会话列表两行同尺寸展示。
  ///
  /// 按中/英文句末标点（。！？…!?）或换行切分，[first] 含句末标点；
  /// 无句末标点时整段归 [first]，[rest] 为空。
  static ({String first, String rest}) splitFirstSentence(String text) {
    final trimmed = text.trim();
    final match = RegExp(r'[。！？…!?\n]').firstMatch(trimmed);
    if (match == null) return (first: trimmed, rest: '');
    final end = match.end;
    return (
      first: trimmed.substring(0, end).trim(),
      rest: trimmed.substring(end).trim(),
    );
  }

  /// 判断离开当前会话时是否需要自动删除（切换前调用）。
  ///
  /// 目标：清理「新建会话」误点击产生的空会话。仅当离开的会话满足：
  /// - 不是要切换到的目标会话（[nextChannelId]）；
  /// - 群聊下不是父群会话（家族根，[groupFamilyId]）；
  /// - DM 下不是默认会话（无时间戳的 `dm_userId_agentId`，
  ///   [defaultDmChannelId]），且是 `dm_` 形态的普通会话——不碰
  ///   `gmd_` 群成员会话、`psess_` 同步会话、`peer__` 入站会话等派生会话。
  static bool shouldPruneEmptySessionOnSwitch({
    required String currentChannelId,
    String? nextChannelId,
    required bool isGroupMode,
    String? groupFamilyId,
    String? defaultDmChannelId,
  }) {
    if (currentChannelId == nextChannelId) return false;
    if (isGroupMode) {
      // 父群会话是家族的根，即使为空也保留。
      if (groupFamilyId == null || currentChannelId == groupFamilyId) {
        return false;
      }
      return true;
    }
    // 默认会话是 agent 的兜底入口，即使为空也保留。
    if (defaultDmChannelId == null || currentChannelId == defaultDmChannelId) {
      return false;
    }
    return currentChannelId.startsWith('dm_');
  }

  /// Extract a short session identifier from a channelId for display.
  ///
  /// For group channels, optionally pass [groupChannel] to detect the default session.
  static String shortSessionId(String channelId, {Channel? groupChannel}) {
    // Group channels: use creation time from channel object if available
    if (groupChannel != null && groupChannel.isGroup) {
      if (groupChannel.parentGroupId == null && channelId == groupChannel.id) {
        return '#default';
      }
    }
    // Synced peer session: id is `psess_<remoteSessionId>` (see
    // kSyncedPeerSessionPrefix). Show the tail of the bound remote session id.
    const peerPrefix = 'psess_';
    if (channelId.startsWith(peerPrefix)) {
      final sid = sessionIdFromChannelId(channelId);
      final tail = sid.length > 6 ? sid.substring(sid.length - 6) : sid;
      return '#$tail';
    }
    // channelId format: dm_userId_agentId or dm_userId_agentId_timestamp
    //                   group_<uuid>
    final parts = channelId.split('_');
    if (parts.length > 3) {
      // DM with timestamp suffix
      return '#${parts.last.substring(parts.last.length > 6 ? parts.last.length - 6 : 0)}';
    }
    if (channelId.startsWith('group_') && parts.length == 2) {
      // group_<uuid> - show last 6 chars of uuid
      final uuid = parts[1];
      return '#${uuid.substring(uuid.length > 6 ? uuid.length - 6 : 0)}';
    }
    return '#default';
  }

  /// 上游 / 引擎侧 session id：已同步远端会话去掉 `psess_`，其余即 channel id。
  static String sessionIdFromChannelId(String channelId) {
    const peerPrefix = 'psess_';
    if (channelId.startsWith(peerPrefix)) {
      return channelId.substring(peerPrefix.length);
    }
    return channelId;
  }

  /// 复制/展示用的 channel id：群会话取家族根（群 id），群成员绑定 DM 取
  /// 来源群，普通单聊没有群，退回会话自身 id。
  static String familyChannelId(Channel session) {
    if (session.isGroup) return session.groupFamilyId;
    final bound = session.sourceGroupChannelId;
    if (bound != null && bound.isNotEmpty) return bound;
    return session.id;
  }

  /// 引擎（Claude Code 等）注入的内置标记名，按名字白名单认。
  ///
  /// 曾经用「小写且带连字符/下划线」的形状规则来认标签，好处是不用逐个列，
  /// 代价是会把正文里的占位符当成引擎标签：`<app_id>`、`<pouch_id>`、
  /// `<model_id>`、`<my-tag>` 这类在行内代码里讨论协议的写法全被剥掉，
  /// 标题清洗的「未闭合标签截断」更会把回复从第一个 `<app_id>` 起整段砍掉
  /// （2026-11-23 的 1261 字回复在 App 里只剩 365 字）。
  ///
  /// 宁可漏剥一个新标签（气泡里多显示一对尖括号），也不能吞掉用户可见正文。
  /// 引擎新增包装标签时在这里登记即可；`<div>` / `<br/>` / `<b>` 等正文 HTML
  /// 本来就不在名单里，不受影响。
  ///
  /// 注意：主机 `crates/session/src/disk.rs` 解析 external transcript 时仍按
  /// 「小写 + 连字符/下划线」的形状规则认标签，两边口径不同是有意的 —— 主机
  /// 面对的是可信的引擎原始文件，App 面对的是可能包含占位符的聊天正文。主机
  /// 新增包装标签时需同步登记到这里；漏登记只会让标签字面量显示出来，不会
  /// 再造成 2026-11-23 那种整段正文被砍掉的事故。
  ///
  /// 分两族，因为「标签出现在正文里」和「整行就是引擎伪消息」不是一回事：
  /// - [_kCommandWrapperNames]：Claude Code 本地斜杠命令伪消息，内容是命令名 /
  ///   输出，不是用户对话，连内容一起删；未闭合时按整段包装处理。
  /// - [_kPromptWrapperNames]：系统提示 / 消息包装，正文里可能被引用举例
  ///   （例如讨论 `<system-reminder>示例</system-reminder>`），只摘标签、内容
  ///   必须原样保留，且绝不因未闭合标签砍到结尾。
  static const _kCommandWrapperNames = <String>{
    'local-command-caveat',
    'local-command-stdout',
    'local-command-stderr',
    'command-name',
    'command-message',
    'command-args',
  };

  static const _kPromptWrapperNames = <String>{
    'system-reminder',
    'ide-selection',
    'ide-opened-file',
    'ide-diagnostics',
    'environment_context',
    // Cursor external transcript 包装：内容是用户真实提问，只摘标签。
    'user_query',
  };

  static const _kEngineMarkupNames = <String>{
    ..._kCommandWrapperNames,
    ..._kPromptWrapperNames,
  };

  static final String _kEngineMarkupName =
      _kEngineMarkupNames.map(RegExp.escape).join('|');

  static final String _kCommandMarkupName =
      _kCommandWrapperNames.map(RegExp.escape).join('|');

  /// 名字后面只允许空白 / 属性结束 / `>`；`\b` 会把 `<system-reminder-extra>`
  /// 也当成 `system-reminder`，白名单必须精确匹配才不会误伤正文自定义标签。
  static const _kEngineMarkupBoundary = r'(?=[\s/>])';

  /// 属性段只吃「空白 + 属性名(可选=值)」直到 `>`，不跨越 `<`。
  /// `[^>]*>` 会把 `<system-reminder 是正文，而 <b> 是 HTML` 里从标签名一路
  /// 吞到 `<b>` 的 `>`，把中间正文一起删掉。
  static const _kEngineMarkupAttrs =
      r'(?:\s+[a-zA-Z_:][\w:.-]*(?:\s*=\s*(?:"[^"]*"|[^\s>]+))?)*\s*/?>';

  /// 只匹配标签本身（内容留着）。
  static final RegExp _kEngineMarkupTags = RegExp(
    r'</?(?:' +
        _kEngineMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs,
  );

  /// 一对标签连同被包住的内容。标题口径用。
  static final RegExp _kEngineMarkupBlocks = RegExp(
    r'<(' +
        _kEngineMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs +
        r'.*?</\1>',
    dotAll: true,
  );

  /// 仅命令包装族的成对块：正文口径要连内容删掉的那部分。
  static final RegExp _kCommandMarkupBlocks = RegExp(
    r'<(?:' +
        _kCommandMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs +
        r'.*?</(?:' +
        _kCommandMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs,
    dotAll: true,
  );

  static final RegExp _kCommandOpenTag = RegExp(
    r'<(?:' +
        _kCommandMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs,
  );

  static final RegExp _kEngineMarkupOpenTag = RegExp(
    r'<(?:' +
        _kEngineMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs,
  );

  static final RegExp _kEngineMarkupCloseTag = RegExp(
    r'</(?:' +
        _kEngineMarkupName +
        r')' +
        _kEngineMarkupBoundary +
        _kEngineMarkupAttrs,
  );

  /// 去掉引擎内置标记，留下里面的正文（只去标签，不动内容）。
  static String stripEngineMarkup(String text) =>
      text.replaceAll(_kEngineMarkupTags, '');

  /// Exact visible body used by chat bubbles. Bubble rendering and minimap
  /// previews/long-content detection must share this pipeline.
  static String visibleBubbleContent(Message message) {
    var text = stripEngineMarkup(
      MessageImplicitPrompt.stripImplicitBlocks(message.content),
    );
    if (hostAttachmentRefs(message.metadata?['attachments']).isNotEmpty) {
      text = stripAttachmentCaption(text);
    }
    return text;
  }

  /// 成对引擎标签块：标签连同被包住的内容一起去掉。标题口径用。
  static String _stripEngineMarkupPairs(String text) =>
      text.replaceAll(_kEngineMarkupBlocks, '');

  /// 去掉引擎内置标记**及其内容**，还有 `[implicit]` 提示块，只留没被包住的
  /// 部分。**标题/预览专用** —— 列表上只该出现用户看得懂的话。
  ///
  /// 主机给的标题常被截断：闭合标签没了，配对就匹配不上。那种情况下从开标签
  /// 起到结尾都算标记内容，不能只把标签摘掉把正文留在标题上。
  ///
  /// 聊天正文绝不走这里：正文里的未闭合标签不能把后面的话全吞掉，见
  /// [stripEngineMarkupForBody]。
  static String stripEngineMarkupBlocks(String text) {
    // 先摘 [implicit]…[/implicit]：它是整段的发送端提示，而且里面的占位符
    // （<uri-as-is> 之类）不该被下面的标签规则认成标签。
    final noImplicit = MessageImplicitPrompt.stripImplicitBlocks(text);
    var s = _stripEngineMarkupPairs(noImplicit);
    // 还能匹配到一个开标签，说明它的闭合标签没来（被截断了）。
    final dangling = _kEngineMarkupOpenTag.firstMatch(s);
    if (dangling != null) s = s.substring(0, dangling.start);
    // 反过来被截掉开头、只剩闭合标签的情况。
    return s.replaceAll(_kEngineMarkupCloseTag, '').trim();
  }

  /// **聊天正文口径**：只删「整行都是引擎伪消息」的内容，正文里引用标签举例时
  /// 一律保留标签之间的文字。
  ///
  /// - 命令包装族（`<command-name>/model</command-name>`、未闭合的
  ///   `<local-command-caveat>…`）：内容是命令名 / 输出，不是用户对话，连内容
  ///   一起删，未闭合时按整段包装处理 —— 否则 `/model` 会泄漏进气泡、回放和
  ///   会话标题。
  /// - 提示注入族（`<system-reminder>示例</system-reminder>`）：只摘标签，内容
  ///   原样保留。用户可能在回答里引用这些标签举例，删内容就是吞用户正文。
  /// - `[implicit]` 提示块整块隐藏。
  ///
  /// 与 [stripEngineMarkupBlocks] 的区别：后者是标题口径，任何未闭合标签都从
  /// 该处砍到结尾；这里只对命令包装族这么做，且成对块也只删命令族。
  static String stripEngineMarkupForBody(String text) {
    final noImplicit = MessageImplicitPrompt.stripImplicitBlocks(text);
    // 绝大多数消息没有任何引擎标签：别为它跑成对块 / 孤立标签两个大正则。
    if (!_kEngineMarkupTags.hasMatch(noImplicit)) return noImplicit;
    final noCommandPairs = noImplicit.replaceAll(_kCommandMarkupBlocks, '');
    // 命令包装未闭合（主机 transcript 的伪消息经常没有闭合标签）：整段都算
    // 引擎输出。提示注入族不做这个截断 —— 正常回复可能以它开头。
    final danglingCommand = _kCommandOpenTag.firstMatch(noCommandPairs);
    final withoutCommand = danglingCommand == null
        ? noCommandPairs
        : noCommandPairs.substring(0, danglingCommand.start);
    return stripEngineMarkup(withoutCommand);
  }

  /// 判断一段文本是不是纯引擎包装（剥掉标记后什么都不剩）。
  /// **标题/预览口径**：主机给的标题可能被截断，未闭合标签按「从该处到结尾
  /// 都算标记」处理。正文判定请用 [isHubInternalPromptArtifact]。
  static bool isClaudeCommandArtifact(String? text) {
    if (text == null) return false;
    final t = text.trim();
    if (t.isEmpty || !_kEngineMarkupTags.hasMatch(t)) return false;
    return stripEngineMarkupBlocks(t).trim().isEmpty;
  }

  /// Hub / Agent Hub 同步 transcript 时，首条 user 消息可能是 Scope Card
  /// 或整段 system 说明书（`## 当前储物袋作用域`），不应作为会话标题或气泡展示。
  static const _scopeCardHeader = '## 当前储物袋作用域';

  /// 整段仅为内部提示（Scope Card / Claude 命令伪消息等），无用户可见正文。
  ///
  /// 必须用**正文口径**判定：不能用标题的「未闭合标签砍到结尾」。否则一条以
  /// `<system-reminder>` 开头的正常回复会被判成纯提示，`peerHistoryDisplayFields`
  /// 会给它打上 ui_hidden + history_exclude，整条从聊天和 LLM 历史里消失。
  static bool isHubInternalPromptArtifact(String? text) {
    if (text == null) return false;
    final t = text.trim();
    if (t.isEmpty) return false;
    // 纯正文（没有标签 / 提示块 / Scope Card 头）不可能只剩内部提示，
    // 直接短路，避免聊天/回放热路径上每行都跑几遍正则。
    if (!_kEngineMarkupTags.hasMatch(t) &&
        !MessageImplicitPrompt.containsImplicitBlock(t) &&
        !t.contains(_scopeCardHeader)) {
      return false;
    }
    return stripHubInternalPromptForBody(t).trim().isEmpty;
  }

  /// 去掉 Scope Card 等 Hub 注入段，返回用户可见正文；无则 null。
  /// 标题/预览口径：引擎标签连同内容一起去掉，未闭合的开标签从该处砍到结尾。
  static String? stripHubInternalPromptForDisplay(String? text) {
    if (text == null) return null;
    final s = _stripScopeCardSections(text);
    if (s.isEmpty) return null;
    final cleaned = stripEngineMarkupBlocks(s);
    return cleaned.isEmpty ? null : cleaned;
  }

  /// 聊天正文口径：Scope Card 按行剥、成对引擎块连内容删、孤立标签只摘标签、
  /// `[implicit]` 提示块整块隐藏，但**绝不**走 [stripEngineMarkupBlocks] 的
  /// 「未闭合标签砍到结尾」。
  ///
  /// 主机给的「标题」常被截断，闭合标签没来时砍到结尾是对的；聊天正文不是
  /// 标题，正文里讨论协议时写的 `<app_id>`、`<pouch_id>`、`<my-tag>` 之类占位符
  /// 也不是引擎标记。2026-11-23 的 1261 字回复被标题口径洗成 365 字，就是从
  /// 第一个 `<app_id>` 被当成「未闭合开标签」起整段丢掉的。
  static String stripHubInternalPromptForBody(String text) {
    final s = _stripScopeCardSections(text);
    if (s.isEmpty) return '';
    return stripEngineMarkupForBody(s).trim();
  }

  /// Scope Card 的正文行形态：`- key: value` / `- \`key\` …` / 表格行 / 标题行。
  ///
  /// 真实的卡片每行都带反引号或冒号（见 `ScopeCard.toStableMarkdown`）。用户
  /// 正文也可能是 `- ` 开头的 bullet，所以不能只按前缀判断，否则卡片后面没
  /// 空行分隔时会把用户的 bullet 一起吞掉，整条消息被判成 ui_hidden 而消失。
  static bool _isScopeCardLine(String trimmed) {
    if (trimmed.startsWith('#') || trimmed.startsWith('|')) return true;
    if (!trimmed.startsWith('-')) return false;
    return trimmed.contains('`') ||
        trimmed.contains(': ') ||
        trimmed.contains('：');
  }

  /// 按行剥离 Scope Card（stable / volatile 可出现多次），其余原样保留。
  static String _stripScopeCardSections(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    // 绝大多数消息不含 Scope Card：别为它把整篇正文 split/join 一遍
    // （历史页每次打开、runtime 镜像每次写都会经过这里）。
    if (!s.contains(_scopeCardHeader)) return s;
    final lines = s.split('\n');
    final kept = <String>[];
    var skippingScope = false;
    for (final line in lines) {
      if (line.startsWith(_scopeCardHeader)) {
        skippingScope = true;
        continue;
      }
      if (skippingScope) {
        final trimmed = line.trimLeft();
        final isBlank = trimmed.isEmpty;
        final isNewHeading = trimmed.startsWith('## ');
        if (isBlank || isNewHeading || !_isScopeCardLine(trimmed)) {
          // 空行 / 新标题 / 用户正文都表示卡片段结束，之后一律原样保留。
          skippingScope = false;
          if (!isBlank) kept.add(line);
        }
        continue;
      }
      kept.add(line);
    }
    return kept.join('\n').trim();
  }

  /// 只摘隐藏内容（[implicit] 提示块 + 白名单引擎标签），不碰用户可见正文。
  /// 展示口径，也是允许落库的唯一一种「变短」清洗。
  static String _stripHiddenOnly(String text) => stripEngineMarkup(
        MessageImplicitPrompt.stripImplicitBlocks(text),
      );

  static final RegExp _kWhitespaceRun = RegExp(r'\s+');

  /// 折叠空白，用于判断「库里正文是否就是 wire 的折行副本」。
  static String _foldWhitespace(String s) =>
      s.replaceAll(_kWhitespaceRun, ' ').trim();

  /// `wire_content` 是否仍是这段正文的权威原文。
  ///
  /// 同步写库的契约是 `content = 清洗(wire)`，折行只是把空白压平。因此只有在
  /// **折叠空白后两者完全相等**时才还原 —— 这覆盖了正常的折行副本，也覆盖了
  /// 旧版清洗事故里「被砍成 365 字」的行：那一行的 content 正是清洗后 wire
  /// 的前缀，见 [_isTruncatedCopyOf]。
  ///
  /// 绝不能只判「前缀」或「长度」：主机后来改短的最终答案、用户编辑过的正文，
  /// 配上没清掉的旧 wire_content，恰好也可能是旧原文的前缀。用前缀判定会把
  /// 旧答案反向覆盖回库里，订正再也拿不回来。
  static bool _wireIsAuthorityFor(String stored, String restored) {
    if (restored.isEmpty) return false;
    // 库里正文可能还留着引擎标签 / Scope Card / [implicit]；和 restored 用同一
    // 套正文清洗口径归一化后再比，否则旧行永远匹配不上，无法自愈。
    final normalizedStored = stripHubInternalPromptForBody(stored);
    final foldedStored = _foldWhitespace(normalizedStored);
    final foldedRestored = _foldWhitespace(restored);
    if (foldedStored.isEmpty) return true;
    if (foldedStored == foldedRestored) return true;
    // 旧版清洗把正文从「未闭合标签」处砍断：库里剩下的正是清洗后 wire 的
    // 开头一段。只认这种「被截断的副本」，且要求截断点是真实事故形态 ——
    // 库里正文末尾停在一个未闭合的 `<…` 占位符处。
    return _isTruncatedCopyOf(normalizedStored, restored);
  }

  /// 事故现场的自愈判据：库里正文是原文的严格前缀，且末尾停在一个没写完的
  /// 「行内代码跨度 / 尖括号占位符」里 —— 那是旧版「未闭合标签砍到结尾」留下
  /// 的痕迹（1261 字回复被砍在 `` `app:`` 处）。完整的短答案不会有这种结尾，
  /// 所以主机后来改短的最终答案不会被旧 wire_content 反向覆盖。
  static bool _isTruncatedCopyOf(String stored, String restored) {
    if (stored.length >= restored.length) return false;
    final tail = stored.trimRight();
    if (tail.isEmpty) return false;
    // 折叠空白后必须真的是同一段文字的开头，不能只是碰巧相似。
    if (!_foldWhitespace(restored).startsWith(_foldWhitespace(tail))) {
      return false;
    }
    // 奇数个反引号 = 开了一个行内代码跨度没关上。
    final ticks = RegExp(r'`').allMatches(tail).length;
    if (ticks.isOdd) return true;
    // 或者停在半个 `<…` 占位符里（末尾附近没有 `>` 收口）。
    final lastLt = tail.lastIndexOf('<');
    return lastLt >= 0 &&
        lastLt >= tail.length - 24 &&
        !tail.substring(lastLt).contains('>');
  }

  /// 聊天正文。同步曾把原文折进 `metadata.wire_content`、气泡里只留折叠后的
  /// 一行；库里正文确实是它的折行副本 / 被旧版清洗截断的副本时用它还原全文。
  static String visibleMessageContent(
    String content,
    Map<String, dynamic>? metadata,
  ) {
    final wire = metadata?['wire_content'];
    if (wire is String && wire.isNotEmpty) {
      final restored = stripHubInternalPromptForBody(wire);
      if (restored.isNotEmpty && _wireIsAuthorityFor(content, restored)) {
        // restored 已经过完整正文清洗，不再重复跑一遍正则。
        return restored;
      }
    }
    // 内部提示行保持原文：改写它（例如把 <command-name>/model</command-name>
    // 变成 /model）会让 shouldDisplayInChat / shouldReplay 的判定失效。
    if (isHubInternalPromptArtifact(content)) return content;
    return _stripHiddenOnly(content);
  }

  /// 搜索结果的展示口径复筛：只有用户真正能看到的正文命中才算结果。
  /// 隐藏提示块 / thinking 里出现关键词不该把这条消息搜出来，即使 SQL 的
  /// 候选池是从 metadata 里放宽匹配出来的。
  static bool visibleContentMatches(String visible, String query) =>
      visible.toLowerCase().contains(query.trim().toLowerCase());

  /// 展示层清洗结果是否允许回写 `messages.content`。
  ///
  /// 放行两类、都保证用户可见正文一字不少：
  /// - 变长：`wire_content` 还原出的更完整原文（也自愈了历史上被截短的行）；
  /// - 变短且恰好等于「只摘隐藏块」的结果：把 `[implicit]` 提示块 / 引擎标签
  ///   从库里清掉，搜索口径才和展示一致。
  ///
  /// 其余任何变短（尤其从某处截断到结尾）都只是展示口径，绝不落库 —— 否则
  /// 一次渲染就把原文永久改短。历史上正是这样把 1261 字回复写成 365 字的。
  static bool shouldPersistVisibleContent(String stored, String visible) {
    if (visible == stored) return false;
    // 内部提示行（Scope Card / 命令伪消息）一律不改库：写进去会抹掉
    // isHubInternalPromptArtifact 赖以判定的标记，气泡和 LLM 回放反而会把
    // 伪消息当成真实正文显示。
    if (isHubInternalPromptArtifact(stored)) return false;
    if (visible.length > stored.length) return true;
    return visible == _stripHiddenOnly(stored);
  }

  /// 从聊天正文提取会话标题候选时的清洗：删掉所有成对引擎块（命令伪消息不该
  /// 出现在标题里）、摘孤立标签、剥 Scope Card、隐藏 [implicit]，折叠空白。
  ///
  /// 与 [stripEngineMarkupBlocks] 的关键区别：**不做**「未闭合标签砍到结尾」。
  /// 主机下发的标题可能被截断，所以那一步只适用于标题字符串；聊天正文里一个
  /// 以 `<system-reminder>` 开头的正常回复不能被它砍成空标题。
  static String _titleFromMessageBody(String text) {
    final noImplicit = MessageImplicitPrompt.stripImplicitBlocks(text);
    final noPairs = _stripEngineMarkupPairs(noImplicit);
    final scoped = _stripScopeCardSections(noPairs);
    return stripEngineMarkup(scoped).replaceAll(_kWhitespaceRun, ' ').trim();
  }

  /// 从消息正文提取会话列表标题候选；不可展示时返回 null。
  ///
  /// 输入是聊天正文，不是主机下发的（可能被截断的）标题，所以走
  /// [_titleFromMessageBody]，不能用 [stripHubInternalPromptForDisplay] 的
  /// dangling 截断。传 [metadata] 时先按 `wire_content` 还原被旧版清洗截短的
  /// 正文，抽屉里才不会显示半截标题（打开会话时 HistoryService 才会回写库）。
  static String? sessionTitleFromMessageContent(
    String? content, {
    Map<String, dynamic>? metadata,
  }) {
    if (content == null) return null;
    var source = content;
    final wire = metadata?['wire_content'];
    if (wire is String && wire.isNotEmpty) {
      final restored = stripHubInternalPromptForBody(wire);
      if (restored.isNotEmpty && _wireIsAuthorityFor(content, restored)) {
        // 用原文而不是展示清洗结果：标题清洗要自己删成对引擎块，先把标签摘掉
        // 会让块认不出来，/model 之类命令元数据就漏进标题了。
        source = wire;
      }
    }
    if (isHubInternalPromptArtifact(source)) return null;
    final visible = _titleFromMessageBody(source);
    if (visible.isEmpty) return null;
    return visible;
  }

  /// 从数据库行提取会话标题：row 里的 `metadata` 可能是 JSON 字符串或已解析的
  /// Map，抽屉 / 会话列表统一走这里，才能拿到 `wire_content` 还原后的完整首句。
  static String? sessionTitleFromMessageRow(Map<String, dynamic>? row) {
    if (row == null) return null;
    Map<String, dynamic>? metadata;
    final raw = row['metadata'];
    if (raw is Map) {
      metadata = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) metadata = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return sessionTitleFromMessageContent(
      row['content'] as String?,
      metadata: metadata,
    );
  }

  /// 标题被清空时的兜底：用「月/日 时:分」。比会话 id（UUID）好认得多，
  /// 主机没给出可用标题时行上也不至于是一串 UUID。
  static String shortDateTime(int timestampMs) {
    if (timestampMs <= 0) return '';
    final at = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    String two(int value) => value.toString().padLeft(2, '0');
    final time = '${two(at.hour)}:${two(at.minute)}';
    final now = DateTime.now();
    return at.year == now.year
        ? '${at.month}/${at.day} $time'
        : '${at.year}/${at.month}/${at.day} $time';
  }

  /// 工作流折叠组那一行要的字：启动时那句话的第一句。
  ///
  /// 清掉引擎标签和 `[implicit]` 之后按句末标点切开；没有句末标点时整段就是第一句。
  static String? firstSentenceTitle(String? title) {
    final cleaned = cleanClaudeSessionTitle(title);
    if (cleaned == null || cleaned.isEmpty) return null;
    final sentence = splitFirstSentence(cleaned).first;
    return sentence.isEmpty ? null : sentence;
  }

  /// 剔除会话标题里的引擎内置标记及其内容、发送端附加提示块，折叠多余空白。
  ///
  /// 清理后为空返回 null，便于调用方回落默认名（如 'Session'）。
  static String? cleanClaudeSessionTitle(String? title) {
    if (title == null) return null;
    // 主机给的标题里可能整段就是引擎包装或 [implicit] 提示（附件读取说明之类）。
    final s = stripEngineMarkupBlocks(
      MessageImplicitPrompt.stripImplicitBlocks(title),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? null : s;
  }
}
