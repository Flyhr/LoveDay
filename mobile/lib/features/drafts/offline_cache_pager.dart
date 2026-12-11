import '../../core/network/api_exception.dart';
import '../diary/diary_models.dart';

/// 整本离线缓存的可重试分页器。
///
/// 429/503 保持同一 cursor 等待 Retry-After 后重发；[isCurrent] 或
/// [waitForRetry] 返回 false 时立即中止，不清理已写入的页。
class OfflineCachePager {
  OfflineCachePager({
    required this.notebookId,
    required this.fetchPage,
    required this.applyPage,
    required this.isCurrent,
    required this.waitForRetry,
  });

  final String notebookId;
  final Future<OfflineEntryPage> Function(String? cursor) fetchPage;
  final Future<void> Function(List<OfflineEntry> entries) applyPage;
  final bool Function() isCurrent;
  final Future<bool> Function(int retryAfterSeconds) waitForRetry;

  /// 完成整本扫描返回 true；被取消或上下文变化返回 false。
  Future<bool> run() async {
    String? cursor;
    String? lastSeenId;
    while (true) {
      if (!isCurrent()) {
        return false;
      }
      final page = await _fetchWithRetry(cursor);
      if (page == null) {
        return false;
      }
      if (!isCurrent()) {
        return false;
      }
      for (final item in page.items) {
        if (item.notebookId != notebookId) {
          throw const FormatException('Offline entry notebook mismatch.');
        }
        if (lastSeenId != null && item.id.compareTo(lastSeenId) <= 0) {
          throw const FormatException('Offline entry order mismatch.');
        }
        lastSeenId = item.id;
      }
      await applyPage(page.items);
      if (!isCurrent()) {
        return false;
      }
      final next = page.nextCursor;
      if (next == null) {
        return true;
      }
      if (page.items.isEmpty) {
        throw const FormatException('Offline page empty before the end.');
      }
      if (next.isEmpty || next == cursor) {
        throw const FormatException('Offline cursor did not advance.');
      }
      cursor = next;
    }
  }

  Future<OfflineEntryPage?> _fetchWithRetry(String? cursor) async {
    while (true) {
      if (!isCurrent()) {
        return null;
      }
      try {
        return await fetchPage(cursor);
      } on ApiException catch (error) {
        final retryable =
            error.code == ApiErrorCode.rateLimited ||
            error.code == ApiErrorCode.serviceUnavailable ||
            error.statusCode == 429 ||
            error.statusCode == 503;
        if (!retryable) {
          rethrow;
        }
        final seconds = error.retryAfterSeconds ?? 1;
        if (!await waitForRetry(seconds < 1 ? 1 : seconds)) {
          return null;
        }
      }
    }
  }
}
