import 'package:flutter_test/flutter_test.dart';
import 'package:radar_vig/utils/helicopter_icon_orientation.dart';

void main() {
  test('mirrors and offsets headings below 180 degrees', () {
    expect(helicopterIconOrientationForHeading(0).rotationDegrees, -90);
    expect(helicopterIconOrientationForHeading(0).flipHorizontally, isTrue);
    expect(helicopterIconOrientationForHeading(179).rotationDegrees, 89);
    expect(helicopterIconOrientationForHeading(179).flipHorizontally, isTrue);
  });

  test('adds 90 degrees without mirroring from 180 through 360', () {
    expect(helicopterIconOrientationForHeading(180).rotationDegrees, 270);
    expect(helicopterIconOrientationForHeading(180).flipHorizontally, isFalse);
    expect(helicopterIconOrientationForHeading(360).rotationDegrees, 450);
    expect(helicopterIconOrientationForHeading(360).flipHorizontally, isFalse);
  });
}
