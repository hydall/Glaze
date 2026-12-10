import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
// Pinned via dependency_overrides to keep Windows builds green; see docs/BUILD_NOTES.md.
// ignore: depend_on_referenced_packages
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/diagnostics/app_log.dart';
import '../../../../core/services/file_export_service.dart';
import '../../../../shared/widgets/glaze_toast.dart';
import '../../services/prompt_capture_view_service.dart';

/// Getting one captured request off the device as a JSON file, for a bug
/// report.
///
/// The file carries what was sent and what came back together, so whoever
/// reads it has the whole exchange without a second paste. The capture is
/// already sanitized when it is recorded: no API key, no inline images.
///
/// Phones get the system share sheet; desktop has none worth the name, so the
/// file is saved where the user picks instead.
abstract final class RequestShare {
  static const _shareOrigin = Rect.fromLTWH(0, 0, 1, 1);

  static bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static Future<void> share(
    BuildContext context,
    PromptCaptureView capture,
  ) async {
    final data = const JsonEncoder.withIndent('  ').convert(document(capture));
    final filename = fileName(capture);
    try {
      if (_isDesktop) {
        final saved = await FileExportService.export(
          data: data,
          filename: filename,
          subfolder: 'Requests',
        );
        if (saved.isNotEmpty && context.mounted) {
          GlazeToast.show(context, 'logs_saved_to'.tr(args: [saved]));
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$filename');
      await file.writeAsString(data);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'Glaze $filename',
          sharePositionOrigin: _shareOrigin,
        ),
      );
    } catch (e, st) {
      AppLog.error(e, st, context: 'Sharing request $filename failed');
      if (context.mounted) {
        GlazeToast.show(context, 'requests_share_failed'.tr(), isError: true);
      }
    }
  }

  /// The request as it was captured, and the response: parsed when it is
  /// JSON, as text when it is not (an error page, a stream aggregate).
  @visibleForTesting
  static Map<String, dynamic> document(PromptCaptureView capture) {
    final row = capture.row;
    final raw = capture.responseText;
    Object? response;
    if (raw != null && raw.isNotEmpty) {
      try {
        response = jsonDecode(raw);
      } catch (_) {
        response = raw;
      }
    }
    return {
      'stage': ?row.stage,
      'agentId': ?row.agentId,
      'protocol': ?row.protocol,
      'attempt': ?row.attempt,
      'createdAt': DateTime.fromMillisecondsSinceEpoch(
        row.createdAtMs,
      ).toIso8601String(),
      if (row.truncated) 'truncated': true,
      'request': capture.event,
      'response': ?response,
      'error': ?capture.responseError,
    };
  }

  @visibleForTesting
  static String fileName(PromptCaptureView capture) {
    final time = DateTime.fromMillisecondsSinceEpoch(capture.row.createdAtMs);
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
    final stage = (capture.row.stage ?? 'request').replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '_',
    );
    return 'glaze-request-$stage-$stamp.json';
  }
}
