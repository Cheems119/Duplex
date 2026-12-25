part of 'history.dart';

class _NoteAction extends ConsumerWidget {
  const _NoteAction(
    this.record, {
    this.selecting = false,
    this.iconOnly = false,
  });
  final Snapshot record;
  final bool selecting, iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final empty = record.note.isEmpty;
    final label = empty ? l.addHistoryNote : l.editHistoryNote;
    Future<void> edit() async {
      final engine = ref.read(engineProvider)!;
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        animationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => _NoteDialog(record, engine),
      );
      if (saved == true && context.mounted) {
        ref.invalidate(_details(record.id));
        ref.invalidate(_history);
      }
    }

    if (iconOnly) {
      return IconButton(
        tooltip: label,
        onPressed: edit,
        icon: const Icon(Symbols.edit_rounded),
      );
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(record.note, style: context.type.bodyMedium),
      onTap: selecting ? null : edit,
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog(this.record, this.engine);
  final Snapshot record;
  final IperfEngine engine;
  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final controller = TextEditingController(text: widget.record.note);
  bool saving = false, failed = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    final note = controller.text.trim();
    if (note == widget.record.note) return Navigator.pop(context);
    setState(() => saving = true);
    try {
      await widget.engine.setHistoryNote(widget.record.id, note);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        scrollable: true,
        title: Text(l.historyNote),
        content: SizedBox(
          width: 420,
          child: TextField(
            autofocus: true,
            controller: controller,
            readOnly: saving,
            maxLength: 200,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: l.addHistoryNote,
              errorText: failed ? l.noteSaveFailed : null,
              errorMaxLines: 5,
              suffixIcon: IconButton(
                tooltip: l.clearHistoryNote,
                onPressed: saving ? null : controller.clear,
                icon: const Icon(Symbols.close_rounded),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          FilledButton(onPressed: saving ? null : save, child: Text(l.save)),
        ],
      ),
    );
  }
}
