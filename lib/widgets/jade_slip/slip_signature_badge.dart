import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// 稳定 key：测试直接把徽标挂进页面时用它找。
const Key slipSignatureBadgeKey = ValueKey<String>('jade-slip-signature-badge');

/// 同一页可能出现多个 She 代记标记，按对象 id 生成不重复的稳定 key。
Key slipSignatureBadgeKeyFor(String seed) =>
    ValueKey<String>('jade-slip-signature-$seed');

/// She 以代理身份代记、人还没确认时的签名标记。
class SlipSignatureBadge extends StatelessWidget {
  const SlipSignatureBadge({super.key = slipSignatureBadgeKey});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.pending_actions_outlined,
              size: 12, color: scheme.onTertiaryContainer),
          const SizedBox(width: 3),
          Text(
            AppLocalizations.of(context).jadeSlip_sheProxyPending,
            style: theme.textTheme.labelSmall
                ?.copyWith(color: scheme.onTertiaryContainer),
          ),
        ],
      ),
    );
  }
}
