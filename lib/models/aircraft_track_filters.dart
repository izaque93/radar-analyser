import 'aircraft_track.dart';

/// Critérios opcionais de exibição de pistas; os critérios ativos são aplicados
/// em conjunto (AND).
class AircraftTrackFilters {
  final bool codeAEnabled;
  final String codeA;
  final bool altitudeEnabled;
  final double? minimumFlightLevel;
  final double? maximumFlightLevel;
  final bool psrEnabled;
  final bool ssrEnabled;
  final bool combinedEnabled;

  const AircraftTrackFilters({
    this.codeAEnabled = false,
    this.codeA = '',
    this.altitudeEnabled = false,
    this.minimumFlightLevel,
    this.maximumFlightLevel,
    this.psrEnabled = false,
    this.ssrEnabled = false,
    this.combinedEnabled = false,
  });

  /// Informa se [track] atende a todos os critérios ativados.
  bool matches(AircraftTrack track) {
    if (codeAEnabled && track.squawk != codeA) return false;
    if (altitudeEnabled) {
      if (!track.hasFlightLevel ||
          (minimumFlightLevel == null && maximumFlightLevel == null)) {
        return false;
      }
      if (minimumFlightLevel != null &&
          track.flightLevel < minimumFlightLevel!) {
        return false;
      }
      if (maximumFlightLevel != null &&
          track.flightLevel > maximumFlightLevel!) {
        return false;
      }
    }
    if (psrEnabled && track.hasPsrDetection != true) return false;
    if (ssrEnabled && track.hasSsrDetection != true) return false;
    if (combinedEnabled && track.hasCombinedDetection != true) return false;
    return true;
  }
}
