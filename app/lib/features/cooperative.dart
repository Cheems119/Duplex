import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cooperative.dart';
import '../data/invitation.dart';
import '../data/lan.dart';
import '../data/models.dart';
import '../data/nearby.dart';
import '../data/session.dart';
import '../design/result.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';

IconData _icon(String value) => switch (value) {
  'phone' => Icons.smartphone_rounded,
  'tablet' => Icons.tablet_android_rounded,
  'desktop' => Icons.desktop_windows_rounded,
  'laptop' => Icons.laptop_windows_rounded,
  _ => Icons.devices_rounded,
};

void requestTest(
  BuildContext context,
  Cooperative service,
  NearbyPeer peer,
  Config draft,
) {
  final l = context.l10n;
  if (!service.invitations.offer(peer, draft)) {
    final error = invitationConfig(invitationParams(draft)) == null
        ? draft.options.connectionError(null, draft.mode)
        : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error == null ? l.nearbyBusy : l.connectionError(error)),
      ),
    );
  }
}

class NearbyDevices extends ConsumerWidget {
  const NearbyDevices({super.key, this.compact = false, this.locked = false});
  final bool compact, locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(cooperativeProvider);
    if (service == null) return const SizedBox.shrink();
    final l = context.l10n;
    final c = context.colors;
    final listening = ref.watch(serverActive);
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final peers = service.peers;
        if (compact && (peers.isEmpty || locked)) {
          return const SizedBox.shrink();
        }
        void invite(NearbyPeer peer) =>
            requestTest(context, service, peer, ref.read(prefsProvider).draft);
        return Padding(
          padding: compact
              ? const EdgeInsets.only(top: 16)
              : const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                l.nearby,
                style: compact
                    ? context.type.labelLarge?.copyWith(
                        color: c.onSurfaceVariant,
                      )
                    : context.type.titleMedium,
              ),
              if (compact)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final peer in peers)
                        Tooltip(
                          message: peer.host,
                          child: ActionChip(
                            avatar: Icon(_icon(peer.device.icon), size: 18),
                            label: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: Text(
                                peer.busy
                                    ? '${peer.device.name} · ${l.lanBusy}'
                                    : peer.device.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            onPressed: peer.busy || listening
                                ? null
                                : () => invite(peer),
                          ),
                        ),
                    ],
                  ),
                )
              else ...[
                Material(
                  color: c.surfaceContainer,
                  borderRadius: groupRadius,
                  child: Column(
                    children: [
                      for (final peer in peers)
                        ListTile(
                          leading: Icon(
                            _icon(peer.device.icon),
                            color: peer.busy ? null : c.primary,
                          ),
                          title: Text(
                            peer.device.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(peer.host),
                          trailing: peer.busy
                              ? Text(l.lanBusy)
                              : const Icon(Icons.chevron_right_rounded),
                          enabled: !peer.busy && !locked && !listening,
                          onTap: () => invite(peer),
                        ),
                      if (peers.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            service.available
                                ? l.nearbyEmpty
                                : l.nearbyUnavailable,
                            style: context.type.bodyMedium?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ),
                      const Divider(height: 1),
                      const NearbySettings(),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class NearbySettings extends ConsumerWidget {
  const NearbySettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(cooperativeProvider);
    if (service == null) return const SizedBox.shrink();
    final l = context.l10n;
    final prefs = ref.watch(prefsProvider);
    return Column(
      children: [
        SwitchListTile(
          title: Text(l.nearbyAllow),
          value: prefs.nearbyVisible,
          onChanged: (v) => changePrefs(ref, prefs.copy(nearbyVisible: v)),
        ),
        ListTile(
          leading: Icon(_icon(service.device.icon)),
          title: Text(
            service.device.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(l.nearbySettings),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            var name = prefs.nearbyName;
            var icon = prefs.nearbyIcon;
            final saved = await showDialog<bool>(
              context: context,
              builder: (context) => StatefulBuilder(
                builder: (context, setState) {
                  final valid = name.trim().isEmpty || validLanName(name);
                  final labels = {
                    'auto': l.automatic,
                    'phone': l.nearbyPhone,
                    'tablet': l.nearbyTablet,
                    'laptop': l.nearbyLaptop,
                    'desktop': l.nearbyDesktop,
                  };
                  return AlertDialog(
                    scrollable: true,
                    title: Text(l.nearbySettings),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        TextFormField(
                          initialValue: name,
                          maxLength: 48,
                          decoration: InputDecoration(
                            labelText: l.lanName,
                            hintText: service.defaultName,
                            errorText: valid ? null : l.nearbyNameError,
                          ),
                          onChanged: (v) => setState(() => name = v),
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            for (final item in labels.entries)
                              IconButton.filledTonal(
                                tooltip: item.value,
                                isSelected: item.key == icon,
                                icon: Icon(_icon(item.key)),
                                style: IconButton.styleFrom(
                                  backgroundColor: item.key == icon
                                      ? context.colors.primary
                                      : Colors.transparent,
                                  foregroundColor: item.key == icon
                                      ? context.colors.onPrimary
                                      : context.colors.onSurfaceVariant,
                                ),
                                onPressed: () =>
                                    setState(() => icon = item.key),
                              ),
                          ],
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(l.cancel),
                      ),
                      FilledButton(
                        onPressed: valid
                            ? () => Navigator.pop(context, true)
                            : null,
                        child: Text(l.save),
                      ),
                    ],
                  );
                },
              ),
            );
            if (saved == true && context.mounted) {
              changePrefs(
                ref,
                ref
                    .read(prefsProvider)
                    .copy(nearbyName: name.trim(), nearbyIcon: icon),
              );
            }
          },
        ),
      ],
    );
  }
}

/// Attach the invitation to the root navigator, even when another page is
/// open. Remove only our own route on expiry, disconnect or cancellation.
void showInvitation(
  BuildContext context,
  WidgetRef ref,
  Cooperative service,
  Invitation request,
) {
  final nav = Navigator.of(context);
  final home = ModalRoute.of(context)!;
  Route<dynamic>? top;
  nav.popUntil((route) {
    top = route;
    return true;
  });
  final isLan = top?.settings.name == 'lan';
  final inline = top != home && !isLan;
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        InvitationDialog(service.invitations, request, inline: inline),
  );
  void changed() {
    if (!context.mounted || request.value.pending) return;
    if (request.value == InvitePhase.started) {
      ref.read(pageProvider.notifier).state = 0;
      ref.read(editingProvider.notifier).state = false;
      if (inline) return;
    }
    if (route.isActive) {
      if (route.isCurrent) {
        nav.pop();
      } else {
        nav.removeRoute(route);
      }
    }
    if (request.value == InvitePhase.started && isLan && top!.isCurrent) {
      nav.pop();
    }
    final l = context.l10n;
    final message = switch (request.value) {
      InvitePhase.busy => l.nearbyBusy,
      InvitePhase.expired => l.nearbyExpired,
      InvitePhase.declined when !request.incoming => l.nearbyDeclined,
      InvitePhase.cancelled when request.incoming => l.nearbyCancelled,
      InvitePhase.unavailable => l.nearbyOffline,
      _ => null,
    };
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  request.addListener(changed);
  nav.push(route).whenComplete(() {
    request.removeListener(changed);
    if (request.value.pending) service.invitations.dismiss(request);
  });
}

class InvitationDialog extends StatelessWidget {
  const InvitationDialog(
    this.invitations,
    this.request, {
    super.key,
    this.inline = false,
  });
  final Invitations invitations;
  final Invitation request;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final peer = request.peer;
    final config = request.localConfig;
    final rate = config.options.effectiveBitrate;
    final speed = rate == null
        ? l.nearbyUnlimited
        : '${rate % 1000000 == 0 ? rate ~/ 1000000 : rate / 1000000} Mbps';
    return ValueListenableBuilder(
      valueListenable: request,
      builder: (context, phase, _) {
        final running = inline && phase == InvitePhase.started;
        final incoming = phase == InvitePhase.incoming;
        final confirm = phase == InvitePhase.confirm;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && phase.pending) invitations.dismiss(request);
          },
          child: AlertDialog(
            scrollable: true,
            icon: Icon(_icon(peer.device.icon), color: c.primary, size: 32),
            title: Text(switch (phase) {
              InvitePhase.incoming => l.nearbyIncoming,
              InvitePhase.waiting => l.nearbyWaiting,
              InvitePhase.confirm => l.nearbyInvite,
              InvitePhase.started => l.testing,
              _ => l.connecting,
            }),
            content: SizedBox(
              width: 400,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                spacing: 14,
                children: [
                  Column(
                    children: [
                      Text(
                        peer.device.name,
                        style: context.type.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        peer.host,
                        style: context.type.bodyMedium?.copyWith(
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (running)
                    Consumer(
                      builder: (context, ref, _) => Measurement(
                        ref.watch(currentProvider),
                        compact: true,
                        live: true,
                      ),
                    )
                  else ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surfaceContainerHighest,
                        borderRadius: groupRadius,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(
                            '${l.localDevice} · ${l.directionLabel(config.mode)}',
                            style: context.type.titleSmall?.copyWith(
                              color: c.primary,
                            ),
                          ),
                          Text(
                            [
                              config.options.protocol,
                              l.streamCount(config.options.parallel),
                              l.seconds(config.seconds),
                            ].join(' · '),
                          ),
                          Text('${l.nearbyRate} · $speed'),
                          if (config.options.omit > 0)
                            Text(
                              '${l.nearbyOmit} · ${l.seconds(config.options.omit)}',
                            ),
                          Text(l.sampleInterval(config.options.intervalMs)),
                        ],
                      ),
                    ),
                    if (incoming || confirm)
                      Text(incoming ? l.nearbyConsent : l.nearbyDetails),
                    if (incoming || phase == InvitePhase.waiting)
                      const _Remaining()
                    else if (phase == InvitePhase.preparing)
                      const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => invitations.dismiss(request),
                child: Text(
                  running
                      ? l.stopTest
                      : incoming
                      ? l.nearbyDecline
                      : l.cancel,
                ),
              ),
              if (incoming || confirm)
                FilledButton(
                  onPressed: () => invitations.confirm(request),
                  child: Text(incoming ? l.nearbyAccept : l.nearbyInvite),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Remaining extends StatefulWidget {
  const _Remaining();
  @override
  State<_Remaining> createState() => _RemainingState();
}

class _RemainingState extends State<_Remaining> {
  late final Timer _timer;
  int left = 30;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) => setState(() => left = (30 - timer.tick).clamp(0, 30)),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    context.l10n.nearbyTimer(left),
    style: context.type.labelMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    ),
  );
}
