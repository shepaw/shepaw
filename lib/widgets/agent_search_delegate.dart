import 'package:flutter/material.dart';
import '../config/product_features.dart';
import '../models/agent.dart';
import '../models/channel.dart';
import '../l10n/app_localizations.dart';
import '../peer/services/peer_storage_service.dart';
import '../services/local_database_service.dart';
import '../services/message_search_service.dart';
import '../theme/app_theme.dart';
import 'avatar_image.dart';
import 'shepaw_search_page.dart';

/// Describes a search result selection so the caller can navigate using its own
/// standard flow (mark-as-read, resolve active channel, etc.).
class SearchSelection {
  final Agent? agent;
  final Channel? channel;
  final String? messageChannelId;
  final String? messageChannelName;
  final String? highlightMessageId;

  /// P2P 配对设备 ID（用于跳转到设备聊天）
  final String? peerId;

  const SearchSelection({
    this.agent,
    this.channel,
    this.messageChannelId,
    this.messageChannelName,
    this.highlightMessageId,
    this.peerId,
  });
}

/// Global search delegate - searches agents, channels, and chat messages
class AgentSearchDelegate extends SearchDelegate<Agent?> {
  final List<Agent> agents;
  final LocalDatabaseService databaseService;
  final MessageSearchService messageSearchService;

  /// Called when the user taps a search result. The caller is responsible for
  /// navigating to the chat screen using its standard flow.
  final void Function(SearchSelection selection)? onResultSelected;

  /// 测试替身。不传时走本地库和消息搜索。
  final Future<List<Channel>> Function(String query)? debugSearchChannels;
  final Future<List<MessageSearchResult>> Function(String query)?
  debugSearchMessages;
  final Future<List<PeerMessageSearchResult>> Function(String query)?
  debugSearchPeerMessages;

  AgentSearchDelegate({
    required this.agents,
    required this.databaseService,
    required this.messageSearchService,
    this.onResultSelected,
    this.debugSearchChannels,
    this.debugSearchMessages,
    this.debugSearchPeerMessages,
  }) : super(
         searchFieldStyle: const TextStyle(
           fontSize: 16,
           fontWeight: FontWeight.w400,
         ),
       );

  /// 连续输入时只跑最后一次查询。
  static const Duration _kDebounce = Duration(milliseconds: 250);

  String? _resultQuery;
  Future<_GlobalSearchResults>? _resultFuture;

