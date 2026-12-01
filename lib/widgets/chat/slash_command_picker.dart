/// Slash-command palette — the "/" equivalent of the `@mention` picker.
///
/// Rendered conditionally in [ChatInputArea]'s build() Column above the
/// input field, mirroring the mention picker's visual and interaction
/// style: ListView of selectable rows, keyboard ↑/↓/Enter support driven
/// by the parent's focus node, tap-to-insert.
library;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../models/acp_protocol.dart';
import '../../models/instruction_set.dart';

/// One row in the combined slash palette: command, instruction, or group header.
class SlashPaletteEntry {
  const SlashPaletteEntry._({
    this.command,
    this.instruction,
    this.groupLabel,
  });

  factory SlashPaletteEntry.command(SlashCommandInfo command) =>
      SlashPaletteEntry._(command: command);
  factory SlashPaletteEntry.instruction(InstructionSet instruction) =>
      SlashPaletteEntry._(instruction: instruction);
  factory SlashPaletteEntry.header(String label) =>
      SlashPaletteEntry._(groupLabel: label);

  final SlashCommandInfo? command;
  final InstructionSet? instruction;
  final String? groupLabel;

  bool get isHeader => groupLabel != null;
  bool get isSelectable => command != null || instruction != null;
  String get searchName => command?.name ?? instruction?.name ?? '';
  String? get description => command?.description ?? instruction?.description;

  static List<SlashPaletteEntry> build({
    required List<SlashCommandInfo> commands,
    required List<InstructionSet> instructions,
    required String instructionGroupLabel,
  }) =>
      <SlashPaletteEntry>[
        for (final command in commands) SlashPaletteEntry.command(command),
        if (instructions.isNotEmpty)
          SlashPaletteEntry.header(instructionGroupLabel),
        for (final instruction in instructions)
          SlashPaletteEntry.instruction(instruction),
      ];

  /// 前缀匹配优先，其次名称 / 描述包含；指令行放在命令之后并带分组头。
  static List<SlashPaletteEntry> filter(
    List<SlashPaletteEntry> entries,
    String query, {
    int limit = 20,
  }) {
    final rankedCommands = _rank(
      entries.where((entry) => entry.command != null).toList(),
      query,
    );
    final rankedInstructions = _rank(
      entries.where((entry) => entry.instruction != null).toList(),
      query,
    );
    SlashPaletteEntry? header;
    for (final entry in entries) {
      if (entry.isHeader) {
        header = entry;
        break;
      }
    }
    final result = <SlashPaletteEntry>[];
    final groupHeader = header;
    final hasHeader = groupHeader != null && rankedInstructions.isNotEmpty;
    // 指令分组固定保留配额（至少一半，且至少 header + 1 条指令），
    // 否则命令一多 remaining == 0，整个指令分组连 header 都会被丢掉。
    final instructionQuota = hasHeader
        ? _clampInt(
            _clampInt(1 + rankedInstructions.length, 1, maxInt(2, limit ~/ 2)),
            1,
            limit,
          )
        : 0;
    final commandLimit = maxInt(0, limit - instructionQuota);
    result.addAll(rankedCommands.take(commandLimit));
    if (hasHeader && instructionQuota > 0) {
      result.add(groupHeader);
      result.addAll(rankedInstructions.take(instructionQuota - 1));
    }
    return result;
  }

  static int maxInt(int a, int b) => a > b ? a : b;
  static int _clampInt(int value, int min, int max) =>
      value < min ? min : (value > max ? max : value);

  static List<SlashPaletteEntry> _rank(
    List<SlashPaletteEntry> candidates,
    String query,
  ) {
    final q = query.toLowerCase();
    if (q.isEmpty) return candidates;
    final starts = <SlashPaletteEntry>[];
    final contains = <SlashPaletteEntry>[];
    for (final entry in candidates) {
      final name = entry.searchName.toLowerCase();
      if (name.startsWith(q)) {
        starts.add(entry);
      } else if (name.contains(q) ||
          (entry.description?.toLowerCase().contains(q) ?? false)) {
        contains.add(entry);
      }
    }
    return <SlashPaletteEntry>[...starts, ...contains];
  }

