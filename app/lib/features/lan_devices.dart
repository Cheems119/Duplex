import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/lan.dart';
import '../data/cooperative.dart';
import 'cooperative.dart';
import '../data/lan_session.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../design/motion.dart';
import '../design/symbols.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';
import 'device_tests.dart';
import 'targets.dart';

class LanDevices extends ConsumerStatefulWidget {
  const LanDevices({super.key});

  @override
  ConsumerState<LanDevices> createState() => _LanDevicesState();
}

class _LanDevicesState extends ConsumerState<LanDevices> {
  final _checked = <String, Target>{};
  late final AppLifecycleListener _lifecycle;
  bool _paused = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: () => setState(() {
        _paused = true;
        _checked.clear();
      }),
      onResume: () {
        if (!_paused) return;
        ref.invalidate(nearbyDevices);
        setState(() => _paused = false);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _use(Target target) {
    final prefs = ref.read(prefsProvider);
    changePrefs(
      ref,
      prefs.copy(
        draft: prefs.draft.copy(target: target),
        targets: [
          target,
          ...prefs.targets.where((t) => t.address != target.address),
        ],
      ),
    );
    ref.read(editingProvider.notifier).state = true;
    Navigator.pop(context);
  }

  Future<void> _run(Config config) async {
    final targets = _checked.values.toList();
    if (targets.isEmpty ||
        _testing ||
        ref.read(serverActive) ||
        ref.read(currentProvider).stage.active) {
      return;
    }
    ref.read(editingProvider.notifier).state = true;
    setState(() {
      _testing = true;
      _checked.clear();
    });
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => DeviceTests(targets: targets, config: config),
      ),
    );
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final prefs = ref.watch(prefsProvider);
    final config = prefs.draft;
    final saved = {for (final t in prefs.targets) t.address: t};
    final browsing = !_paused && !_testing;
    final state = browsing ? ref.watch(nearbyDevices) : null;
    final peers = state?.asData?.value ?? const <LanPeer>[];
    if (browsing) {
      ref.listen(nearbyDevices, (previous, next) {
        final peers = next.asData?.value ?? const <LanPeer>[];
        final advertised = {
          for (final p in previous?.asData?.value ?? const <LanPeer>[])
            '${p.host}:${p.port}': p.name,
        };
        _checked.removeWhere((address, target) {
          final peer = peers
              .where((p) => '${p.host}:${p.port}' == address)
              .firstOrNull;
          return peer?.busy == true ||
              (advertised.containsKey(address) &&
                  advertised[address] != peer?.name);
        });
      });
    }
    final online = <({Target target, bool busy})>[];
    for (final peer in peers) {
      final target = Target(peer.name, peer.host, peer.port);
      online.add((
        target: saved.remove(target.address) ?? target,
        busy: peer.busy,
      ));
    }
    final listening = ref.watch(serverActive);
    final running = ref.watch(currentProvider.select((s) => s.stage.active));
    final errors = [
      for (final target in _checked.values)
        if (config.copy(target: target).connectionError case final error?)
          l.connectionError(error),
    ];
    final warning = listening
        ? l.lanStopFirst
        : running
        ? l.clientTestRunning
        : ref.watch(engineProvider) == null
        ? l.operationFailed
        : errors.firstOrNull;
    final c = context.colors;
    final type = context.type;

    final order = _checked.keys.toList();
    Widget row(Target t, {bool? busy}) {
      final index = order.indexOf(t.address);
      final selected = index >= 0;
      final disabled = busy == true;
      void toggle() => setState(() {
        if (selected) {
          _checked.remove(t.address);
        } else {
          _checked[t.address] = t;
        }
      });
      final status = switch (busy) {
        true => l.lanBusy,
        false => l.ready,
        null => l.lanSaved,
      };
      return Padding(
        key: ValueKey(t.address),
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: selected ? c.secondaryContainer : c.surfaceContainerLow,
          borderRadius: groupRadius,
          child: ListTile(
            shape: const RoundedRectangleBorder(borderRadius: groupRadius),
            contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            enabled: !disabled,
            onTap: disabled
                ? null
                : _checked.isEmpty
                ? () => _use(t)
                : toggle,
            title: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${t.address}  ·  $status'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected && !context.largeText)
                  Text(
                    '${index + 1}',
                    style: type.labelLarge?.copyWith(
                      color: c.primary,
                      fontFeatures: numbers,
                    ),
                  ),
                Checkbox(
                  semanticLabel: t.name,
                  value: selected,
                  onChanged: disabled ? null : (_) => toggle(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l.lanDevices),
        actions: [
          IconButton(
            tooltip: l.addTarget,
            icon: const Icon(Symbols.add_rounded),
            onPressed: () async {
              await chooseTarget(context, ref, add: true);
              if (mounted && ref.read(prefsProvider) != prefs) {
                ref.read(editingProvider.notifier).state = true;
                setState(_checked.clear);
              }
            },
          ),
          IconButton(
            tooltip: l.lanRefresh,
            icon: const Icon(Symbols.refresh_rounded),
            onPressed: () {
              setState(_checked.clear);
              ref.read(cooperativeProvider)?.refresh();
              ref.invalidate(nearbyDevices);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      NearbyDevices(locked: _testing || running),
                      if (online.isEmpty)
                        Container(
                          decoration: BoxDecoration(
                            color: c.surfaceContainerLow,
                            borderRadius: panelRadius,
                          ),
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            spacing: 10,
                            children: [
                              Icon(
                                Symbols.devices_rounded,
                                size: 40,
                                color: c.primary,
                              ),
                              Text(
                                ref.watch(cooperativeProvider) == null
                                    ? l.lanEmpty
                                    : l.nearbyLegacyEmpty,
                                style: type.titleMedium,
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                state?.hasError == true
                                    ? l.lanError
                                    : l.lanHelp,
                                style: type.bodyMedium?.copyWith(
                                  color: c.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Text(l.lanDiscovery, style: type.titleMedium),
                        const SizedBox(height: 12),
                        for (final e in online) row(e.target, busy: e.busy),
                      ],
                      if (saved.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text(l.savedTargets, style: type.titleMedium),
                        const SizedBox(height: 12),
                        for (final t in saved.values) row(t),
                      ],
                      const SizedBox(height: 16),
                      if (saved.isNotEmpty || online.isNotEmpty)
                        Text(
                          _checked.isEmpty ? l.lanHint : l.lanOrder,
                          style: type.bodyMedium?.copyWith(
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      if (warning != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            warning,
                            style: TextStyle(color: c.error),
                          ),
                        ),
                    ],
                  ),
                ),
                MotionReveal(
                  open: _checked.isNotEmpty,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Text(
                          l.testSummary(config),
                          style: type.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        FilledButton.icon(
                          onPressed: warning != null || _checked.isEmpty
                              ? null
                              : () => _run(config),
                          icon: const Icon(FilledSymbols.play_arrow_rounded),
                          label: Text(
                            _checked.length == 1
                                ? l.startTest
                                : '${l.lanBatch} (${_checked.length})',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
