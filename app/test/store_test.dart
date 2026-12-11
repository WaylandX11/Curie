import 'dart:math';

import 'package:curie/src/services/store.dart';
import 'package:curie/src/services/vault.dart';
import 'package:flutter_test/flutter_test.dart';

/// Хранилище, которое нарочно пишет медленно и запоминает порядок вызовов.
class _RecordingVault extends Vault {
  final List<int> started = [];
  final List<int> finished = [];
  int _inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<void> write(Map<String, dynamic> data) async {
    final id = int.parse(data['deviceId'] as String);
    started.add(id);
    _inFlight++;
    maxInFlight = max(maxInFlight, _inFlight);
    // Первая запись медленнее: без очереди вторая обгонит её и перезапишет.
    await Future<void>.delayed(Duration(milliseconds: id == 1 ? 40 : 5));
    finished.add(id);
    _inFlight--;
  }
}

void main() {
  test('parallel updates write state one at a time, in order', () async {
    final vault = _RecordingVault();
    final store = Store(vault: vault);

    final first = store.update((s) => s.copyWith(deviceId: '1'));
    final second = store.update((s) => s.copyWith(deviceId: '2'));
    await Future.wait([first, second]);

    expect(vault.maxInFlight, 1, reason: 'записи не должны идти параллельно');
    expect(vault.started, [1, 2]);
    expect(vault.finished, [1, 2]);
    expect(store.state.value.deviceId, '2');
  });

  test('a failed write does not stop the next one', () async {
    final vault = _FailingVault();
    final store = Store(vault: vault);

    await expectLater(
      store.update((s) => s.copyWith(deviceId: '1')),
      throwsA(isA<StateError>()),
    );
    await store.update((s) => s.copyWith(deviceId: '2'));

    expect(vault.finished, [2]);
  });
}

class _FailingVault extends Vault {
  final List<int> finished = [];

  @override
  Future<void> write(Map<String, dynamic> data) async {
    final id = int.parse(data['deviceId'] as String);
    if (id == 1) throw StateError('disk is full');
    finished.add(id);
  }
}
