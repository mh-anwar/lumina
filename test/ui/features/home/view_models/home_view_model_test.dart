import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luminar/data/mesh/messages.dart';
import 'package:luminar/data/repositories/light_repository.dart';
import 'package:luminar/domain/models/connection.dart';
import 'package:luminar/domain/models/light.dart';
import 'package:luminar/data/repositories/widget_repository.dart';
import 'package:luminar/data/services/home_widget_service.dart';
import 'package:luminar/domain/models/preset.dart';
import 'package:luminar/domain/models/widget_action.dart';
import 'package:luminar/ui/features/home/view_models/home_view_model.dart';

import '../../../../support/harness.dart';
import '../../../../support/mock_bulb.dart';

void main() {
  test('adds a bulb, reports progress, and controls it', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    final seen = <String>[];
    h.vm.addListener(() {
      if (seen.lastOrNull != h.vm.status) seen.add(h.vm.status);
    });

    expect(await h.vm.addLight(nearby(bulb)), isTrue);
    expect(seen, [
      'Connecting to BLE Bulb_7B2E…',
      'Setting up BLE Bulb_7B2E (1 of 3)…',
      'Setting up BLE Bulb_7B2E (2 of 3)…',
      'Setting up BLE Bulb_7B2E (3 of 3)…',
      'BLE Bulb_7B2E is ready.',
    ]);
    expect(h.vm.statusIsError, isFalse);
    expect(h.vm.busy, isFalse);
    expect(h.vm.connection, Connection.on);
    await settle();

    final l = h.vm.lights.single;
    // The simulated bulb starts off, though (like the Sengled bulbs) it
    // reports a nonzero lightness.
    expect(h.vm.statusLine(l), 'Off');
    await h.vm.setPower(l, true);
    expect(h.vm.statusLine(l), '46% · Warm');
    await h.vm.setPower(l, false);
    expect(h.vm.statusLine(l), 'Off');
    expect(h.vm.onCount, 0);
    await h.vm.setPower(l, true);
    expect(h.vm.onCount, 1);
    await h.vm.applyPreset(presets.firstWhere((p) => p.name == 'Read'));
    expect(h.vm.statusLine(h.vm.lights.single), '90% · Neutral');
    expect([h.vm.allLevel, h.vm.allKelvin], [90, 4000]);
    await settle();
    expect(bulb.kelvin, 4000);
  });

  test('restoring a backup connects at once', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));
    final code = h.vm.backupCode();
    await h.vm.disconnect();
    expect(await h.vm.restore(code), isTrue);
    expect(h.vm.isConnected, isTrue);
    expect(h.vm.status, 'Restored 1 light.');
  });

  test('connects by itself when a command needs it', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));
    await h.vm.disconnect();
    // The state is known from before.
    expect(h.vm.statusLine(h.vm.lights.single), startsWith('Last seen '));
    final wasOn = bulb.on;
    await h.vm.toggleAll();
    expect(h.vm.isConnected, isTrue);
    expect(h.vm.statusIsError, isFalse);
    await settle();
    expect(bulb.on, !wasOn);
  });

  test('explains a bulb that is on another network', () async {
    final h = await Harness.start(FakeBle([MockBulb.foreign('FF:01', 'BLE Bulb_ACF1')]));
    await h.home.addLight(
      const Light(addr: 0x10, name: 'x', devKey: '00000000000000000000000000000000'),
    );
    await h.vm.connect();
    expect(h.vm.isConnected, isFalse);
    expect(h.vm.statusIsError, isTrue);
    expect(h.vm.status, contains("another app's network"));
    expect(h.vm.connection, Connection.off);
    expect(h.vm.showRetry, isTrue);
  });

  test('reconnects after an unexpected disconnect', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));
    bulb.dropConnection();
    for (var i = 0; i < 100 && !h.vm.isConnected; i++) {
      await settle(20);
    }
    expect(h.vm.isConnected, isTrue);
    expect(h.vm.connection, Connection.on);
  });

  test('waits to reconnect while the app is in the background', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));
    await h.vm.lifecycleChanged(AppLifecycleState.paused);
    bulb.dropConnection();
    await settle();
    expect(h.vm.isConnected, isFalse);
    expect(h.vm.status, 'Disconnected.');
  });

  group('a bulb that will not take the AppKey', () {
    Future<void> waitWhileFinishing(Harness h) async {
      bool finishing() => h.vm.statusLine(h.vm.lights.single) == 'Finishing setup…';
      for (var i = 0; i < 300 && finishing(); i++) {
        await settle(20);
      }
    }

    test('is retried in the background, then needs Finish setup', () async {
      final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E')..answersAppKeyAdd = false;
      final h = await Harness.start(FakeBle([bulb]));
      expect(await h.vm.addLight(nearby(bulb)), isTrue);
      expect(h.vm.status, 'BLE Bulb_7B2E was added. Finishing its setup…');
      expect(h.vm.actionLabel(h.vm.lights.single), isNull);

      await waitWhileFinishing(h);
      expect(h.vm.status, contains('finish setup'));
      expect(h.vm.statusIsError, isTrue);
      final l = h.vm.lights.single;
      expect(h.vm.statusLine(l), 'Setup not finished');
      expect(h.vm.actionLabel(l), 'Finish setup');

      bulb.answersAppKeyAdd = true;
      await h.vm.finishSetup(l);
      expect(h.vm.status, 'BLE Bulb_7B2E is ready.');
      expect(h.vm.lights.single.configured, isTrue);
    });
  });

  test('explains a provisioning failure', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    bulb.provisioned = true; // no longer offers PB-GATT
    expect(await h.vm.addLight(nearby(bulb)), isFalse);
    expect(h.vm.statusIsError, isTrue);
    expect(h.vm.lights, isEmpty);
    expect(h.vm.busy, isFalse);
  });

  test('adding a light waits for a connect under way', () async {
    final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
    final h = await Harness.start(FakeBle([a, b]));
    await h.vm.addLight(nearby(a));
    await h.vm.disconnect();
    final seen = <String>[];
    h.vm.addListener(() {
      if (seen.lastOrNull != h.vm.status) seen.add(h.vm.status);
    });

    final connecting = h.vm.connect();
    expect(h.vm.busy, isTrue);
    expect(await h.vm.addLight(nearby(b)), isTrue);
    await connecting;
    expect(seen, contains('Waiting for the connection…'));
    expect(h.vm.status, 'BLE Bulb_A9CC is ready.');
    expect(h.vm.lights, hasLength(2));
  });

  test('remove, scenes, backup and forgetting all lights say what happened', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));

    await h.vm.saveScene('Evening');
    expect(h.vm.status, 'Saved on 1 light. Tap it to bring it back.');
    expect(h.vm.scenes, {1: 'Evening'});
    expect(h.vm.showScenes, isTrue);

    expect(await h.vm.restore('LAMPLIGHT1:nope'), isFalse);
    expect(h.vm.status, contains('not valid'));
    expect(h.vm.isConnected, isTrue, reason: 'an invalid code changes nothing');

    final code = h.vm.backupCode();
    expect(await h.vm.remove(h.vm.lights.single), isTrue);
    expect(h.vm.status, 'BLE Bulb_7B2E was removed.');
    expect(h.vm.lights, isEmpty);

    expect(await h.vm.restore(code), isTrue);
    expect(h.vm.lights, hasLength(1));
    // Restoring connects at once; the removed bulb was reset, so it can't.
    expect(h.vm.isConnected, isFalse);
    expect(h.vm.status, 'BLE Bulb_7B2E was reset. Tap it to set it up again.');

    await h.vm.forgetAll();
    expect(h.vm.lights, isEmpty);
    expect(h.vm.scenes, isEmpty);
    expect(h.vm.status, 'All lights forgotten.');
  });

  test('Forget all can reset the bulbs first', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.add(bulb);
    await h.vm.forgetAll(reset: true);
    expect(h.vm.lights, isEmpty);
    expect(bulb.provisioned, isFalse, reason: 'ready to add again');
  });

  test('a bulb that does not answer Remove is kept until removed anyway', () async {
    final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
    final h = await Harness.start(FakeBle([a, b]));
    await h.vm.addLight(nearby(a));
    await h.vm.addLight(nearby(b)); // reached through a's proxy
    a.meshPeers = [a]; // b is out of range
    final l = h.vm.lights.last;

    expect(await h.vm.remove(l), isFalse);
    expect(h.vm.lights, hasLength(2));
    expect(
      h.vm.removeUnanswered(l),
      "BLE Bulb_A9CC didn't answer. Remove it anyway? You'll need to reset the bulb by "
      'switching it off and on five times.',
    );
    await h.vm.removeAnyway(l);
    expect(h.vm.lights.map((l) => l.name), ['BLE Bulb_A9CB']);
    expect(b.provisioned, isTrue, reason: 'the bulb keeps its setup until reset by hand');
  });

  test('slider moves while disconnected show at once and are sent once connected', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));
    await h.vm.disconnect();
    final ctlSets = {
      for (final op in [Op.ctlSet, Op.ctlSetUnack]) 'app ${op.toRadixString(16)}',
    };
    bool isCtlSet(String r) => ctlSets.contains(r);
    final before = bulb.received.where(isCtlSet).length;

    for (final level in [20, 30, 40, 50]) {
      h.vm.setLight(h.vm.lights.single, level: level);
      expect(h.vm.lights.single.level, level, reason: 'the slider does not snap back');
    }
    for (var i = 0; i < 100 && !h.vm.isConnected; i++) {
      await settle(20);
    }
    await settle(100);
    expect(bulb.received.where(isCtlSet).length - before, 1);
    expect(bulb.lightness, LightRepository.toLightness(50));
  });

  test('New scene puts the lights back when closed without saving', () async {
    final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
    final h = await Harness.start(FakeBle([a, b]));
    await h.vm.addLight(nearby(a));
    await h.vm.addLight(nearby(b));
    await h.vm.setPower(h.vm.lights.first, true);
    h.vm.setLight(h.vm.lights.first, level: 40, kelvin: 2700);
    await settle();
    expect([a.on, b.on], [true, false]);

    h.vm.beginNewScene();
    h.vm.preview(level: 90, kelvin: 6500);
    await settle();
    expect([a.kelvin, b.on], [6500, true]);

    await h.vm.endNewScene(saved: false);
    await settle();
    expect([a.on, a.kelvin, a.lightness], [true, 2700, LightRepository.toLightness(40)]);
    expect(b.on, isFalse);
    expect([h.vm.lights.first.level, h.vm.lights.first.kelvin], [40, 2700]);

    // After saving, the lights stay as previewed.
    h.vm.beginNewScene();
    h.vm.preview(level: 90, kelvin: 6500);
    await settle();
    await h.vm.endNewScene(saved: true);
    await settle();
    expect(a.kelvin, 6500);
  });

  group('lights reset outside the app', () {
    test('says so when every light was reset, and sets one up again', () async {
      final bulb = MockBulb('AA:01', 'BLE Bulb_A9CB');
      final h = await Harness.start(FakeBle([bulb]));
      await h.vm.addLight(nearby(bulb));
      await h.vm.disconnect();
      bulb.factoryReset();

      await h.vm.connect();
      expect(h.vm.status, 'BLE Bulb_A9CB was reset. Tap it to set it up again.');
      expect(h.vm.statusIsError, isTrue);
      final l = h.vm.lights.single;
      expect(h.vm.statusLine(l), 'Was reset');
      expect(h.vm.actionLabel(l), 'Set up again');

      await h.vm.setUpAgain(l);
      expect(h.vm.status, 'BLE Bulb_A9CB is ready.');
      expect(h.vm.lights.single.wasReset, isFalse);
      expect(h.vm.lights, hasLength(1));
    });

    test('mentions reset lights after connecting through another', () async {
      final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
      final h = await Harness.start(FakeBle([a, b]));
      await h.vm.addLight(nearby(a));
      await h.vm.addLight(nearby(b));
      await h.vm.disconnect();
      b.factoryReset();
      await h.vm.connect();
      expect(h.vm.isConnected, isTrue);
      expect(h.vm.status, 'BLE Bulb_A9CC was reset. Tap it to set it up again.');
    });

    test('lists several reset lights by name', () async {
      final bulbs = [
        for (final n in ['A', 'B', 'C']) MockBulb('AA:0$n', 'Bulb $n'),
      ];
      final h = await Harness.start(FakeBle(bulbs));
      for (final b in bulbs) {
        await h.vm.addLight(nearby(b));
      }
      await h.vm.disconnect();
      for (final b in bulbs) {
        b.factoryReset();
      }
      await h.vm.connect();
      expect(h.vm.status, 'Bulb A, Bulb B and Bulb C were reset.');
    });
  });

  test('shows Not responding for a light that does not answer', () async {
    final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
    final h = await Harness.start(FakeBle([a, b]));
    await h.vm.addLight(nearby(a));
    await h.vm.addLight(nearby(b)); // configured through a's proxy
    b.factoryReset(); // without a scan noticing
    await h.lights.queryAll();
    await settle(400);
    expect(h.vm.statusLine(h.vm.lights.last), 'Not responding');
    expect(h.vm.statusLine(h.vm.lights.first), isNot('Not responding'));
  });

  test('reconnects on return from the background, not on launch', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final ble = FakeBle([bulb]);
    final h = await Harness.start(ble);
    await h.vm.addLight(nearby(bulb));
    await h.vm.disconnect();
    ble.scans = 0;

    // Android reports resumed while the app launches.
    await h.vm.lifecycleChanged(AppLifecycleState.resumed);
    expect(ble.scans, 0);

    await h.vm.lifecycleChanged(AppLifecycleState.inactive);
    await h.vm.lifecycleChanged(AppLifecycleState.hidden);
    await h.vm.lifecycleChanged(AppLifecycleState.paused);
    await h.vm.lifecycleChanged(AppLifecycleState.resumed);
    expect(ble.scans, 1);
    expect(h.vm.isConnected, isTrue);

    // Already connected: returning again does nothing.
    await h.vm.lifecycleChanged(AppLifecycleState.paused);
    await h.vm.lifecycleChanged(AppLifecycleState.resumed);
    expect(ble.scans, 1);
  });

  group('home-screen widgets', () {
    test('show whether any light is on', () async {
      final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
      final h = await Harness.start(FakeBle([bulb]));
      await h.vm.start();
      expect(h.widgetService.shown, isEmpty, reason: 'no lights yet');
      await h.vm.addLight(nearby(bulb));
      await settle();
      await h.vm.setPower(h.vm.lights.single, false);
      await h.vm.setPower(h.vm.lights.single, true);
      await settle(); // widget updates run one at a time, after the change
      expect(h.widgetService.shown.last, WidgetStatus.on);
      await h.vm.toggleAll();
      await settle();
      expect(h.widgetService.shown.last, WidgetStatus.off);
      expect(h.widgetService.shown, isNot(contains(WidgetStatus.busy)));
      h.vm.dispose();
    });

    test('taps go through the running app, which connects if needed', () async {
      final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
      final h = await Harness.start(FakeBle([bulb]));
      await h.vm.start();
      await h.vm.addLight(nearby(bulb));
      await h.vm.disconnect();
      await settle();
      bulb.on = false;

      // The widget's background isolate, asking the app.
      final widget = WidgetRepository(service: MemoryHomeWidgetService(), portName: h.widgetPort);
      expect(await widget.askApp(const ToggleAllAction()), WidgetStatus.on);
      await settle();
      expect(h.vm.isConnected, isTrue);
      expect(bulb.on, isTrue);
      expect(await widget.askApp(const ToggleAllAction()), WidgetStatus.off);
      h.vm.dispose();
    });
  });

  test('start loads and connects when there are lights', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final ble = FakeBle([bulb]);
    final h = await Harness.start(ble);
    await h.vm.addLight(nearby(bulb));
    await h.vm.disconnect();

    final h2 = Harness(ble, h.store);
    expect(h2.vm.loaded, isFalse);
    await h2.vm.start();
    expect(h2.vm.loaded, isTrue);
    expect(h2.vm.isConnected, isTrue, reason: h2.vm.status);
    expect(h2.vm.status, isEmpty, reason: 'the header shows the connection');
    expect(h2.vm.connectionLabel, 'Connected');
  });

  test('describes all lights and color temperature in words', () async {
    final a = MockBulb('AA:01', 'BLE Bulb_A9CB'), b = MockBulb('AA:02', 'BLE Bulb_A9CC');
    final h = await Harness.start(FakeBle([a, b]));
    await h.vm.addLight(nearby(a));
    await h.vm.addLight(nearby(b));
    expect(h.vm.allStatus, 'All off');
    await h.vm.setPower(h.vm.lights.first, true);
    expect(h.vm.allStatus, '1 of 2 on · ${h.vm.lights.first.level}%');
    await h.vm.applyPreset(presets.firstWhere((p) => p.name == 'Read'));
    expect(h.vm.allStatus, 'All on · 90%');
    expect(
      [
        (0, 100),
        (350, 100),
        (225, 80),
        (120, 30),
        (90, 5),
      ].map((c) => HomeViewModel.colorName(c.$1, c.$2)),
      ['Red', 'Red', 'Blue', 'Pale green', 'White'],
    );
    expect([2700, 3300, 4500, 6500].map(HomeViewModel.warmth), [
      'Warm',
      'Neutral',
      'Cool',
      'Daylight',
    ]);
  });

  test('saves, uses and deletes the user\'s own presets', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_A9CB');
    final h = await Harness.start(FakeBle([bulb]));
    await h.vm.addLight(nearby(bulb));

    expect(await h.vm.savePreset('  ', level: 40, kelvin: 2900), 'Give the scene a name.');
    expect(await h.vm.savePreset('relax', level: 40, kelvin: 2900), contains('built-in'));

    expect(await h.vm.savePreset(' Dinner ', level: 40, kelvin: 3000), isNull);
    expect(h.vm.status, 'Saved Dinner. Tap it to use it.');
    expect(h.vm.customPresets, [const Preset('Dinner', 40, 3000)]);

    // A name in use is refused, not replaced.
    expect(await h.vm.savePreset('dinner', level: 60, kelvin: 3000), contains('already have'));
    expect(h.vm.customPresets, [const Preset('Dinner', 40, 3000)]);

    await h.vm.applyPreset(h.vm.customPresets.single);
    await settle();
    expect([bulb.on, bulb.kelvin], [true, 3000]);

    // They survive a restart.
    await h.home.save();
    final h2 = Harness(FakeBle([bulb]), h.store);
    await h2.home.load();
    expect(h2.vm.customPresets, [const Preset('Dinner', 40, 3000)]);

    await h.vm.deletePreset(h.vm.customPresets.single);
    expect(h.vm.customPresets, isEmpty);
  });
}
