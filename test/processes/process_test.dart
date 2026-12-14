import 'package:release/release.dart';
import 'package:test/test.dart';

void main() {
  group('ReleaseProcess.parseIds', () {
    test('parses known ids, keeping their order', () {
      expect(ReleaseProcess.parseIds('find-changes, read-pubspec'), [const FindChangesProcess(), const ReadPubspecProcess()]);
    });

    test('every default process can be selected by its id', () {
      expect(ReleaseProcess.parseIds(ReleaseProcess.allProcesses.map((process) => process.id).join(',')), ReleaseProcess.allProcesses);
    });

    test('rejects unknown ids instead of running everything', () {
      expect(() => ReleaseProcess.parseIds('read-pubspec,write-chanelog'), throwsA(isA<ArgumentError>().having((error) => error.message, 'message', contains('write-chanelog'))));
    });

    test('rejects an empty list', () {
      expect(() => ReleaseProcess.parseIds(' , '), throwsArgumentError);
    });

    test('rejects missing, late and repeated prerequisites', () {
      for (final ids in [
        'write-changelog',
        'write-changelog,read-pubspec',
        'read-pubspec,new-version,find-changes',
        'read-pubspec,find-changes,new-version,write-changelog',
        'read-pubspec,find-changes,new-version,create-tag',
        'read-pubspec,commit-and-push',
        'read-pubspec,pub-publish,pub-publish',
      ]) {
        expect(() => ReleaseProcess.parseIds(ids), throwsArgumentError, reason: ids);
      }
    });
  });

  group('Release', () {
    test('turns exceptions into errors and stops', () async {
      final List<ReleaseProcessResult> results = [];
      final bool success = await Release(
        processes: const [_ThrowingProcess(), _ValueProcess()],
        onResult: (process, result) => results.add(result),
      ).release();

      expect(success, isFalse);
      expect(results, hasLength(1));
      expect((results.single as ReleaseProcessResultError).error, isA<StateError>());
    });

    test('passes the values of the previous processes and succeeds', () async {
      final List<ReleaseProcessResult> results = [];
      final bool success = await Release(
        processes: const [_ValueProcess(), _ExpectValueProcess()],
        onResult: (process, result) => results.add(result),
      ).release();

      expect(success, isTrue);
      expect(results.last, isA<ReleaseProcessResultSuccess>());
    });

    test('runs the next processes after a non-stopping error, but still fails', () async {
      final List<ReleaseProcessResult> results = [];
      final bool success = await Release(
        processes: const [_NonStoppingErrorProcess(), _ValueProcess()],
        onResult: (process, result) => results.add(result),
      ).release();

      expect(success, isFalse);
      expect(results, hasLength(2));
      expect(results.last, isA<ReleaseProcessResultSuccess>());
    });

    test('stops without failing when a process is cancelled with stop', () async {
      final List<ReleaseProcessResult> results = [];
      final bool success = await Release(
        processes: const [_StopProcess(), _ThrowingProcess()],
        onResult: (process, result) => results.add(result),
      ).release();

      expect(success, isTrue);
      expect(results, hasLength(1));
    });
  });
}

class _Value with ReleaseProcessResultValue {
  const _Value();
}

class _ThrowingProcess with ReleaseProcess {
  const _ThrowingProcess();

  @override
  String get id => 'throwing';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => throw StateError('Boom');
}

class _ValueProcess with ReleaseProcess {
  const _ValueProcess();

  @override
  String get id => 'value';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => const ReleaseProcessResultSuccess(value: _Value());
}

class _ExpectValueProcess with ReleaseProcess {
  const _ExpectValueProcess();

  @override
  String get id => 'expect-value';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) =>
      findValue<_Value>(previousValues) == null ? ReleaseProcessResultError(error: 'Missing value.') : const ReleaseProcessResultSuccess(value: _Value());
}

class _StopProcess with ReleaseProcess {
  const _StopProcess();

  @override
  String get id => 'stop';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => const ReleaseProcessResultCancelled(stop: true);
}

class _NonStoppingErrorProcess with ReleaseProcess {
  const _NonStoppingErrorProcess();

  @override
  String get id => 'non-stopping-error';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => ReleaseProcessResultError(error: 'Error.', stop: false);
}
