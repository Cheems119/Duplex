import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models.dart';
import '../data/report.dart';
import '../data/report_files.dart';
import '../data/session.dart';
import '../design/report_card.dart';
import '../design/symbols.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';

final reportFilesProvider = Provider<ReportFiles>((_) => const ReportFiles());

Future<void> showReport(
  BuildContext context,
  List<Snapshot> records, {
  bool? compareDown,
  bool exportOnly = false,
}) async {
  if (records.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.shareEmpty)));
    return;
  }
  final saved = await showDialog<bool>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) =>
        _ShareDialog(List.unmodifiable(records), compareDown, exportOnly),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.exportSuccess)));
  }
}

class ShareButton extends StatelessWidget {
  const ShareButton(this.record, {super.key});
  final Snapshot record;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.shareResults,
    icon: const Icon(Symbols.share_rounded),
    onPressed: () => showReport(context, [record]),
  );
}

class _ShareDialog extends ConsumerStatefulWidget {
  const _ShareDialog(this.records, this.compareDown, this.exportOnly);
  final List<Snapshot> records;
  final bool? compareDown;
  final bool exportOnly;
  @override
  ConsumerState<_ShareDialog> createState() => _ShareDialogState();
}

enum _Action { copy, save, send }

class _ShareDialogState extends ConsumerState<_ShareDialog> {
  final card = GlobalKey();
  late ReportFormat format = widget.exportOnly
      ? ReportFormat.csv
      : ReportFormat.summary;
  bool target = false, notes = false, busy = false;
  String? error;
  ResultReport report(List<Snapshot> entries) => ResultReport(
    entries,
    compareDown: widget.compareDown,
    includeTarget: target,
    includeNotes: notes,
  );

  Future<Uint8List?> _picture(ReportFiles files, bool copy) async {
    await precacheImage(ReportCard.logo, context);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary =
        card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.5);
    try {
      final bytes = (await image.toByteData(
        format: copy ? ui.ImageByteFormat.rawRgba : ui.ImageByteFormat.png,
      ))!;
      final data = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      if (!copy) return data;
      if (!await files.copyImage(image.width, image.height, data)) {
        throw StateError('clipboard');
      }
      return null;
    } finally {
      image.dispose();
    }
  }

  Future<void> _run(_Action action) async {
    if (busy) return;
    final files = ref.read(reportFilesProvider);
    final l = context.l10n;
    final copy = action == _Action.copy;
    final send = action == _Action.send;
    setState(() {
      busy = true;
      error = null;
    });
    var reading = false;
    try {
      var entries = widget.records;
      if (widget.exportOnly) {
        // History pages contain summaries only. Freeze IDs and resolve all
        // measurements before opening a picker, never export a partial batch.
        reading = true;
        final engine = ref.read(engineProvider)!;
        final full = <Snapshot>[];
        for (final item in entries) {
          final detail = await engine.result(item.id);
          if (!mounted) return;
          if (detail.id != item.id) throw StateError('record changed');
          full.add(detail);
        }
        entries = full;
        reading = false;
      }
      final data = report(entries);
      if (copy) {
        if (format == ReportFormat.summary) {
          await Clipboard.setData(ClipboardData(text: data.summary(l)));
        } else {
          await _picture(files, true);
        }
        if (!mounted) return;
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.copied)));
        return;
      }
      final bool completed;
      if (send && format == ReportFormat.summary) {
        completed = await files.sendText(data.summary(l));
      } else {
        final bytes = switch (format) {
          ReportFormat.csv => data.csvBytes(),
          ReportFormat.json => data.jsonBytes(),
          ReportFormat.summary => utf8.encode(data.summary(l)),
          ReportFormat.image => await _picture(files, false),
        };
        if (!mounted || bytes == null) return;
        completed = await files.write(format, bytes, send: send);
      }
      if (completed && mounted) Navigator.pop(context, !send);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = reading
              ? l.detailsReadFailed
              : copy
              ? l.copyFailed
              : send
              ? l.shareError
              : l.exportError,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    final files = ref.watch(reportFilesProvider);
    // Launching Android's document picker or chooser pauses the activity.
    final blocked =
        files.canSend &&
        (ref.watch(serverActive) ||
            ref.watch(currentProvider.select((s) => s.stage.active)));
    final data = report(widget.records);
    final summary = format == ReportFormat.summary;
    final image = format == ReportFormat.image;
    final canCopy = summary || image && files.canCopyImage;
    final canWrite = !busy && !blocked;
    final options = <ReportFormat, String>{
      if (!widget.exportOnly) ...{
        ReportFormat.summary: l.shareText,
        ReportFormat.image: l.sharePicture,
      },
      ReportFormat.csv: 'CSV',
      ReportFormat.json: 'JSON',
    };
    Widget option(bool value, String label, ValueChanged<bool> change) =>
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: context.type.bodyMedium),
          value: value,
          onChanged: busy
              ? null
              : (v) => setState(() {
                  change(v!);
                  error = null;
                }),
        );
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.exportOnly ? l.exportRecords : l.shareInfo,
                        style: context.type.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: l.cancel,
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Symbols.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final entry in options.entries)
                      ChoiceChip(
                        shape: const StadiumBorder(),
                        label: Text(entry.value),
                        showCheckmark: false,
                        selected: format == entry.key,
                        onSelected: busy
                            ? null
                            : (_) => setState(() {
                                format = entry.key;
                                error = null;
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (image)
                  // Reserve room for the privacy controls and actions. The
                  // preview scales, the exported boundary stays 1080 px wide.
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: (MediaQuery.sizeOf(context).height - 390)
                            .clamp(320.0, 660.0),
                      ),
                      child: ClipRRect(
                        borderRadius: groupRadius,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: RepaintBoundary(
                            key: card,
                            child: MediaQuery.withNoTextScaling(
                              child: ReportCard(data),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: groupRadius,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: summary
                          ? SelectableText(
                              data.summary(l),
                              style: context.type.bodyMedium?.copyWith(
                                height: 1.55,
                                fontFeatures: numbers,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [
                                Text(
                                  l.historyCount(widget.records.length),
                                  style: context.type.titleMedium,
                                ),
                                Text(
                                  format == ReportFormat.csv
                                      ? l.shareCsvHint
                                      : l.shareJsonHint,
                                ),
                                if (data.comparing) Text(l.shareFull),
                              ],
                            ),
                    ),
                  ),
                const SizedBox(height: 8),
                option(target, l.shareTarget, (v) => target = v),
                if (widget.records.any((s) => s.note.isNotEmpty))
                  option(notes, l.shareNotes, (v) => notes = v),
                if (blocked)
                  Text(l.shareBlocked, style: context.type.bodySmall),
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(error!, style: TextStyle(color: c.error)),
                  ),
                const SizedBox(height: 10),
                if (busy)
                  Semantics(liveRegion: true, child: Text(l.exportBusy))
                else
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (canCopy)
                        TextButton.icon(
                          onPressed: () => _run(_Action.copy),
                          icon: const Icon(Symbols.content_copy_rounded),
                          label: Text(image ? l.copyPicture : l.shareCopy),
                        ),
                      if (files.canSend) ...[
                        TextButton(
                          onPressed: canWrite ? () => _run(_Action.save) : null,
                          child: Text(l.exportSave),
                        ),
                        FilledButton.icon(
                          onPressed: canWrite ? () => _run(_Action.send) : null,
                          icon: const Icon(Symbols.share_rounded),
                          label: Text(l.shareAction),
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: canWrite ? () => _run(_Action.save) : null,
                          icon: const Icon(Symbols.save_rounded),
                          label: Text(l.exportSave),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
