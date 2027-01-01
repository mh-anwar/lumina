import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumina/data/services/home_store.dart';
import 'package:lumina/domain/models/home.dart';

import '../../support/harness.dart';
import '../../support/mock_bulb.dart';

class _LockedStore extends MemoryHomeStore {
  bool locked = false;

  @override
  Future<String?> load() async {
    if (locked) throw StateError('locked');
    return super.load();
  }

  @override
  Future<void> save(String json) async {
    if (locked) throw StateError('locked');
    await super.save(json);
  }
}

void main() {
  test('SEQ never goes backwards across restarts', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final ble = FakeBle([bulb]);
    final store = MemoryHomeStore();
    final h = await Harness.start(ble, store);
    await h.add(bulb);
    await settle();
    expect(bulb.received.length, greaterThan(3));
    final saved = jsonDecode(store.value!) as Map<String, dynamic>;
    await h.connection.disconnect();

    // A new app on the same store starts at or above the reservation.
    final h2 = await Harness.start(ble, store);
    expect(h2.home.home.seq, greaterThanOrEqualTo(saved['seq'] as int));
    await h2.vm.start();
    expect(h2.vm.isConnected, isTrue, reason: 'restoring connects: ${h2.vm.status}');
    final before = bulb.on;
    await h2.vm.setPower(h2.single, !before);
    await settle();
    expect(bulb.on, !before, reason: 'bulb accepted the message (no replay drop)');
  });

  test('a new home gets random keys and is saved at once', () async {
    final store = MemoryHomeStore();
    final h = await Harness.start(FakeBle([]), store);
    expect(h.home.home.netKey, hasLength(32));
    expect(h.home.home.netKey, isNot(h.home.home.appKey));
    expect(store.value, isNotNull);
  });

  test('unreadable home stays intact until explicit restore', () async {
    final store = MemoryHomeStore('{not json');
    final h = Harness(FakeBle([]), store);
    await h.vm.start();
    expect(h.vm.statusIsError, isTrue);
    expect(h.home.loaded, isFalse);
    expect(store.value, '{not json');
    final other = await Harness.start(FakeBle([]));
    expect(await h.vm.restore(other.home.backupCode()), isTrue);
    expect(h.home.home.netKey, other.home.home.netKey);
  });

  test('unlock and retry recovers keys and a failed restore keeps them', () async {
    final store = _LockedStore();
    final original = await Harness.start(FakeBle([]), store);
    final saved = store.value;
    final h = Harness(FakeBle([]), store);
    store.locked = true;
    await h.vm.start();
    expect(h.home.loaded, isFalse);
    store.locked = false;
    await h.vm.start();
    expect(h.home.home, original.home.home);
    final other = await Harness.start(FakeBle([]));
    store.locked = true;
    expect(await h.vm.restore(other.home.backupCode()), isFalse);
    expect(h.home.home, original.home.home);
    expect(store.value, saved);
  });

  test('restoring the same backup twice preserves later reservations', () async {
    final h = await Harness.start(FakeBle([]));
    final code = h.home.backupCode();
    await h.home.restore(code);
    final sent = h.home.nextSeq();
    await h.home.restore(code);
    expect(h.home.nextSeq(), greaterThan(sent));
  });

  test('backup and restore round trip, with a SEQ margin', () async {
    final bulb = MockBulb('AA:01', 'BLE Bulb_7B2E');
    final h = await Harness.start(FakeBle([bulb]));
    await h.add(bulb);
    final code = h.home.backupCode();
    expect(code, startsWith(Home.backupPrefix));
    final seq = h.home.home.seq;

    final h2 = await Harness.start(FakeBle([bulb]));
    expect(await h2.vm.restore(code), isTrue);
    expect(h2.all, hasLength(1));
    expect(h2.home.home.netKey, h.home.home.netKey);
    // Restoring connects at once, which sends messages and reserves more SEQ.
    expect(h2.home.home.seq, greaterThanOrEqualTo(seq + Home.restoreSeqMargin));
    expect(h2.vm.isConnected, isTrue, reason: 'restoring connects: ${h2.vm.status}');
    await h2.vm.setPower(h2.single, true);
    await settle();
    expect(bulb.on, isTrue);
  });
}
