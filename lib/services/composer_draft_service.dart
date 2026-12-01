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

      // 旧标记：只留标题、没有正文；迁移到新地图后不再写回旧键。
      final legacyRaw = decoded['instructions'];
      if (legacyRaw is Map) {
        hadLegacyMarker = legacyRaw.isNotEmpty;
        for (final entry in legacyRaw.entries) {
          final key = entry.key?.toString();
          final title = entry.value?.toString();
          if (key == null ||
              key.isEmpty ||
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
    for (final k in keys) {
      _attachedInstructions[k] = instruction;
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
      _attachedInstructions.remove(k);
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
    _removeKeys(keys);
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

  /// Copies a draft from [fromKey] to [toKey] when the conversation identity
  /// resolves. Keeps [toKey]'s existing draft if both exist.
  void migrate({required String fromKey, required String toKey}) {
    if (fromKey.isEmpty || toKey.isEmpty || fromKey == toKey) return;
    if (_isListAliasKey(fromKey) &&
        listAliasMirrorsAnotherChannel(fromKey, channelId: toKey)) {
      return;
    }
    final fromDraft = _drafts[fromKey];
    final fromAt = _updatedAt[fromKey];
    final fromAttached = _attachedInstructions[fromKey];
    if ((fromDraft == null || fromDraft.isEmpty) && fromAttached == null) {
      return;
    }

    final existing = _drafts[toKey];
    if ((existing == null || existing.isEmpty) &&
        fromDraft != null &&
        fromDraft.isNotEmpty) {
      _drafts[toKey] = fromDraft;
      if (fromAt != null) _updatedAt[toKey] = fromAt;
    }
    if (fromAttached != null && _attachedInstructions[toKey] == null) {
      _attachedInstructions[toKey] = fromAttached;
      if (fromAt != null) _updatedAt[toKey] = fromAt;
    }

    // Drop only non-list keys (e.g. a temporary key). Keep aliases.
    if (!_isListAliasKey(fromKey)) {
      _drafts.remove(fromKey);
      _updatedAt.remove(fromKey);
      _attachedInstructions.remove(fromKey);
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

  void _removeKeys(Set<String> keys) {
    for (final k in keys) {
      _drafts.remove(k);
      _updatedAt.remove(k);
      _attachedInstructions.remove(k);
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
