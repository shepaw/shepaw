import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/update_model.dart';
import '../service_locator.dart';
import '../services/logger_service.dart';
import '../services/update_notification_service.dart';
import '../services/update_secure_download.dart';

/// 下载对话框的返回值：只有 [verified] 为 true 才表示下载物已通过
/// size+sha256 校验并登记 pending，调用方才允许关闭外层强制更新对话框。
class UpdateDownloadOutcome {
  const UpdateDownloadOutcome({
    required this.verified,
    this.filePath,
    this.guidance,
    this.error,
  });

  final bool verified;
  final String? filePath;
  final String? guidance;
  final String? error;
}

/// 下载进度对话框：只做进度与结果展示。
///
/// 真正的下载 / 校验 / pending 全部由 [UpdateSecureDownload] 完成；
/// 这里不再调用 `FileDownloadService`（那个服务留给其它业务下载用）。
class UpdateDownloadDialog extends StatefulWidget {
  final UpdateInfo updateInfo;
  final String readyTitle;
  final String readyBody;

  /// 仅供测试注入下载实现；生产缺省走 [UpdateSecureDownload]。
  @visibleForTesting
  final UpdateSecureDownload? downloads;

  const UpdateDownloadDialog({
    super.key,
    required this.updateInfo,
    required this.readyTitle,
    required this.readyBody,
    this.downloads,
  });

  @override
  State<UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<UpdateDownloadDialog> {
  final LoggerService _logger = LoggerService();
  late final UpdateSecureDownload _downloads;
  bool _verified = false;

  DownloadProgress? _progress;
  UpdateDownloadState _state = UpdateDownloadState.downloading;
  String? _error;
  String? _filePath;
  String? _guidance;
  DateTime? _startTime;
  int? _lastBytesDownloaded;

  @override
  void initState() {
    super.initState();
    _downloads = widget.downloads ?? UpdateSecureDownload();
    _startTime = DateTime.now();
    _startDownload();
  }

  UpdateDownloadOutcome _outcome() => UpdateDownloadOutcome(
        verified: _verified,
        filePath: _filePath,
        guidance: _guidance,
        error: _error,
      );

  Future<void> _startDownload() async {
    setState(() {
      _state = UpdateDownloadState.downloading;
      _error = null;
      _progress = null;
      _filePath = null;
      _guidance = null;
      _verified = false;
      _startTime = DateTime.now();
    });
    try {
      final pending = await _downloads.download(
        widget.updateInfo,
        onProgress: _handleProgress,
      );
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() {
        _state = UpdateDownloadState.completed;
        _verified = true;
        _filePath = pending.path;
        _guidance = UpdateGuidance.forCapability(
          pending.capability,
          l10n.localeName,
          filePath: pending.path,
          downloadUrl: pending.downloadUrl,
        );
      });
      // 通知与 UI 跳转由协调器处理，下载对话框不碰 pending。
      try {
        await getIt<UpdateNotificationService>().notifyReady(
          pending,
          title: widget.readyTitle,
          body: widget.readyBody,
        );
      } catch (e) {
        _logger.warning('notifyReady failed: $e', tag: 'UpdateDownloadDialog');
      }
    } catch (e, stack) {
      _logger.error(
        'Secure download failed',
        tag: 'UpdateDownloadDialog',
        error: e,
        stackTrace: stack,
      );
      if (!mounted) return;
      setState(() {
        _state = UpdateDownloadState.failed;
        _error = e.toString();
      });
    }
  }

  void _handleProgress(int downloaded, int? total) {
    _lastBytesDownloaded = downloaded;
    if (!mounted) return;
    setState(() {
      _progress = DownloadProgress(
        downloadedBytes: downloaded,
        totalBytes: total,
      );
    });
  }

  String _formatDuration(Duration duration) {
    if (duration.inHours > 0) {
      return '${duration.inHours}h ${duration.inMinutes.remainder(60)}m';
    } else if (duration.inMinutes > 0) {
      return '${duration.inMinutes}m ${duration.inSeconds.remainder(60)}s';
    }
    return '${duration.inSeconds}s';
  }

  String _calculateTimeRemaining() {
    if (_progress == null ||
        _progress!.totalBytes == null ||
        _startTime == null ||
        _progress!.percentage == 0) {
      return '--';
    }
    final elapsed = DateTime.now().difference(_startTime!);
    final estimate = elapsed.inMilliseconds / (_progress!.percentage / 100);
    final remaining = (estimate - elapsed.inMilliseconds).toInt();
    if (remaining <= 0) return '0s';
    return _formatDuration(Duration(milliseconds: remaining));
  }

  String _calculateSpeed() {
    if (_startTime == null || _lastBytesDownloaded == null) return '0 KB';
    final elapsed = DateTime.now().difference(_startTime!).inSeconds;
    if (elapsed == 0) return '0 KB';
    return DownloadProgress.formatBytes(
      (_lastBytesDownloaded! / elapsed).toInt(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // R4#2：下载框整个生命周期都不能被系统返回键关掉；关闭只能由下面
    // 的「关闭」按钮显式发起，并把结果作为返回值交给外层调用方。
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            if (_state == UpdateDownloadState.downloading)
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.primary,
                ),
              )
            else if (_state == UpdateDownloadState.completed)
              Icon(Icons.check_circle, color: Colors.green[600], size: 24)
            else
              Icon(Icons.error_outline, color: colorScheme.error, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _state == UpdateDownloadState.downloading
                    ? l10n.update_downloading
                    : _state == UpdateDownloadState.completed
                        ? l10n.update_downloadCompleted
                        : l10n.update_downloadFailed,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.updateInfo.version}+${widget.updateInfo.buildNumber}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.grey[600],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 16),
              if (_state == UpdateDownloadState.downloading &&
                  _progress != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _progress!.percentage / 100,
                    minHeight: 6,
                    backgroundColor: Colors.grey[300],
                    valueColor:
                        AlwaysStoppedAnimation<Color>(colorScheme.primary),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_progress!.percentage}%',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      l10n.update_downloadProgress(
                        DownloadProgress.formatBytes(
                            _progress!.downloadedBytes),
                        _progress!.totalBytes != null
                            ? DownloadProgress.formatBytes(
                                _progress!.totalBytes!)
                            : '?',
                      ),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: Colors.grey[600]),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.speed, size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Text(
                          l10n.update_downloadSpeed(_calculateSpeed()),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Icon(Icons.schedule, size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Text(
                          l10n.update_downloadTimeRemaining(
                              _calculateTimeRemaining()),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  ],
                ),
              ] else if (_state == UpdateDownloadState.completed) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle,
                          color: Colors.green[600], size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.update_downloadComplete(
                            _filePath ?? '',
                          ),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Colors.green[700]),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_guidance != null) ...[
                  const SizedBox(height: 12),
                  SelectableText(
                    _guidance!,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ] else ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withAlpha(77),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.update_downloadFailed,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _error!,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: colorScheme.error),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (_state == UpdateDownloadState.failed)
            TextButton(
              onPressed: _startDownload,
              child: Text(l10n.update_retryDownload),
            ),
          if (_state != UpdateDownloadState.downloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(_outcome()),
              child: Text(l10n.common_close),
            ),
        ],
      ),
    );
  }
}
