import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

import 'light.dart';
import 'preset.dart';

part 'home.freezed.dart';

/// The mesh network Lumina owns: its keys, addresses and lights.
@freezed
abstract class Home with _$Home {
  const Home._();

  const factory Home({
    /// Hex.
    required String netKey,

    /// Hex.
    required String appKey,
    @Default(0) int iv,

    /// Lumina's own unicast address.
    @Default(0x0001) int src,

    /// Sequence numbers below this may already have been used. Never lower it.
    @Default(1) int seq,
    @Default(0x0010) int nextAddr,
    @Default([]) List<Light> lights,

    /// Saved scene names by scene number. The web app's backups omit them.
    @Default({}) Map<int, String> scenes,

    /// Presets the user made, after the built-in ones. The web app's
    /// backups omit them.
    @Default([]) List<Preset> presets,
  }) = _Home;

  /// Lights that take commands.
  List<Light> get ready => [
    for (final l in lights)
      if (l.usable) l,
  ];

  /// The light added from the bulb with Bluetooth id [bleId], if any.
  Light? lightWithBleId(String bleId) {
    for (final l in lights) {
      if (l.bleId == bleId) return l;
    }
    return null;
  }

  Light? lightAt(int addr) {
    for (final l in lights) {
      if (l.addr == addr) return l;
    }
    return null;
  }

  /// This home with [addr]'s light replaced by `change(light)`.
  Home updateLight(int addr, Light Function(Light l) change) =>
      copyWith(lights: [for (final l in lights) l.addr == addr ? change(l) : l]);

  static final _key = RegExp(r'^[0-9a-fA-F]{32}$');

  factory Home.fromJson(Map<String, Object?> j) {
    if (j case {
      'netKey': final String netKey,
      'appKey': final String appKey,
      'lights': final List<Object?> lights,
    }) {
      if (!_key.hasMatch(netKey) || !_key.hasMatch(appKey)) {
        throw const FormatException('Bad key length');
      }
      int intOr(String k, int fallback) => switch (j[k]) {
        final int v => v,
        _ => fallback,
      };
      final parsed = <Light>[];
      for (final entry in lights) {
        if (entry is! Map) throw const FormatException('Invalid light');
        final light = Light.fromJson(entry.cast<String, Object?>());
        if (!_key.hasMatch(light.devKey)) throw const FormatException('Invalid device key');
        parsed.add(light);
      }
      return Home(
        netKey: netKey,
        appKey: appKey,
        iv: intOr('iv', 0),
        src: intOr('src', 0x0001),
        seq: intOr('seq', 1),
        nextAddr: intOr('nextAddr', 0x0010),
        lights: parsed,
        scenes: switch (j['scenes']) {
          final Map<Object?, Object?> m => {
            for (final e in m.entries) ?int.tryParse('${e.key}'): '${e.value}',
          },
          _ => const {},
        },
        presets: switch (j['presets']) {
          final List<Object?> l => [...l.map(Preset.fromJson).nonNulls],
          _ => const [],
        },
      );
    }
    throw const FormatException('Missing keys or lights');
  }

  Map<String, Object?> toJson() => {
    'v': 2,
    'netKey': netKey,
    'appKey': appKey,
    'iv': iv,
    'src': src,
    'seq': seq,
    'nextAddr': nextAddr,
    'lights': [for (final l in lights) l.toJson()],
    'scenes': {for (final e in scenes.entries) '${e.key}': e.value},
    // Only when there are some, so other backups look exactly as before.
    // `this.` because the top-level `presets` (the built-in ones) would win.
    if (this.presets.isNotEmpty) 'presets': [for (final p in this.presets) p.toJson()],
  };

  static const backupPrefix = 'LAMPLIGHT1:';

  /// Margin added to SEQ on restore, to stay ahead of every message sent
  /// since the backup was made.
  static const restoreSeqMargin = 100000;

  String toBackupCode() => backupPrefix + base64.encode(utf8.encode(jsonEncode(toJson())));

  /// Parses a backup code from this app or the Lamplight web app.
  /// Throws [FormatException] if the code is not valid.
  factory Home.fromBackupCode(String code) {
    var raw = code.trim().replaceAll(RegExp(r'\s'), '');
    if (raw.startsWith(backupPrefix)) raw = raw.substring(backupPrefix.length);
    final j = jsonDecode(utf8.decode(base64.decode(raw)));
    if (j is! Map) throw const FormatException('Not a backup code');
    final h = Home.fromJson(j.cast<String, Object?>());
    if ((j.containsKey('seq') && j['seq'] is! int) ||
        h.seq < 0 ||
        h.seq > 0xffffff - restoreSeqMargin) {
      throw const FormatException('Invalid backup sequence number');
    }
    return h.copyWith(seq: h.seq + restoreSeqMargin);
  }
}
