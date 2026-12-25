import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/models.dart';
import '../data/options.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';

Future<TestOptions?> editAdvancedOptions(BuildContext context, Config config) =>
    showModalBottomSheet<TestOptions>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 620),
      builder: (_) => _Editor(config),
    );

class _Editor extends StatefulWidget {
  const _Editor(this.config);
  final Config config;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _form = GlobalKey<FormState>();
  final _inputs = <String, TextEditingController>{};
  late var _initial = widget.config.options;
  late var _udp = _initial.udp;
  late var _family = _initial.family;
  late var _noDelay = _initial.noDelay;
  late var _counters = _initial.udpCounters64;
  late var _repeating = _initial.repeatingPayload;
  ConnectionError? _error;

  String _input(String key) => _inputs[key]?.text.trim() ?? '';
  int? _int(String key) => int.tryParse(_input(key));
  int? get _bitrate {
    final mbps = double.tryParse(_input('bitrate'));
    return mbps != null && mbps.isFinite && mbps <= 10000 && mbps > 0
        ? (mbps * 1000000).round()
        : null;
  }

  @override
  void dispose() {
    for (final field in _inputs.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _reset() {
    setState(() {
      _initial = const TestOptions();
      _udp = false;
      _family = 0;
      _noDelay = _counters = _repeating = false;
      _error = null;
      const defaults = {
        'parallel': '1',
        'omit': '0',
        'interval': '1000',
        'connect': '5000',
      };
      for (final field in _inputs.entries) {
        field.value.text = defaults[field.key] ?? '';
      }
    });
  }

  void _apply() {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    final bind = InternetAddress.tryParse(_input('bind'));
    final options = TestOptions(
      udp: _udp,
      parallel: _int('parallel')!,
      omit: _int('omit')!,
      intervalMs: _int('interval')!,
      bitrate: _bitrate,
      family: _family,
      bind: bind?.address,
      localPort: _int('port'),
      connectMs: _int('connect')!,
      length: _int('length'),
      window: _int('window'),
      mss: _udp ? null : _int('mss'),
      noDelay: !_udp && _noDelay,
      dscp: _int('dscp'),
      pacingUs: _bitrate == null ? null : _int('pacing'),
      udpCounters64: _udp && _counters,
      repeatingPayload: _repeating,
    );
    final error = options.connectionError(
      widget.config.target?.host,
      widget.config.mode,
    );
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, options);
  }

  Widget _field(
    String key,
    String label,
    String initial,
    String? Function(String value) validate, {
    String? helper,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    void Function(String)? onChanged,
  }) => TextFormField(
    key: ValueKey(key),
    controller: _inputs.putIfAbsent(
      key,
      () => TextEditingController(text: initial),
    ),
    validator: (value) => validate(value?.trim() ?? ''),
    keyboardType: keyboard,
    inputFormatters: formatters,
    onChanged: onChanged ?? (_) => _clearError(),
    autocorrect: false,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
      errorMaxLines: 2,
      border: const OutlineInputBorder(),
    ),
  );

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  Widget _number(
    String key,
    String label,
    int? value,
    int min,
    int max, {
    String? helper,
    bool required = false,
  }) => _field(
    key,
    label,
    value?.toString() ?? '',
    (text) {
      if (text.isEmpty && !required) return null;
      final n = int.tryParse(text);
      return n != null && n >= min && n <= max
          ? null
          : context.l10n.integerRange(min, max);
    },
    helper: helper ?? (!required ? context.l10n.engineDefaultHint : null),
    keyboard: TextInputType.number,
    formatters: [FilteringTextInputFormatter.digitsOnly],
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: context.type.titleMedium),
  );

  Widget _grid(List<Widget> children) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth >= 470 && !context.largeText
          ? (box.maxWidth - 12) / 2
          : box.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 14,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final o = _initial;
    final bidir = widget.config.bidirectional;
    final rate = _inputs.containsKey('bitrate') ? _bitrate : o.bitrate;
    final streams = _inputs.containsKey('parallel')
        ? _int('parallel')
        : o.parallel;
    final actual = rate != null && streams != null && streams > 0
        ? rate ~/ streams * streams
        : null;
    String mbps(int bps) =>
        (bps / 1000000).toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .86,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.advancedParameters,
                        style: context.type.headlineSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: context.l10n.close,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Form(
                  key: _form,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                    child: Column(
                      spacing: 16,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _heading(context.l10n.trafficAndSampling),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('TCP')),
                            ButtonSegment(value: true, label: Text('UDP')),
                          ],
                          selected: {_udp},
                          onSelectionChanged: (v) => setState(() {
                            _udp = v.single;
                            _error = null;
                          }),
                        ),
                        _grid([
                          _field(
                            'parallel',
                            context.l10n.parallelStreams,
                            '${o.parallel}',
                            (value) {
                              final n = int.tryParse(value);
                              return n != null && n >= 1 && n <= 8
                                  ? null
                                  : context.l10n.integerRange(1, 8);
                            },
                            keyboard: TextInputType.number,
                            formatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) => setState(() => _error = null),
                          ),
                          _number(
                            'omit',
                            context.l10n.warmupSeconds,
                            o.omit,
                            0,
                            30,
                            required: true,
                          ),
                          _number(
                            'interval',
                            context.l10n.sampleIntervalMs,
                            o.intervalMs,
                            500,
                            5000,
                            required: true,
                          ),
                          _field(
                            'bitrate',
                            context.l10n.bitratePerDirection,
                            o.bitrate == null ? '' : mbps(o.bitrate!),
                            (value) {
                              if (value.isEmpty) {
                                return _udp ? context.l10n.udpNeedsRate : null;
                              }
                              return _bitrate == null || _bitrate == 0
                                  ? context.l10n.enterValidRate
                                  : null;
                            },
                            helper: _udp
                                ? context.l10n.udpRateHint
                                : context.l10n.tcpRateHint,
                            keyboard: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) => setState(() => _error = null),
                          ),
                        ]),
                        if (actual != null)
                          Text(
                            bidir
                                ? context.l10n.bothRates(
                                    mbps(actual),
                                    mbps(actual * 2),
                                  )
                                : context.l10n.rateSplit(
                                    mbps(actual),
                                    mbps(rate! ~/ streams!),
                                  ),
                            style: context.type.bodySmall,
                          ),
                        if (rate != null)
                          _number(
                            'pacing',
                            context.l10n.legacyPacingTimer,
                            o.pacingUs,
                            100,
                            1000000,
                            helper: context.l10n.legacyServerHint,
                          ),
                        _heading(context.l10n.connectionAndSockets),
                        _grid([
                          DropdownButtonFormField<int>(
                            key: ValueKey(_family),
                            initialValue: _family,
                            decoration: InputDecoration(
                              labelText: context.l10n.ipVersion,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              DropdownMenuItem(
                                value: 0,
                                child: Text(context.l10n.automatic),
                              ),
                              DropdownMenuItem(value: 4, child: Text('IPv4')),
                              DropdownMenuItem(value: 6, child: Text('IPv6')),
                            ],
                            onChanged: (v) => setState(() {
                              _family = v!;
                              _error = null;
                            }),
                          ),
                          _number(
                            'connect',
                            context.l10n.connectTimeoutMs,
                            o.connectMs,
                            250,
                            30000,
                            required: true,
                          ),
                          _field(
                            'bind',
                            context.l10n.bindLocalIp,
                            o.bind ?? '',
                            (value) {
                              if (value.isEmpty) return null;
                              return !value.contains('%') &&
                                      InternetAddress.tryParse(value) != null
                                  ? null
                                  : context.l10n.enterLocalIp;
                            },
                            helper: context.l10n.automaticBindHint,
                          ),
                          _number(
                            'port',
                            context.l10n.localStartPort,
                            o.localPort,
                            1,
                            65535,
                            helper: context.l10n.ephemeralPortHint,
                          ),
                          _number(
                            'length',
                            _udp
                                ? context.l10n.udpLengthBytes
                                : context.l10n.blockLengthBytes,
                            o.length,
                            _udp ? 16 : 1,
                            _udp ? 65507 : 1048576,
                          ),
                          _number(
                            'window',
                            context.l10n.socketBufferBytes,
                            o.window,
                            1,
                            536870912,
                          ),
                          _number('dscp', 'DSCP', o.dscp, 0, 63),
                          if (!_udp)
                            _number(
                              'mss',
                              context.l10n.tcpMssBytes,
                              o.mss,
                              1,
                              32767,
                            ),
                        ]),
                        if (_udp)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(context.l10n.udpCounters64),
                            value: _counters,
                            onChanged: (v) => setState(() => _counters = v),
                          )
                        else
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('TCP_NODELAY'),
                            subtitle: Text(context.l10n.disableNagle),
                            value: _noDelay,
                            onChanged: (v) => setState(() => _noDelay = v),
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.l10n.repeatingPayload),
                          value: _repeating,
                          onChanged: (v) => setState(() => _repeating = v),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Text(
                    context.l10n.connectionError(error),
                    style: TextStyle(color: context.colors.error),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _reset,
                      child: Text(context.l10n.resetDefaults),
                    ),
                    FilledButton(
                      onPressed: _apply,
                      child: Text(context.l10n.applyParameters),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