  static int firstSelectable(List<SlashPaletteEntry> entries) {
    for (var index = 0; index < entries.length; index++) {
      if (entries[index].isSelectable) return index;
    }
    return 0;
  }

  /// 键盘上下移动时跳过分组头。
  static int nextSelectable(
    List<SlashPaletteEntry> entries,
    int current,
    int step,
  ) {
    if (entries.isEmpty) return 0;
    var index = current;
    for (var attempt = 0; attempt < entries.length; attempt++) {
      index = (index + step + entries.length) % entries.length;
      if (entries[index].isSelectable) return index;
    }
    return current;
  }
}

class SlashCommandPicker extends StatefulWidget {
  final List<SlashCommandInfo> commands;
  final String query;
  final int selectedIndex;
  final ValueChanged<SlashCommandInfo> onSelect;
  final ValueChanged<int> onHover;
  final ScrollController? scrollController;

  /// 提供时渲染「引擎命令 + 指令」混合面板；不提供则保持旧命令面板行为。
  final List<SlashPaletteEntry>? entries;
  final ValueChanged<SlashPaletteEntry>? onSelectEntry;

  const SlashCommandPicker({
    super.key,
    required this.commands,
    required this.query,
    required this.selectedIndex,
    required this.onSelect,
    required this.onHover,
    this.scrollController,
    this.entries,
    this.onSelectEntry,
  });

  /// Filter by prefix-then-contains on name, contains on description.
  /// Returns at most 20 entries so the list stays pageable.
  static List<SlashCommandInfo> filter(
    List<SlashCommandInfo> commands,
    String query,
  ) {
    final q = query.toLowerCase();
    if (q.isEmpty) return commands.take(20).toList(growable: false);
    final starts = <SlashCommandInfo>[];
    final contains = <SlashCommandInfo>[];
    for (final c in commands) {
      final name = c.name.toLowerCase();
      if (name.startsWith(q)) {
        starts.add(c);
      } else if (name.contains(q) ||
          (c.description?.toLowerCase().contains(q) ?? false)) {
        contains.add(c);
      }
    }
    return [...starts, ...contains].take(20).toList(growable: false);
  }

  @override
  State<SlashCommandPicker> createState() => _SlashCommandPickerState();
}

class _SlashCommandPickerState extends State<SlashCommandPicker> {
  static const _itemHeight = 52.0;
  static const _maxListHeight = 220.0;

  int _previousSelectedIndex = 0;

