import 'package:flutter/material.dart';

import 'package:luminar/domain/models/light.dart';
import 'package:luminar/ui/features/home/view_models/home_view_model.dart';
import 'package:luminar/ui/core/theme.dart';
import 'package:luminar/ui/core/widgets.dart';

/// Opens the controls for one light, or for all lights when [addr] is null.
Future<void> showLightSheet(BuildContext context, HomeViewModel viewModel, {int? addr}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LightSheet(viewModel: viewModel, addr: addr),
  );
}

class _LightSheet extends StatefulWidget {
  final HomeViewModel viewModel;
  final int? addr;
  const _LightSheet({required this.viewModel, required this.addr});

  @override
  State<_LightSheet> createState() => _LightSheetState();
}

class _LightSheetState extends State<_LightSheet> {
  HomeViewModel get c => widget.viewModel;

  /// The hue to show when switching to color, so it comes back as it was.
  late int _lastHue = _light?.hue ?? 30;

  /// The answer to the last action taken in this sheet.
  String? _note;
  bool _noteIsError = false;

  /// Waiting for the bulb to answer Remove.
  bool _removing = false;

  Light? get _light {
    final addr = widget.addr;
    return addr == null ? null : c.lights.where((l) => l.addr == addr).firstOrNull;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: c, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final p = Palette.of(context);
    final l = _light;
    if (widget.addr != null && l == null) return const SizedBox.shrink(); // removed
    final name = l == null ? 'All lights' : l.name;
    final status = l == null ? c.allStatus : c.statusLine(l);
    final usable = l == null || l.usable;
    final on = l == null ? c.onCount > 0 : c.stateOf(l).on;
    final dimmable = l == null ? c.ready.isNotEmpty : l.usable && (l.hasLightness || l.hasCtl);
    final note = _note;
    final action = l == null ? null : c.actionLabel(l);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: display(22), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        status,
                        style: TextStyle(color: usable ? p.muted : p.danger, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                if (l != null)
                  IconButton(
                    tooltip: 'Rename',
                    onPressed: () => _rename(context, l),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                if (usable)
                  Switch(value: on, onChanged: (v) => l == null ? c.toggleAll() : c.setPower(l, v)),
              ],
            ),
            if (l != null && action != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                // Waits for a connect under way rather than being turned off.
                onPressed: () => l.wasReset ? c.setUpAgain(l) : c.finishSetup(l),
                child: Text(action),
              ),
            ],
            if (dimmable) ...[
              if (l != null && l.hasHsl) ...[
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSmall)),
                  ),
                  segments: const [
                    ButtonSegment(value: false, label: Text('White')),
                    ButtonSegment(value: true, label: Text('Color')),
                  ],
                  selected: {l.inColor},
                  onSelectionChanged: (v) =>
                      v.first ? c.setLight(l, hue: _lastHue) : c.setLight(l, kelvin: l.kelvin),
                ),
              ],
              const SizedBox(height: 16),
              LightSliders(
                level: l == null ? c.allLevel : l.level,
                kelvin: l == null ? c.allKelvin : l.kelvin,
                color: l != null && l.inColor
                    ? lookColor(kelvin: l.kelvin, hue: l.hue, saturation: l.saturation)
                    : null,
                showWarmth: l == null ? c.ready.any((x) => x.hasCtl) : l.hasCtl && !l.inColor,
                onLevel: (v) {
                  if (l == null) {
                    c.setAll(level: v);
                  } else {
                    c.setLight(l, level: v);
                  }
                },
                onKelvin: _setKelvin,
              ),
              if (l != null && l.inColor)
                ColorControls(
                  hue: l.hue ?? 0,
                  saturation: l.saturation,
                  onHue: (h) {
                    _lastHue = h;
                    c.setLight(l, hue: h);
                  },
                  onSaturation: (v) => c.setLight(l, hue: l.hue, saturation: v),
                )
              else if (l == null ? c.ready.any((x) => x.hasCtl) : l.hasCtl) ...[
                const SizedBox(height: 4),
                WhiteToneSwatches(kelvin: l == null ? c.allKelvin : l.kelvin, onPick: _setKelvin),
              ],
            ],
            if (l != null && l.usable && l.has('ctlSetup')) ...[
              const SizedBox(height: 8),
              Divider(color: p.line),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.power_settings_new_rounded, color: p.muted),
                title: const Text('When the switch turns it on'),
                subtitle: Text(
                  'Make the light come on like it is now: ${l.level}%'
                  '${l.hasCtl ? ', ${HomeViewModel.warmth(l.kelvin).toLowerCase()}' : ''}.',
                  style: TextStyle(color: p.muted),
                ),
                trailing: TextButton(onPressed: () => _useAsDefault(l), child: const Text('Save')),
              ),
            ],
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  note,
                  style: TextStyle(color: _noteIsError ? p.danger : p.muted, fontSize: 13.5),
                ),
              ),
            if (l != null) ...[
              const SizedBox(height: 8),
              Divider(color: p.line),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _removing ? null : () => _remove(context, l),
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Remove light'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _setKelvin(int kelvin) {
    final l = _light;
    if (l == null) {
      c.setAll(kelvin: kelvin);
    } else {
      c.setLight(l, kelvin: kelvin);
    }
  }

  Future<void> _useAsDefault(Light l) async {
    await c.useAsDefault(l);
    if (!mounted) return;
    setState(() {
      _note = c.status;
      _noteIsError = c.statusIsError;
    });
  }

  Future<void> _rename(BuildContext context, Light l) async {
    final t = TextEditingController(text: l.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Name this light', style: display(20)),
        content: TextField(
          controller: t,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(ctx, true);
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          // A light needs a name: Save waits for one.
          ValueListenableBuilder(
            valueListenable: t,
            builder: (_, v, _) => FilledButton(
              onPressed: v.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ),
        ],
      ),
    );
    if (ok == true) await c.rename(l, t.text);
  }

  Future<void> _remove(BuildContext context, Light l) async {
    final ok = await confirm(
      context,
      'Remove ${l.name}?',
      'The bulb will be reset so it can be added again later.',
      action: 'Remove',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    setState(() => _removing = true);
    var removed = await c.remove(l);
    if (!context.mounted) return;
    if (!removed) {
      // The bulb didn't answer, so it keeps its setup until reset by hand.
      final anyway = await confirm(
        context,
        'Remove ${l.name}?',
        c.removeUnanswered(l),
        action: 'Remove anyway',
        danger: true,
      );
      if (anyway) {
        await c.removeAnyway(l);
        removed = true;
      }
      if (!context.mounted) return;
    }
    if (removed) {
      Navigator.pop(context);
    } else if (mounted) {
      setState(() => _removing = false);
    }
  }
}
