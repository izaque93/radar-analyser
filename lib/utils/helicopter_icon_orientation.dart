typedef HelicopterIconOrientation = ({
  double rotationDegrees,
  bool flipHorizontally,
});

HelicopterIconOrientation helicopterIconOrientationForHeading(double heading) {
  final rotateAdditional90 = heading >= 180 && heading <= 360;

  return (
    rotationDegrees: heading + (rotateAdditional90 ? 90 : -90),
    flipHorizontally: !rotateAdditional90,
  );
}
