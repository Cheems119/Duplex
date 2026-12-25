import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../data/session.dart';
import '../data/lan.dart';
import '../data/lan_session.dart';
import '../data/models.dart';
import '../design/copy_button.dart';
import '../design/motion.dart';
import '../design/theme.dart';
import 'targets.dart';
import '../l10n/strings.dart';

final _interfaces = FutureProvider<List<String>>((ref) async {
  final result = <String>{};
  for (final interface in await lanInterfaces()) {
    for (final ip in interface.addresses) {
      if (isLanAddress(ip)) result.add(ip.address);
    }
  }
  return [...result, '127.0.0.1'];
});
final _host = StateProvider<String?>((_) => null);
final _port = StateProvider<int>((_) => 5201);

class ServerPage extends ConsumerWidget {
  const ServerPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const settingsGap = 24.0;
    final status = ref.watch(serverProvider).valueOrNull;
    final engine = ref.watch(engineProvider)!;
    final active = status?.active ?? false;
    final busy = ref.watch(currentProvider.select((s) => s.stage.active));
    final addresses = ref.watch(_interfaces).valueOrNull ?? ['127.0.0.1'];
    final choice = ref.watch(_host);
    final selectedHost = addresses.contains(choice) ? choice! : addresses.first;
    final selectedPort = ref.watch(_port);
    final host = active ? status!.host : selectedHost;
    final port = active ? status!.port : selectedPort;
    final address = '$host:$port';
    final c = context.colors;
    final label = switch (status?.status) {
      'starting' => context.l10n.serverStarting,
      'listening' => context.l10n.serverListening,
      'running' => context.l10n.testing,
      'stopping' => context.l10n.stopping,
      'failed' => context.l10n.serverListenFailed,
      _ => context.l10n.serverIdle,
    };
    final rate = status?.bps;
    String speed(double? bps) {
      if (bps == null) return context.l10n.waitingForSamples;
      final unit = bps >= 1e9 ? RateUnit.giga : RateUnit.mega;
      return '${unit.number(bps)} ${unit.label}';
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          children: [
            Text(context.l10n.localServer, style: context.type.headlineSmall),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: c.surfaceContainerLow,
                borderRadius: panelRadius,
              ),
              child: Column(
                spacing: 16,
                children: [
                  Icon(
                    active ? FilledSymbols.dns_rounded : Symbols.dns_rounded,
                    size: 48,
                    color: c.primary,
                  ),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      label,
                      style: context.type.titleMedium?.copyWith(
                        color: status?.status == 'failed'
                            ? c.error
                            : c.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SelectableText(
                    address,
                    textAlign: TextAlign.center,
                    style: context.type.headlineSmall?.copyWith(
                      color: c.primary,
                      fontFeatures: numbers,
                    ),
                  ),
                  CopyButton(
                    text: address,
                    label: context.l10n.copyAddress,
                    showLabel: true,
                  ),
                  if (status?.status == 'running') ...[
                    Text(
                      [
                        status!.peer ?? context.l10n.peer,
                        if (status.protocol.isNotEmpty) status.protocol,
                        if (status.bidir)
                          context.l10n.bidir
                        else
                          status.reverse
                              ? context.l10n.localSending
                              : context.l10n.localReceiving,
                      ].join(' · '),
                    ),
                    Text(
                      status.bidir
                          ? context.l10n.receiveValue(speed(rate))
                          : speed(rate),
                      style: context.type.headlineSmall,
                    ),
                    if (status.bidir)
                      Text(
                        context.l10n.sendValue(speed(status.sendBps)),
                        style: context.type.headlineSmall,
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: settingsGap),
            MotionReveal(
              open: !active,
              // The outlined field paints half its floating label above the row.
              topOverflow: settingsGap,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(selectedHost),
                          initialValue: selectedHost,
                          decoration: InputDecoration(
                            labelText: context.l10n.listenAddress,
                          ),
                          isExpanded: true,
                          items: [
                            for (final address in addresses)
                              DropdownMenuItem(
                                value: address,
                                child: Text(
                                  address,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) => ref.read(_host.notifier).state = v,
                        ),
                      ),
                      IconButton(
                        tooltip: context.l10n.refreshLocalAddresses,
                        onPressed: () => ref.invalidate(_interfaces),
                        icon: const Icon(Symbols.refresh_rounded),
                      ),
                    ],
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.l10n.port),
                    subtitle: Text('$selectedPort'),
                    trailing: const Icon(Symbols.edit_rounded),
                    onTap: () async {
                      final n = await numberDialog(
                        context,
                        context.l10n.listenPort,
                        selectedPort,
                        65535,
                      );
                      if (context.mounted && n != null) {
                        ref.read(_port.notifier).state = n;
                      }
                    },
                  ),
                ],
              ),
            ),
            Text(
              host == '127.0.0.1'
                  ? context.l10n.loopbackHint
                  : context.l10n.lanServerHint,
              style: context.type.bodyMedium?.copyWith(
                color: c.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: Icon(
                active
                    ? FilledSymbols.stop_rounded
                    : FilledSymbols.play_arrow_rounded,
              ),
              onPressed: busy || status?.status == 'stopping'
                  ? null
                  : () async {
                      try {
                        if (active) {
                          await engine.stopServer();
                        } else {
                          await engine.startServer(host, port);
                        }
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.operationFailed),
                            ),
                          );
                        }
                      }
                    },
              label: Text(
                busy
                    ? context.l10n.clientTestRunning
                    : active
                    ? context.l10n.stopListening
                    : context.l10n.startListening,
              ),
            ),
            if (host != '127.0.0.1') ...[
              const SizedBox(height: settingsGap),
              const _VisibilitySettings(),
            ],
          ],
        ),
      ),
    );
  }
}

class _VisibilitySettings extends ConsumerWidget {
  const _VisibilitySettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final enabled = ref.watch(allowDiscovery);
    final name = ref.watch(deviceName);
    final publishing = ref.watch(announcing);
    final status = ref.watch(
      serverProvider.select((s) => s.valueOrNull?.status),
    );
    final live = status == 'listening' || status == 'running';
    final failed = publishing.hasError || publishing.valueOrNull == false;
    return Material(
      color: context.colors.surfaceContainerLow,
      borderRadius: groupRadius,
      child: Column(
        children: [
          SwitchListTile(
            value: enabled,
            onChanged: (v) => ref.read(allowDiscovery.notifier).state = v,
            title: Text(l.lanAllow),
            subtitle: Text(l.lanPrivacy),
          ),
          if (enabled)
            ListTile(
              title: Text(name),
              subtitle: Text(
                live && !publishing.isLoading
                    ? (failed ? l.lanFailed : l.lanPublic)
                    : l.lanName,
              ),
              trailing: const Icon(Symbols.edit_rounded),
              onTap: () async {
                final next = await showDialog<String>(
                  context: context,
                  builder: (context) {
                    var draft = name;
                    return StatefulBuilder(
                      builder: (context, update) => AlertDialog(
                        scrollable: true,
                        title: Text(l.lanName),
                        content: TextFormField(
                          autofocus: true,
                          initialValue: name,
                          maxLength: 48,
                          onChanged: (v) => update(() => draft = v.trim()),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(l.cancel),
                          ),
                          FilledButton(
                            onPressed: validLanName(draft)
                                ? () => Navigator.pop(context, draft)
                                : null,
                            child: Text(l.save),
                          ),
                        ],
                      ),
                    );
                  },
                );
                if (next != null && context.mounted) {
                  ref.read(deviceName.notifier).state = next;
                }
              },
            ),
        ],
      ),
    );
  }
}
