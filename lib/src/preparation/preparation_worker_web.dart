import 'preparation_worker.dart';

/// Whether preparation jobs can run on background isolates here: never on
/// the web, where jobs run on the calling isolate in phases.
const bool preparationIsolatesSupported = false;

/// The processors of this device, as far as the scheduler cares.
int get preparationProcessorCount => 1;

/// Receive ports of preparation workers that are still open.
int get debugOpenPreparationPorts => 0;

/// A preparation job running on a background isolate (none on the web).
final class PreparationIsolate {
  PreparationIsolate._();

  /// The job's outcome.
  Future<PreparationOutcome> get result =>
      Future.error(UnsupportedError('No isolates on the web'));

  /// Stops the worker.
  void kill() {}
}

/// Isolates are not available on the web.
Future<PreparationIsolate> spawnPreparationIsolate(
  PreparationRequest request,
) => Future.error(UnsupportedError('No isolates on the web'));

/// Isolates are not available on the web.
Future<PreparationOutcome> debugRunOnPlainIsolate(PreparationRequest request) =>
    Future.error(UnsupportedError('No isolates on the web'));

// Keeps the private constructor referenced for the analyzer.
// ignore: unused_element
PreparationIsolate _unused() => PreparationIsolate._();
