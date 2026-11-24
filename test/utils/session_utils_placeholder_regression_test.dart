import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/utils/session_utils.dart';

/// 2026-11-23 的真实回复（1261 字）：App 端曾被洗成 365 字。
/// 正文里的 `<app_id>` / `<pouch_id>` / `<scope>` / `<path>` 都是讨论协议时写的
/// 占位符，不是 Claude Code 注入的引擎标签。
const _kRealReply = r'''已按这四条写入 **D20**，并同步到 RFC、Spec、能力矩阵和 schema。

## 落下的内容

1. **主机常开**
   - D20：Phase 0–3 以主机可达为前提；离线只做 D12/D15 降级（设备租约、只读缓存、待发送队列），手机独立运行另立项。
   - RFC §3 增加设计原则 10；§15 删除“主机常开待确认”。

2. **系统应用放在 app scope 下**
   - app_id 定为：
     - `builtin-slip`：玉简
     - `builtin-flow`：Flow / 工作流
     - `builtin-file`：文件 / 储物袋
     - `builtin-instruction`：指令集
   - 逻辑 scope 仍是 `app:<app_id>`，例如 `app:builtin-flow`；`app/<app_id>/` 作为文档和目录展示写法。
   - 保留冒号 scope id 的原因：pouch URI 是 `pouch://<pouch_id>/<scope>/<path>`，且 ACL、配额、卸载要按应用独立结算；不是所有应用共用一个 `app` scope。
   - `builtin-*` 是宿主保留前缀，普通发布者不能占用，安装来源记为 `source = builtin`。
   - `app.schema.json` 的 `id` 正则已允许 `builtin-*`。
   - Phase 3 的系统应用清单和前置条件已更新。

3. **AI 维护边界**
   - 维持之前的结论：自动只能改草稿，必须展示 diff、可撤销；发布、安装、回滚、权限变更必须用户确认。
   - RFC §12 和 D19 已一致，没有新的“低风险自动发布”表述。

4. **channel 审核**
   - D5：发布到 `channel` 的版本由 **Shepaw 开发团队**审核；举报、下架、blocklist 和值守由同一团队承担。
   - D20 补充审核范围：包完整性与签名、权限声明与用途、常驻能力、内容合规、可下架性。
   - RFC §11.2、§13 Phase 2.5、Spec §10.2 已同步。

## 现在真正剩余的待确定

- 首批 5 个应用名单（不阻塞平台建设）。
- Phase 3 `builtin` 包的内部文件格式、旧 surface 数据迁移动作、系统应用更新节奏。
- 之前列的 Phase 0/1 技术细节：大 payload 分块协议、`package_hash` 规范化、安装 token 生命周期、离线队列静态加密与冲突 UX、`data_version` 迁移、求值器边界、深链敏感动作、审计/遥测保留期等。

验证：本轮只改文档和 schema，所有 JSON 解析通过；`builtin-*` 正则已验证可匹配，代码测试未跑。''';