  /// 同一 query 复用同一个 Future。
  ///
  /// 搜索页每次 rebuild 都会重建 FutureBuilder，而 future 是在 build 里取的：
  /// 不缓存的话每敲一个字符（以及每次无关重建）都会把三路查询重跑一遍。
  Future<_GlobalSearchResults> _searchFor(String searchQuery) {
    final cached = _resultFuture;
    if (cached != null && _resultQuery == searchQuery) return cached;
    _resultQuery = searchQuery;
    return _resultFuture = Future<_GlobalSearchResults>.delayed(
      _kDebounce,
      () => _performSearch(searchQuery),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) => null;

  @override
  Widget buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () {
        popShepawSearch(context, null);
      },
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return _buildSearchResults(context);
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context).search_prompt,
              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }
    return _buildSearchResults(context);
  }

  Widget _buildSearchResults(BuildContext context) {
    if (query.isEmpty) {
      return const SizedBox.shrink();
    }

    // Filter agents locally
    final lowerQuery = query.toLowerCase();
    final agentResults = agents.where((agent) {
      return agent.name.toLowerCase().contains(lowerQuery) ||
          (agent.type?.toLowerCase().contains(lowerQuery) ?? false) ||
          (agent.description?.toLowerCase().contains(lowerQuery) ?? false);
    }).toList();

    // Fetch channels and messages asynchronously
    return FutureBuilder<_GlobalSearchResults>(
      future: _searchFor(query),
      builder: (context, snapshot) {
        final channelResults = snapshot.data?.channels ?? [];
        final messageResults = snapshot.data?.messages ?? [];
        final peerMessageResults = snapshot.data?.peerMessages ?? [];

        final hasAgents = agentResults.isNotEmpty;
        final hasChannels = channelResults.isNotEmpty;
        final hasMessages = messageResults.isNotEmpty;
        final hasPeerMessages =
            ProductFeatures.deviceChatUiEnabled &&
            peerMessageResults.isNotEmpty;

        final l10n = AppLocalizations.of(context);
        if (!hasAgents && !hasChannels && !hasMessages && !hasPeerMessages) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
                const SizedBox(height: 16),
                Text(
                  l10n.search_noResults,
                  style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                ),
              ],
            ),
          );
        }

        return ListView(
          children: [
            if (hasAgents) ...[
              _buildSectionHeader(
                context,
                l10n.search_sectionAgents,
                agentResults.length,
              ),
              ...agentResults.map((agent) => _buildAgentTile(context, agent)),
            ],
            if (hasChannels) ...[
              _buildSectionHeader(
                context,
                l10n.search_sectionGroups,
                channelResults.length,
              ),
              ...channelResults.map(
                (channel) => _buildChannelTile(context, channel),
              ),
            ],
            if (hasMessages) ...[
              _buildSectionHeader(
                context,
                l10n.search_sectionMessages,
                messageResults.length,
              ),
              ...messageResults.map(
                (result) => _buildMessageTile(context, result),
              ),
            ],
            if (hasPeerMessages) ...[
              _buildSectionHeader(
                context,
                l10n.search_sectionPeerMessages,
                peerMessageResults.length,
              ),
              ...peerMessageResults.map(
                (result) => _buildPeerMessageTile(context, result),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<_GlobalSearchResults> _performSearch(String searchQuery) async {
    // 防抖窗口内又输入了新字符：这一轮的结果没人会看，直接放弃。
    if (_resultQuery != searchQuery) return _GlobalSearchResults.empty();

    // 三路数据源互不依赖，串行会把各自的查询时间累加；并行后整体等待时间
    // 接近最慢的一路。每路各自兜底，单路失败不影响其它两路。
    final results = await Future.wait<Object>([
      (debugSearchChannels?.call(searchQuery) ??
              databaseService.searchChannels(searchQuery))
          .catchError((Object _) => <Channel>[]),
      (debugSearchMessages?.call(searchQuery) ??
              messageSearchService.searchMessages(
                query: searchQuery,
                limit: 20,
              ))
          .catchError((Object _) => <MessageSearchResult>[]),
      (debugSearchPeerMessages?.call(searchQuery) ??
              (ProductFeatures.deviceChatUiEnabled
                  ? PeerStorageService().searchMessages(
                      query: searchQuery,
                      limit: 20,
                    )
                  : Future<List<PeerMessageSearchResult>>.value(
                      const <PeerMessageSearchResult>[],
                    )))
          .catchError((Object _) => <PeerMessageSearchResult>[]),
    ]);
    return _GlobalSearchResults(
      channels: results[0] as List<Channel>,
      messages: results[1] as List<MessageSearchResult>,
      peerMessages: results[2] as List<PeerMessageSearchResult>,
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, int count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Colors.grey[50],
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).primaryColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAgentTile(BuildContext context, Agent agent) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: AvatarImage(
          avatar: agent.avatar,
          size: 40,
          borderRadius: 10,
          fallback: Text(
            agent.name.isNotEmpty ? agent.name[0] : 'A',
            style: const TextStyle(fontSize: 20),
          ),
        ),
      ),
      title: Text(agent.name),
      subtitle: Text(
        agent.description ?? agent.type ?? l10n.chat_agentFallbackName,
      ),
      onTap: () {
        popShepawSearch(context, agent);
        onResultSelected?.call(SearchSelection(agent: agent));
      },
    );
  }

  Widget _buildChannelTile(BuildContext context, Channel channel) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(
          channel.isGroup ? Icons.group : Icons.chat_bubble_outline,
          color: AppColors.primaryDark,
          size: 20,
        ),
      ),
      title: Text(channel.name),
      subtitle: Text(
        channel.description ??
            (channel.isGroup
                ? l10n.search_groupFallback
                : l10n.search_chatFallback),
      ),
      onTap: () {
        popShepawSearch(context, null);
        onResultSelected?.call(SearchSelection(channel: channel));
      },
    );
  }

  Widget _buildMessageTile(BuildContext context, MessageSearchResult result) {
    final message = result.message;
    final isMyMessage = message.from.type == 'user';

    return InkWell(
      onTap: () {
        popShepawSearch(context, null);
        onResultSelected?.call(
          SearchSelection(
            messageChannelId: message.channelId,
            messageChannelName: result.channelName,
            highlightMessageId: message.id,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Channel name tag
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    result.channelName.isNotEmpty
                        ? result.channelName
                        : AppLocalizations.of(context).search_unknown,
                    style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                  ),
                ),
                const SizedBox(width: 8),
                // Sender
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: isMyMessage
                        ? Theme.of(context).primaryColor.withOpacity(0.15)
                        : Colors.grey[200],
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    message.senderName.isNotEmpty
                        ? message.senderName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: isMyMessage
                          ? Theme.of(context).primaryColor
                          : Colors.grey[600],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  message.senderName,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: isMyMessage
                        ? Theme.of(context).primaryColor
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  _formatTime(context, message.timestampMs),
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: _buildHighlightedContent(context, message.content),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeerMessageTile(
    BuildContext context,
    PeerMessageSearchResult result,
  ) {
    final message = result.message;

    return InkWell(
      onTap: () {
        popShepawSearch(context, null);
        onResultSelected?.call(
          SearchSelection(
            peerId: message.peerId,
            highlightMessageId: message.id,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    result.peerName.isNotEmpty
                        ? result.peerName
                        : AppLocalizations.of(context).search_unknown,
                    style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                  ),
                ),
                const Spacer(),
                Text(
                  _formatTime(context, message.timestamp),
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: _buildHighlightedContent(context, message.content),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHighlightedContent(BuildContext context, String content) {
    final baseStyle = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    if (query.isEmpty) {
      return Text(
        content,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    // Collapse all whitespace (newlines, tabs, etc.) into single spaces so
    // the match is always visible in the snippet.
    final flat = content.replaceAll(RegExp(r'\s+'), ' ');
    final lowerFlat = flat.toLowerCase();
    final lowerQuery = query.toLowerCase();

    final matchIndex = lowerFlat.indexOf(lowerQuery);
    if (matchIndex == -1) {
      return Text(
        flat,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    // Extract a window of ~40 chars before and after the first match.
    const windowSize = 40;
    final snippetStart = matchIndex > windowSize ? matchIndex - windowSize : 0;
    final matchEnd = matchIndex + query.length;
    final snippetEnd = (matchEnd + windowSize).clamp(0, flat.length);

    final before = flat.substring(snippetStart, matchIndex);
    final match = flat.substring(matchIndex, matchEnd);
    final after = flat.substring(matchEnd, snippetEnd);

    final spans = <TextSpan>[
      if (snippetStart > 0) const TextSpan(text: '...'),
      TextSpan(text: before),
      TextSpan(
        text: match,
        style: TextStyle(
          backgroundColor: Colors.yellow[200],
          fontWeight: FontWeight.w600,
        ),
      ),
      TextSpan(text: after),
      if (snippetEnd < flat.length) const TextSpan(text: '...'),
    ];

    return RichText(
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(style: baseStyle, children: spans),
    );
  }

  String _formatTime(BuildContext context, int timestampMs) {
    final dateTime = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inDays == 0) {
      return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays < 7) {
      // narrowWeekdays 从周日开始，DateTime.weekday 从周一开始。
      final days = MaterialLocalizations.of(context).narrowWeekdays;
      return days[dateTime.weekday % 7];
    } else {
      return '${dateTime.month}/${dateTime.day}';
    }
  }
}

class _GlobalSearchResults {
  final List<Channel> channels;
  final List<MessageSearchResult> messages;
  final List<PeerMessageSearchResult> peerMessages;

  const _GlobalSearchResults({
    required this.channels,
    required this.messages,
    required this.peerMessages,
  });

  factory _GlobalSearchResults.empty() => const _GlobalSearchResults(
    channels: <Channel>[],
    messages: <MessageSearchResult>[],
    peerMessages: <PeerMessageSearchResult>[],
  );
}
