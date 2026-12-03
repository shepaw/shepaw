import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/instruction_message.dart';
import '../storage/pouch_sqlite.dart';

/// In-memory composer drafts keyed by conversation, persisted to disk so drafts
/// survive leaving a chat or restarting the app within the same install.
///
/// Primary keys are preferably [channelId]; list tiles also look up
/// [agentListKey] / [groupListKey] aliases written alongside.
///
/// 指令胶囊与草稿文本完全解耦：用户改字不会清掉胶囊，只有点 `×` 调用
/// [removeAttachedInstruction] 或发送时 [clearDraft] 才移除。
class ComposerDraftService extends ChangeNotifier {
  static const _storageKey = 'composer_drafts_v1';

  String get _scopedStorageKey {
    final pouch = PouchSqlite.activePouchId;
    if (pouch == null || pouch.isEmpty) return _storageKey;
    return '$_storageKey:$pouch';
  }

  final Map<String, String> _drafts = {};
  final Map<String, DateTime> _updatedAt = {};
  final Map<String, AttachedInstruction> _attachedInstructions = {};

  /// 胶囊挂在「channelId 还没解析出来」的别名主 key 上：只有这些胶囊允许
  /// 被 [migrate] 带到真实频道。旧版本把胶囊镜像到每个 `agent:` / `group:`
  /// 列表别名，那些一律视作别的会话的副本，绝不迁移。
  /// 显式记归属，不靠「内容长得一样」去猜：同一条公共指令可以同时挂在
  /// 两条会话上，猜错会把用户刚挂的胶囊丢掉，或把旧副本灌进新会话。
  final Set<String> _unassignedPillKeys = {};
  bool _restoredFromDisk = false;

  /// 按键落盘去抖。内存立即可见；磁盘在停手后再写，离开会话时 [flush]。
  static const _persistDelay = Duration(milliseconds: 400);
  Timer? _persistTimer;
  bool _persistPending = false;

  /// Returns the saved draft text for [key], or empty string if none.
  String getDraft(String key) {
    if (key.isEmpty) return '';
    return _drafts[key] ?? '';
  }

  /// Composer 契约里的 `draftText`：补充说明，不含指令正文。
  String draftText(String key) => getDraft(key);

  /// When the draft for [key] was last written, if any.
  DateTime? draftUpdatedAt(String key) {
    if (key.isEmpty) return null;
    return _updatedAt[key];
  }

  /// 当前挂在输入框上方的指令胶囊；没有则 null。
  AttachedInstruction? attachedInstruction(String key) {
    if (key.isEmpty) return null;
    return _attachedInstructions[key];
  }

  bool hasDraft(String key) =>
      getDraft(key).isNotEmpty || attachedInstruction(key) != null;

  /// 换袋子后丢掉内存草稿，再读这一只袋子自己的那份。
  Future<void> reloadForActivePouch() async {
    _persistTimer?.cancel();
    _persistTimer = null;
    _persistPending = false;
    _drafts.clear();
    _updatedAt.clear();
    _attachedInstructions.clear();
    _unassignedPillKeys.clear();
    _restoredFromDisk = false;
    await restoreFromDisk();
    notifyListeners();
  }

