import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';

Future<void> chooseTarget(
  BuildContext context,
  WidgetRef ref, {
  bool add = false,
}) async {
  final prefs = ref.read(prefsProvider);
  Target? editing;
  final list = [...prefs.targets];
  if (!add && list.isNotEmpty) {
    final choice = await showModalBottomSheet<({Target? target, bool edit})>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                context.l10n.savedTargets,
                style: context.type.titleLarge,
              ),
            ),
            for (final t in list)
              ListTile(
                leading: const Icon(Symbols.router_rounded),
                title: Text(t.name),
                subtitle: Text(t.address),
                selected: t.address == prefs.draft.target?.address,
                onTap: () => Navigator.pop(context, (target: t, edit: false)),
                trailing: IconButton(
                  tooltip: context.l10n.editTarget,
                  onPressed: () =>
                      Navigator.pop(context, (target: t, edit: true)),
                  icon: const Icon(Symbols.edit_rounded),
                ),
              ),
            ListTile(
              leading: const Icon(Symbols.add_rounded),
              title: Text(context.l10n.addTarget),
              onTap: () => Navigator.pop(context, (target: null, edit: true)),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (!choice.edit) {
      changePrefs(
        ref,
        prefs.copy(draft: prefs.draft.copy(target: choice.target)),
      );
      return;
    }
    editing = choice.target;
  }
  final result = await showDialog<Target>(
    context: context,
    builder: (_) => _TargetDialog(editing, prefs.port),
  );
  if (result == null || !context.mounted) return;
  list.removeWhere(
    (t) => t.address == editing?.address || t.address == result.address,
  );
  if (result.port != 0) list.insert(0, result);
  final next = result.port != 0
      ? result
      : prefs.draft.target?.address == editing?.address
      ? list.firstOrNull
      : prefs.draft.target;
  changePrefs(
    ref,
    prefs.copy(targets: list, draft: prefs.draft.withTarget(next)),
  );
}

class _TargetDialog extends StatefulWidget {
  const _TargetDialog(this.target, this.port);
  final Target? target;
  final int port;
  @override
  State<_TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends State<_TargetDialog> {
  final form = GlobalKey<FormState>();
  late String name = widget.target?.name ?? '',
      host = widget.target?.host ?? '',
      port = (widget.target?.port ?? widget.port).toString();
  void save() {
    if (form.currentState!.validate()) {
      Navigator.pop(
        context,
        Target(
          name.trim().isEmpty ? host.trim() : name.trim(),
          host.trim(),
          int.parse(port),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.all(16),
    scrollable: true,
    title: Text(
      widget.target == null ? context.l10n.addTarget : context.l10n.editTarget,
    ),
    content: SizedBox(
      width: 400,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            TextFormField(
              initialValue: name,
              decoration: InputDecoration(
                labelText: context.l10n.optionalDeviceName,
              ),
              textInputAction: TextInputAction.next,
              onChanged: (v) => name = v,
              maxLength: 48,
              buildCounter:
                  (
                    _, {
                    required currentLength,
                    required isFocused,
                    required maxLength,
                  }) => null,
            ),
            TextFormField(
              initialValue: host,
              autofocus: widget.target == null,
              decoration: InputDecoration(
                labelText: context.l10n.hostAddress,
                helperText: context.l10n.hostHint,
                helperMaxLines: 2,
                errorMaxLines: 3,
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              onChanged: (v) => host = v,
              validator: (v) =>
                  validHost(v!.trim()) ? null : context.l10n.hostValidation,
            ),
            TextFormField(
              initialValue: port,
              decoration: InputDecoration(labelText: context.l10n.port),
              keyboardType: TextInputType.number,
              onChanged: (v) => port = v,
              validator: (v) => validInt(v, 65535)
                  ? null
                  : context.l10n.inclusiveRange(65535),
              onFieldSubmitted: (_) => save(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.target != null)
        TextButton(
          onPressed: () => Navigator.pop(context, const Target('', '', 0)),
          child: Text(context.l10n.removeSavedTarget),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.cancel),
      ),
      FilledButton(onPressed: save, child: Text(context.l10n.save)),
    ],
  );
}

bool validInt(String? text, int max) {
  final n = int.tryParse(text ?? '', radix: 10) ?? 0;
  return n >= 1 && n <= max;
}

Future<int?> numberDialog(
  BuildContext context,
  String label,
  int value,
  int max, {
  int min = 1,
}) {
  final form = GlobalKey<FormState>();
  var text = value.toString();
  return showDialog<int>(
    context: context,
    builder: (ctx) {
      void submit() {
        if (form.currentState!.validate()) Navigator.pop(ctx, int.parse(text));
      }

      return AlertDialog(
        scrollable: true,
        title: Text(label),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            initialValue: text,
            keyboardType: TextInputType.number,
            onChanged: (v) => text = v,
            onFieldSubmitted: (_) => submit(),
            validator: (v) {
              final n = int.tryParse(v ?? '', radix: 10);
              if (n != null && n >= min && n <= max) return null;
              return min == 1
                  ? ctx.l10n.inclusiveRange(max)
                  : ctx.l10n.repeatRange(min, max);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(onPressed: submit, child: Text(context.l10n.confirm)),
        ],
      );
    },
  );
}