void main() {
  group('正文占位符不能被当成引擎标签', () {
    test('stripEngineMarkup 保留行内代码里的占位符', () {
      for (final placeholder in <String>[
        '<app_id>',
        '<pouch_id>',
        '<scope>',
        '<path>',
        '<model_id>',
        '<my-tag>',
        '<foo_bar>',
        '<uri-as-is>',
      ]) {
        final text = 'URI 是 `pouch://$placeholder/x`，对吧';
        expect(
          SessionUtils.stripEngineMarkup(text),
          text,
          reason: '$placeholder 不是引擎标签，不该被剥掉',
        );
      }
    });

    test('白名单标签名后面还有后缀时不误匹配', () {
      // \b 会把 <system-reminder-extra> 当成 system-reminder 剥掉。
      const text = '正文里写 `<system-reminder-extra>foo</system-reminder-extra>`';
      expect(SessionUtils.stripEngineMarkup(text), text);
    });

    test('标签后跟空格和正文时不跨标签吞字', () {
      // [^>]*> 会一路吃到后面 <b> 的 >，把中间正文一起删掉。
      const text = '讨论 <system-reminder 是注入的标签，而 <b> 是正文 HTML';
      expect(SessionUtils.stripEngineMarkup(text), text);
    });

    test('Cursor external transcript 的 user_query 包装仍被剥掉', () {
      expect(
        SessionUtils.stripEngineMarkup('<user_query>问</user_query>'),
        '问',
      );
    });

    test('带属性的标签仍能识别', () {
      expect(
        SessionUtils.stripEngineMarkup(
          '<local-command-caveat foo="bar">x</local-command-caveat>',
        ),
        'x',
      );
    });

    test('真实引擎标签仍然被剥掉，内容留下', () {
      expect(
        SessionUtils.stripEngineMarkup(
          '<local-command-caveat>这条命令在本机执行过</local-command-caveat>',
        ),
        '这条命令在本机执行过',
      );
      expect(
        SessionUtils.stripEngineMarkup('<system-reminder>提示</system-reminder>'),
        '提示',
      );
    });

    test('stripEngineMarkup 对 1261 字真实回复原样返回', () {
      expect(_kRealReply.length, 1261);
      expect(SessionUtils.stripEngineMarkup(_kRealReply), _kRealReply);
    });
  });

  group('聊天正文不走标题的截断口径', () {
    test('stripHubInternalPromptForBody 不从 <app_id> 起砍掉整段', () {
      expect(
        SessionUtils.stripHubInternalPromptForBody(_kRealReply),
        _kRealReply,
      );
    });

    test('标题口径仍把未闭合的引擎标签连同后面内容整段滤掉', () {
      // 主机给的折叠组标题常被截断：这条标题专用行为不能因为正文修复丢掉。
      expect(
        SessionUtils.stripEngineMarkupBlocks(
          '<local-command-caveat>Caveat: 未闭合的系统说明',
        ),
        isEmpty,
      );
      expect(
        SessionUtils.cleanClaudeSessionTitle(
          '看看这个 <system-reminder>内部提示（未闭合',
        ),
        '看看这个',
      );
    });

    test('正文口径遇到未闭合的真实引擎标签也不吞掉后面的话', () {
      const text = '先说结论 <system-reminder>\n后面这段正文必须留住';
      expect(
        SessionUtils.stripHubInternalPromptForBody(text),
        contains('后面这段正文必须留住'),
      );
    });

    test('成对引擎块连内容一起去掉，命令伪消息不泄漏进气泡', () {
      expect(
        SessionUtils.stripHubInternalPromptForBody(
          '<command-name>/model</command-name>\n修复聊天指令',
        ),
        '修复聊天指令',
      );
      // 无 wire_content 的历史行也不能把 /model 写回库：写回去会让
      // isHubInternalPromptArtifact 失效，伪消息反而显示/回放出来。
      const cmd = '<command-name>/model</command-name>';
      expect(SessionUtils.isHubInternalPromptArtifact(cmd), isTrue);
      expect(
        SessionUtils.shouldPersistVisibleContent(cmd, '/model'),
        isFalse,
      );
      // 未闭合的命令包装（主机 transcript 常见）同样按内部提示处理。
      const truncCaveat = '<local-command-caveat>Caveat: 本机执行的命令输出如下';
      expect(
        SessionUtils.isHubInternalPromptArtifact(truncCaveat),
        isTrue,
      );
      expect(
        SessionUtils.sessionTitleFromMessageContent(truncCaveat),
        isNull,
      );
    });

    test('以未闭合引擎标签开头的正文仍能取到会话标题', () {
      const body = '<system-reminder>\n这是一整段回答的正文，不能被隐藏。';
      expect(
        SessionUtils.sessionTitleFromMessageContent(body),
        '这是一整段回答的正文，不能被隐藏。',
      );
      // row 入口会先按 wire_content 还原被截短的首句，抽屉标题不显示半截。
      const longFirstSentence = '这是一个特别长的首句，中间完全没有任何句末标点，一直写到被旧版清洗从 '
          '`app:';
      const full = '$longFirstSentence<app_id>` 处砍断之后才结束。';
      expect(
        SessionUtils.sessionTitleFromMessageRow({
          'content': longFirstSentence,
          'metadata': '{"wire_content": ${jsonEncode(full)}}',
        }),
        contains('之后才结束。'),
      );
      // 纯 Scope Card / 纯命令伪消息仍然取不到标题。
      expect(
        SessionUtils.sessionTitleFromMessageContent(
          '## 当前储物袋作用域\n- schema: v1 · mode: `acp`',
        ),
        isNull,
      );
      expect(
        SessionUtils.sessionTitleFromMessageContent(
          '<command-name>/model</command-name>',
        ),
        isNull,
      );
    });

    test('以未闭合引擎标签开头的正文不被判成纯内部提示', () {
      // 一旦判成 artifact，peerHistoryDisplayFields 会打 ui_hidden +
      // history_exclude，整条回复从聊天和 LLM 历史里消失。
      const body = '<system-reminder>\n这是一整段回答的正文，不能被隐藏。';
      expect(SessionUtils.isHubInternalPromptArtifact(body), isFalse);
      expect(
        SessionUtils.stripHubInternalPromptForBody(body),
        contains('这是一整段回答的正文'),
      );
      // 纯 Scope Card / 纯命令伪消息仍然要被识别成内部提示。
      expect(
        SessionUtils.isHubInternalPromptArtifact(
          '## 当前储物袋作用域\n- schema: v1 · mode: `acp`',
        ),
        isTrue,
      );
      expect(
        SessionUtils.isHubInternalPromptArtifact(
          '<command-name>/model</command-name>',
        ),
        isTrue,
      );
    });

    test('Scope Card 后面没有空行分隔时，用户正文不能被吞掉', () {
      const bundled = '## 当前储物袋作用域\n- schema: v1\n帮我排查登录 bug';
      expect(
        SessionUtils.stripHubInternalPromptForBody(bundled),
        '帮我排查登录 bug',
      );
      expect(SessionUtils.isHubInternalPromptArtifact(bundled), isFalse);
    });

    test('Scope Card 有空行分隔时仍按行剥掉', () {
      expect(
        SessionUtils.stripHubInternalPromptForBody(
          '## 当前储物袋作用域\n- device: `x`\n\n排查 bug',
        ),
        '排查 bug',
      );
      // 空行之后用户正文自己就是列表项时，不能被当成卡片行继续吞掉。
      expect(
        SessionUtils.stripHubInternalPromptForBody(
          '## 当前储物袋作用域\n- device: `x`\n\n- 先做 A\n- 再做 B',
        ),
        '- 先做 A\n- 再做 B',
      );
    });

    test('Scope Card 仍按行剥掉，后面的正文完整保留', () {
      const bundled = '## 当前储物袋作用域\n'
          '- schema: v1 · mode: `acp`\n'
          '\n'
          '正文里写 `app:<app_id>` 与 `pouch://<pouch_id>/<scope>/<path>`';
      expect(
        SessionUtils.stripHubInternalPromptForBody(bundled),
        '正文里写 `app:<app_id>` 与 `pouch://<pouch_id>/<scope>/<path>`',
      );
    });
  });

  group('visibleMessageContent 还原全文且不截断', () {
    test('无 wire_content 时 1261 字回复原样返回', () {
      expect(
          SessionUtils.visibleMessageContent(_kRealReply, null), _kRealReply);
    });

    test('已损坏的 365 字行靠 wire_content 自愈回 1261 字', () {
      // 事故现场：库里 content 被写成前缀，metadata.wire_content 还留着全文。
      final truncated = _kRealReply.substring(0, 365);
      expect(truncated.endsWith('逻辑 scope 仍是 `app:'), isTrue);
      expect(
        SessionUtils.visibleMessageContent(
          truncated,
          {'wire_content': _kRealReply},
        ),
        _kRealReply,
      );
    });

    test('wire_content 反而更短时不覆盖库里已有正文', () {
      expect(
        SessionUtils.visibleMessageContent(
          _kRealReply,
          {'wire_content': _kRealReply.substring(0, 365)},
        ),
        _kRealReply,
      );
    });

    test('库里正文带着隐式提示块时仍能靠 wire_content 还原换行', () {
      const folded = '上一行 ## 标题 正文';
      const wire = '上一行\n\n## 标题\n\n正文';
      const storedWithHint =
          '$folded\n\n[implicit]\nread with pouch_read\n[/implicit]';
      expect(
        SessionUtils.visibleMessageContent(
          storedWithHint,
          {'wire_content': wire},
        ),
        wire,
      );
    });

    test('旧的更长 wire_content 不能盖掉主机后来改短的正文', () {
      final staleWire = 'A' * 200;
      expect(
        SessionUtils.visibleMessageContent(
          '新的短答案',
          {'wire_content': staleWire},
        ),
        '新的短答案',
      );
      // 更刁钻：新答案恰好是旧原文的前缀（评审二轮 #1）。
      expect(
        SessionUtils.visibleMessageContent(
          '修复登录',
          {'wire_content': '修复登录，旧的错误后续说明已经作废'},
        ),
        '修复登录',
      );
    });

    test('库里正文残留引擎标签时仍能与 wire 归一化后匹配', () {
      const wireFull = '全文第一段\n\n## 标题\n\n正文 `app:<app_id>`';
      const storedWithTag = '全文第一段 ## 标题 正文 `app:<app_id>` '
          '<local-command-caveat>旧提示</local-command-caveat>';
      expect(
        SessionUtils.visibleMessageContent(
          storedWithTag,
          {'wire_content': wireFull},
        ),
        wireFull,
      );
    });

    test('正文里引用引擎标签举例时，标签之间的内容必须保留', () {
      const quoted = '用法是 <system-reminder>示例内容</system-reminder> 然后收尾';
      expect(
        SessionUtils.stripHubInternalPromptForBody(quoted),
        '用法是 示例内容 然后收尾',
      );
      expect(
        SessionUtils.visibleMessageContent(quoted, null),
        '用法是 示例内容 然后收尾',
      );
      // 整行只有一个引用对也不该被判成内部提示而整条隐藏。
      const quotedOnly = '<system-reminder>示例内容</system-reminder>';
      expect(
        SessionUtils.isHubInternalPromptArtifact(quotedOnly),
        isFalse,
      );
    });

    test('Scope Card 后紧跟的 bullet 用户正文不能被吞掉', () {
      const bundled = '## 当前储物袋作用域\n- schema: v1\n- 帮我排查登录 bug';
      expect(
        SessionUtils.stripHubInternalPromptForBody(bundled),
        '- 帮我排查登录 bug',
      );
      expect(SessionUtils.isHubInternalPromptArtifact(bundled), isFalse);
    });

    test('隐式提示块仍然隐藏，但不影响后面的正文', () {
      const implicit = '[implicit]\nread with pouch_read\n[/implicit]';
      expect(
        SessionUtils.visibleMessageContent(
          '看看\n\n$implicit',
          null,
        ),
        '看看',
      );
      expect(
        SessionUtils.visibleMessageContent(
          '$implicit\n\n正文 `app:<app_id>`',
          null,
        ).trim(),
        '正文 `app:<app_id>`',
      );
    });
  });

  group('showPersistVisibleContent 只升不降', () {
    test('还原出更长的原文才允许回写', () {
      expect(
        SessionUtils.shouldPersistVisibleContent(
          _kRealReply.substring(0, 365),
          _kRealReply,
        ),
        isTrue,
      );
    });

    test('变短的清洗结果绝不落库', () {
      expect(
        SessionUtils.shouldPersistVisibleContent(
          _kRealReply,
          _kRealReply.substring(0, 365),
        ),
        isFalse,
      );
    });

    test('只摘隐藏提示块的确定性清洗允许落库，搜索口径才一致', () {
      const stored = '看看\n\n[implicit]\nread with pouch_read\n[/implicit]';
      expect(
        SessionUtils.shouldPersistVisibleContent(stored, '看看'),
        isTrue,
      );
    });

    test('内容相同不回写', () {
      expect(
        SessionUtils.shouldPersistVisibleContent(_kRealReply, _kRealReply),
        isFalse,
      );
    });
  });

  group('搜索结果的展示口径复筛', () {
    test('隐藏提示块里的关键词不算命中，可见正文命中才算', () {
      const stored = '看看\n\n[implicit]\nread with pouch_read\n[/implicit]';
      final visible = SessionUtils.visibleMessageContent(stored, null);
      expect(visible, '看看');
      expect(
          SessionUtils.visibleContentMatches(visible, 'pouch_read'), isFalse);
      expect(SessionUtils.visibleContentMatches(visible, '看看'), isTrue);
      // 已损坏行的还原尾部能命中（搜索 SQL 的候选池放宽后才拿得到这行）。
      final restored = SessionUtils.visibleMessageContent(
        _kRealReply.substring(0, 365),
        {'wire_content': _kRealReply},
      );
      expect(
        SessionUtils.visibleContentMatches(restored, '代码测试未跑'),
        isTrue,
      );
    });
  });
}