  @override
  void didUpdateWidget(SlashCommandPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query ||
        oldWidget.commands != widget.commands) {
      _scheduleJumpTo(0);
    }
    if (widget.selectedIndex != oldWidget.selectedIndex) {
      _previousSelectedIndex = oldWidget.selectedIndex;
      _scheduleScrollToSelected();
    }
  }

  void _scheduleJumpTo(double offset) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = widget.scrollController;
      if (controller == null || !controller.hasClients) return;
      controller.jumpTo(offset.clamp(0.0, controller.position.maxScrollExtent));
    });
  }

  void _scheduleScrollToSelected() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToSelected();
    });
  }

  /// Scroll only when the selection would leave the viewport — the
  /// highlight moves within the visible window; the list shifts by one
  /// row only at the top/bottom edge.
  void _scrollToSelected() {
    final controller = widget.scrollController;
    if (controller == null || !controller.hasClients) return;

    final filtered = widget.entries == null
        ? SlashCommandPicker.filter(widget.commands, widget.query)
        : SlashPaletteEntry.filter(widget.entries!, widget.query);
    final from = _previousSelectedIndex;
    final to = widget.selectedIndex;
    final length = filtered.length;
    if (length == 0) return;

    final position = controller.position;

    // Wrap-around jumps to the opposite end of the list.
    if (length > 1 && from == length - 1 && to == 0) {
      _animateScroll(0);
      return;
    }
    if (length > 1 && from == 0 && to == length - 1) {
      _animateScroll(position.maxScrollExtent);
      return;
    }

    final itemTop = to * _itemHeight;
    final itemBottom = itemTop + _itemHeight;
    final viewportTop = controller.offset;
    final viewportBottom = viewportTop + position.viewportDimension;

    double? target;
    if (to > from) {
      if (itemBottom > viewportBottom) {
        target = itemBottom - position.viewportDimension;
      }
    } else if (to < from) {
      if (itemTop < viewportTop) {
        target = itemTop;
      }
    }

    if (target != null) {
      _animateScroll(target);
    }
  }

  void _animateScroll(double offset) {
    final controller = widget.scrollController;
    if (controller == null || !controller.hasClients) return;
    controller.animateTo(
      offset.clamp(0.0, controller.position.maxScrollExtent),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final filtered = entries == null
        ? null
        : SlashPaletteEntry.filter(entries, widget.query);
    final commands = filtered == null
        ? SlashCommandPicker.filter(widget.commands, widget.query)
        : const <SlashCommandInfo>[];
    final rowCount = filtered?.length ?? commands.length;
    if (rowCount == 0) return const SizedBox.shrink();

    final listHeight =
        (rowCount * _itemHeight).clamp(0.0, _maxListHeight);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SizedBox(
        height: listHeight,
        child: ListView.builder(
          controller: widget.scrollController,
          padding: EdgeInsets.zero,
          itemExtent: _itemHeight,
          itemCount: rowCount,
          itemBuilder: (context, index) {
            final isSelected = index == widget.selectedIndex;
            if (filtered != null) {
              return _entryRow(context, filtered[index], isSelected, index);
            }
            return _commandRow(context, commands[index], isSelected, index);
          },
        ),
      ),
    );
  }

  Widget _entryRow(
    BuildContext context,
    SlashPaletteEntry entry,
    bool isSelected,
    int index,
  ) {
    if (entry.isHeader) {
      return Container(
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Text(
          entry.groupLabel!,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final command = entry.command;
    final instruction = entry.instruction;
    if (command != null) {
      return _commandRow(context, command, isSelected, index);
    }
    return MouseRegion(
      onEnter: (_) => widget.onHover(index),
      child: Material(
        color: isSelected
            ? Theme.of(context).primaryColor.withValues(alpha: 0.08)
            : Colors.transparent,
        child: InkWell(
          onTap: () => widget.onSelectEntry?.call(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.push_pin_outlined, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        instruction!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (instruction.description?.isNotEmpty == true)
                        Text(
                          instruction.description!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _commandRow(
    BuildContext context,
    SlashCommandInfo cmd,
    bool isSelected,
    int index,
  ) {
    return MouseRegion(
      onEnter: (_) => widget.onHover(index),
      child: Material(
        color: isSelected
            ? Theme.of(context).primaryColor.withValues(alpha: 0.08)
            : Colors.transparent,
        child: InkWell(
          onTap: () {
            if (widget.entries != null) {
              widget.onSelectEntry?.call(SlashPaletteEntry.command(cmd));
            } else {
              widget.onSelect(cmd);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '/${cmd.name}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).primaryColor,
                                fontFamily: 'monospace',
                              ),
                            ),
                            if (cmd.argumentHint != null)
                              TextSpan(
                                text: '  ${cmd.argumentHint}',
                                style: TextStyle(
                                  color: Colors.grey[500],
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (cmd.description != null)
                        Text(
                          cmd.description!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                if (cmd.scope != null) ...[
                  const SizedBox(width: 8),
                  _ScopeBadge(scope: cmd.scope!),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScopeBadge extends StatelessWidget {
  final CommandScope scope;

  const _ScopeBadge({required this.scope});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (scope) {
      CommandScope.project => ('project', Colors.blueGrey),
      CommandScope.user => ('user', Colors.teal),
      CommandScope.builtin => ('builtin', Colors.deepPurple),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