  /// Loads drafts saved in a previous app session.
  ///
  /// 旧版 `instructions: {key: 标题}` 只做迁移读取：转成 legacy 胶囊后立刻
  /// 用新格式覆写，磁盘上不再保留旧标记。
  Future<void> restoreFromDisk() async {
    if (_restoredFromDisk) return;
    _restoredFromDisk = true;
    var hadLegacyMarker = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_scopedStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final draftsRaw = decoded['drafts'];
      if (draftsRaw is Map) {
        for (final entry in draftsRaw.entries) {
          final key = entry.key?.toString();
          final text = entry.value?.toString();
          if (key == null || key.isEmpty || text == null || text.isEmpty) {
            continue;
          }
          _drafts[key] = text;
        }
      }

      final attachedRaw = decoded['attached_instructions'];
      if (attachedRaw is Map) {
        for (final entry in attachedRaw.entries) {
          final key = entry.key?.toString();
          if (key == null || key.isEmpty || entry.value is! Map) continue;
          try {
            _attachedInstructions[key] = AttachedInstruction.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          } catch (_) {}
        }
      }

      final unassignedRaw = decoded['unassigned_pill_keys'];
      if (unassignedRaw is List) {
        for (final raw in unassignedRaw) {
          final key = raw?.toString();
          if (key != null && key.isNotEmpty) _unassignedPillKeys.add(key);
        }
      }
      // 旧版本写在列表别名上的胶囊全是别的会话的镜像，磁盘上直接丢掉；
      // 只有自己显式标记的「未落频道」胶囊才允许保留。
      _attachedInstructions.removeWhere(
        (key, _) => _isListAliasKey(key) && !_unassignedPillKeys.contains(key),
      );

      // 旧标记：只留标题、没有正文；迁移到新地图后不再写回旧键。
      final legacyRaw = decoded['instructions'];
      if (legacyRaw is Map) {
        hadLegacyMarker = legacyRaw.isNotEmpty;
        for (final entry in legacyRaw.entries) {
          final key = entry.key?.toString();
          final title = entry.value?.toString();
          if (key == null ||
              key.isEmpty ||
              // 旧版 setDraft 把标题镜像到所有列表别名，那些是别的会话的
              // 副本，没有正文也无从归属：恢复时直接丢弃，避免升级后串胶囊。
              _isListAliasKey(key) ||
              title == null ||
              title.trim().isEmpty ||
              _attachedInstructions.containsKey(key)) {
            continue;
          }
          _attachedInstructions[key] =
              AttachedInstruction.legacyTitle(title.trim());
        }
      }

      final timesRaw = decoded['updatedAt'];
      if (timesRaw is Map) {
        for (final entry in timesRaw.entries) {
          final key = entry.key?.toString();
          final rawTime = entry.value?.toString();
          if (key == null || key.isEmpty || rawTime == null) continue;
          final parsed = DateTime.tryParse(rawTime);
          if (parsed != null) {
            _updatedAt[key] = parsed;
          }
        }
      }
      if (hadLegacyMarker) await _writeDrafts();
    } catch (_) {
      // Corrupt snapshot — start fresh in memory.
    }
  }

  /// Saves [text] for [key] and optional list aliases.
  ///
  /// Empty / whitespace-only text removes only the text; an attached
  /// instruction pill survives. Editing text never detaches the pill.
  void setDraft(
    String key,
    String text, {
    String? agentId,
    String? groupFamilyId,
    bool notify = false,
  }) {
    final keys = _keysFor(
      key: key,
      agentId: agentId,
      groupFamilyId: groupFamilyId,
    );
    if (keys.isEmpty) return;

    final trimmed = text.trimRight();
    if (trimmed.isEmpty) {
      _clearTextKeys(keys);
      if (notify) notifyListeners();
      _persistNow();
      return;
    }

    var changed = false;
    final now = DateTime.now();
    for (final k in keys) {
      if (_drafts[k] == text) continue;
      _drafts[k] = text;
      _updatedAt[k] = now;
      changed = true;
    }
    if (!changed) return;
    if (notify) notifyListeners();
    _schedulePersist();
  }

  /// 挂上 / 替换指令胶囊，不动已有草稿、附件或引用回复。
  void attachInstruction(
    String key,
    AttachedInstruction instruction, {
    String? agentId,
    String? groupFamilyId,
    bool notify = true,
  }) {
    final keys = _keysFor(
      key: key,
      agentId: agentId,
      groupFamilyId: groupFamilyId,
    );
    if (keys.isEmpty) return;
    final now = DateTime.now();
    if (_isListAliasKey(key)) {
      // channelId 还没解析出来：这枚胶囊归当前会话，等 [migrate] 带到频道。
      _unassignedPillKeys.add(key);
    } else {
      _unassignedPillKeys.remove(key);
    }
    for (final k in keys) {
      // 别名上「未落频道」的胶囊属于另一条会话，当前的挂 / 删 / 改不能碰。
      if (_foreignUnassignedPill(k, key)) continue;
      // 胶囊只属于这条会话（channel id）。列表别名只记时间戳让会话列表
      // 把未发送草稿排前，绝不存胶囊副本：否则切 session 时别名上的副本
      // 会被误当成「新草稿」灌进另一条会话的输入框。
      if (k != key && _isListAliasKey(k)) {
        // 同时清掉旧版本可能残留在别名上的胶囊。
        _attachedInstructions.remove(k);
        _unassignedPillKeys.remove(k);
      } else {
        _attachedInstructions[k] = instruction;
      }
      _updatedAt[k] = now;
    }
    if (notify) notifyListeners();
    _schedulePersist();
  }

  /// 点胶囊 `×`：只移除指令，保留用户已经敲好的补充说明。
  void removeAttachedInstruction(
    String key, {
    String? agentId,
    String? groupFamilyId,
    bool notify = true,
  }) {
    final keys = _keysFor(
      key: key,
      agentId: agentId,
      groupFamilyId: groupFamilyId,
    );
    if (keys.isEmpty) return;
    for (final k in keys) {
      if (_foreignUnassignedPill(k, key)) continue;
      _attachedInstructions.remove(k);
      _unassignedPillKeys.remove(k);
      if (_drafts[k]?.isEmpty ?? true) _updatedAt.remove(k);
    }
    if (notify) notifyListeners();
    _schedulePersist();
  }

  /// 内联变量表单一改动就写回胶囊；发送时再展开正文快照。
  void updateInstructionVariables(
    String key,
    Map<String, String> variables, {
    String? agentId,
    String? groupFamilyId,
    bool notify = false,
  }) {
    final keys = _keysFor(
      key: key,
      agentId: agentId,
      groupFamilyId: groupFamilyId,
    );
    if (keys.isEmpty) return;
    var changed = false;
    for (final k in keys) {
      // 别把当前会话的变量写进另一条会话尚未落频道的胶囊。
      if (_foreignUnassignedPill(k, key)) continue;
      final attached = _attachedInstructions[k];
      if (attached == null) continue;
      _attachedInstructions[k] = attached.copyWith(
        variables: Map<String, String>.from(variables),
      );
      _updatedAt[k] = DateTime.now();
      changed = true;
    }
    if (!changed) return;
    if (notify) notifyListeners();
    _schedulePersist();
  }

  /// Removes drafts for [key] and optional list aliases.
  void clearDraft(
    String key, {
    String? agentId,
    String? groupFamilyId,
    bool notify = true,
  }) {
    final keys = _keysFor(
      key: key,
      agentId: agentId,
      groupFamilyId: groupFamilyId,
    );
    if (keys.isEmpty) return;
    _removeKeys(keys, primaryKey: key);
    if (notify) notifyListeners();
    _persistNow();
  }

  /// 列表别名（`agent:` / `group:`）是不是另一条会话草稿的镜像。
  bool listAliasMirrorsAnotherChannel(
    String aliasKey, {
    required String channelId,
  }) {
    final text = getDraft(aliasKey);
    if (text.isEmpty) return false;
    for (final entry in _drafts.entries) {
      final key = entry.key;
      if (key == aliasKey || key == channelId) continue;
      if (_isListAliasKey(key)) continue;
      if (entry.value == text) return true;
    }
    return false;
  }

  /// 丢掉列表别名上的胶囊与「未落频道」标记；别名只保留文本镜像与时间戳。
  void _scrubAliasPill(String key) {
    if (!_isListAliasKey(key)) return;
    _attachedInstructions.remove(key);
    _unassignedPillKeys.remove(key);
  }

  /// Copies a draft from [fromKey] to [toKey] when the conversation identity
  /// resolves. Keeps [toKey]'s existing draft if both exist.
  ///
  /// [carryPill] 只对「本页 channelId 刚解析出来」的迁移为 true；会话列表
  /// 恢复草稿时会传 false，避免把另一条会话尚未落频道的胶囊抢过来。
  void migrate({
    required String fromKey,
    required String toKey,
    bool carryPill = true,
  }) {
    if (fromKey.isEmpty || toKey.isEmpty || fromKey == toKey) return;
    final isAlias = _isListAliasKey(fromKey);
    final textIsMirror = isAlias &&
        listAliasMirrorsAnotherChannel(fromKey, channelId: toKey);
    final fromDraft = _drafts[fromKey];
    final fromAt = _updatedAt[fromKey];
    // 别名上的胶囊只有「channelId 未解析时挂上的那一枚」归本次迁移；
    // 其余（旧版本落盘的镜像、别的会话的副本）一律不搬。绝不按内容比对
    // 猜归属：同一条公共指令可以同时挂在两条会话上。
    final pillOwnedByFromKey = !isAlias ||
        (carryPill && _unassignedPillKeys.contains(fromKey));
    final fromAttached = pillOwnedByFromKey
        ? _attachedInstructions[fromKey]
        : null;
    final hadAliasPill = isAlias && _attachedInstructions.containsKey(fromKey);
    if (carryPill) _scrubAliasPill(fromKey);

    // 文本是别的会话的镜像时只跳过文本，不能把本会话刚挂的胶囊一起丢掉。
    final String? textToCopy =
        (!textIsMirror && fromDraft != null && fromDraft.isNotEmpty)
            ? fromDraft
            : null;
    if (textToCopy == null && fromAttached == null) {
      if (hadAliasPill) _persistNow();
      return;
    }

    final existing = _drafts[toKey];
    if (textToCopy != null && (existing == null || existing.isEmpty)) {
      _drafts[toKey] = textToCopy;
      if (fromAt != null) _updatedAt[toKey] = fromAt;
    }
    if (fromAttached != null && _attachedInstructions[toKey] == null) {
      _attachedInstructions[toKey] = fromAttached;
      if (fromAt != null) _updatedAt[toKey] = fromAt;
    }

    // Drop only non-list keys (e.g. a temporary key). Keep aliases.
    if (!isAlias) {
      _drafts.remove(fromKey);
      _updatedAt.remove(fromKey);
      _attachedInstructions.remove(fromKey);
      _unassignedPillKeys.remove(fromKey);
    }
    _persistNow();
  }

  /// Notifies listeners (conversation list) that drafts changed.
  void publish() => notifyListeners();

  /// Builds a stable draft key. Prefers [channelId], else `agent:<agentId>`.
  static String? keyFor({String? channelId, String? agentId}) {
    if (channelId != null && channelId.isNotEmpty) return channelId;
    if (agentId != null && agentId.isNotEmpty) return agentListKey(agentId);
    return null;
  }

  static String agentListKey(String agentId) => 'agent:$agentId';

  static String groupListKey(String groupFamilyId) => 'group:$groupFamilyId';

  static bool _isListAliasKey(String key) =>
      key.startsWith('agent:') || key.startsWith('group:');

  Set<String> _keysFor({
    required String key,
    String? agentId,
    String? groupFamilyId,
  }) {
    return {
      if (key.isNotEmpty) key,
      if (agentId != null && agentId.isNotEmpty) agentListKey(agentId),
      if (groupFamilyId != null && groupFamilyId.isNotEmpty)
        groupListKey(groupFamilyId),
    };
  }

  /// 别名上「未落频道」的胶囊属于另一条会话（channelId 还没解析）。
  /// 当前会话的挂 / 删 / 改 / 清空都不能顺手把它擦掉或改掉。
  bool _foreignUnassignedPill(String k, String primaryKey) =>
      k != primaryKey &&
      _isListAliasKey(k) &&
      _unassignedPillKeys.contains(k);

  void _removeKeys(Set<String> keys, {String? primaryKey}) {
    for (final k in keys) {
      _drafts.remove(k);
      // 另一条会话未落频道的胶囊还在别名上：文本清掉，胶囊与时间戳留着。
      if (primaryKey != null && _foreignUnassignedPill(k, primaryKey)) {
        continue;
      }
      _updatedAt.remove(k);
      _attachedInstructions.remove(k);
      _unassignedPillKeys.remove(k);
    }
  }

  void _clearTextKeys(Set<String> keys) {
    for (final k in keys) {
      _drafts.remove(k);
      if (_attachedInstructions[k] == null) _updatedAt.remove(k);
    }
  }

  /// 把尚未落盘的草稿立刻写入。离开会话或退到后台时调用。
  Future<void> flush() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (!_persistPending) return Future<void>.value();
    _persistPending = false;
    return _writeDrafts();
  }

  void _schedulePersist() {
    _persistPending = true;
    _persistTimer?.cancel();
    _persistTimer = Timer(_persistDelay, () {
      _persistTimer = null;
      if (!_persistPending) return;
      _persistPending = false;
      unawaited(_writeDrafts());
    });
  }

  void _persistNow() {
    _persistPending = true;
    unawaited(flush());
  }

  Future<void> _writeDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _scopedStorageKey,
        jsonEncode({
          'drafts': _drafts,
          'attached_instructions': {
            for (final e in _attachedInstructions.entries)
              e.key: e.value.toJson(),
          },
          'unassigned_pill_keys': _unassignedPillKeys.toList(),
          'updatedAt': {
            for (final e in _updatedAt.entries)
              e.key: e.value.toIso8601String(),
          },
        }),
      );
    } catch (_) {
      // Best-effort — in-memory draft still works for this session.
    }
  }
}
