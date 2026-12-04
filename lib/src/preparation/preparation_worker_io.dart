import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'preparation_worker.dart';

/// Whether preparation jobs can run on background isolates here.
const bool preparationIsolatesSupported = true;

/// The processors of this device.
int get preparationProcessorCount => Platform.numberOfProcessors;

int _openPorts = 0;

/// Receive ports of preparation workers that are still open.
int get debugOpenPreparationPorts => _openPorts;

/// A preparation job running on a background isolate.
final class PreparationIsolate {
  PreparationIsolate._(this._isolate, this._port) {
    _subscription = _port.listen(_receive);
  }

  final Isolate _isolate;
  final ReceivePort _port;
  late final StreamSubscription<Object?> _subscription;
  final _result = Completer<PreparationOutcome>();
  bool _closed = false;

  /// The job's outcome: what the worker sent, or a failure when it died
  /// without sending one.
  Future<PreparationOutcome> get result => _result.future;

  void _receive(Object? message) {
    if (_result.isCompleted) return;
    switch (message) {
      case PreparationOutcome():
        _result.complete(message);
      // `onError`: [error, stack] as strings.
      case [final Object? error, final Object? stack]:
        _result.complete(
          PreparationFailure(
            RemoteError('$error', '$stack'),
            '',
            stack?.toString(),
          ),
        );
      // `onExit` before any outcome: the worker died.
      default:
        _result.complete(
          PreparationFailure(
            StateError('The preparation worker exited without a result'),
            '',
            null,
          ),
        );
    }
    _close();
  }

  /// Stops the worker at once and closes its port; [result] completes as
  /// cancelled if it had not completed.
  void kill() {
    if (_closed) return;
    _isolate.kill(priority: Isolate.immediate);
    _close();
    if (!_result.isCompleted) _result.complete(const PreparationCancelled());
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _subscription.cancel();
    _port.close();
    _openPorts--;
  }
}

/// Starts [request] on a new background isolate. Throws (or fails) when
/// the request cannot be sent to it.
Future<PreparationIsolate> spawnPreparationIsolate(
  PreparationRequest request,
) async {
  final port = ReceivePort('HtmlEmail prepare');
  _openPorts++;
  try {
    final isolate = await Isolate.spawn<(SendPort, PreparationRequest)>(
      _workerMain,
      (port.sendPort, request),
      onExit: port.sendPort,
      onError: port.sendPort,
      debugName: 'HtmlEmail prepare',
    );
    return PreparationIsolate._(isolate, port);
  } catch (_) {
    port.close();
    _openPorts--;
    rethrow;
  }
}

/// Runs the job on an isolate without Flutter bindings, for tests of the
/// worker entry itself (it never touches the bindings or `dart:ui`).
Future<PreparationOutcome> debugRunOnPlainIsolate(PreparationRequest request) {
  return Isolate.run(() => runPreparationGuarded(request));
}

/// The worker's entry point: a top-level function, so the spawned isolate
/// captures nothing but its message.
void _workerMain((SendPort, PreparationRequest) message) {
  final (port, request) = message;
  final outcome = runPreparationGuarded(request);
  try {
    // Transfers the result to the calling isolate without copying it.
    Isolate.exit(port, outcome);
  } catch (_) {
    // The outcome holds an object that cannot be sent.
  }
  if (outcome case PreparationFailure(:final error, :final plainText)) {
    final stack = outcome.stackTrace;
    try {
      Isolate.exit(
        port,
        PreparationFailure(
          RemoteError('$error', stack ?? ''),
          plainText,
          stack,
        ),
      );
    } catch (_) {}
  }
  Isolate.exit(port, const PreparationUntransferable());
}
