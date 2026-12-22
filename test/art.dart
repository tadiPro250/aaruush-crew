// Draws the launcher icon and launch image with the app's own painter. See tool/art.sh.
import 'dart:io';
import 'dart:ui';

import 'package:aaruush_crew/brand.dart';
import 'package:aaruush_crew/theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('art', (t) => t.runAsync(() async {
        Future<void> save(String name, Size size, void Function(Canvas) draw) async {
          final r = PictureRecorder();
          draw(Canvas(r));
          final png = await (await r.endRecording().toImage(size.width.round(), size.height.round())).toByteData(format: ImageByteFormat.png);
          (File('build/art/$name.png')..parent.createSync(recursive: true)).writeAsBytesSync(png!.buffer.asUint8List());
        }

        // Android moves the picture and the mark separately, so they are drawn apart. It crops the middle 120 of these 180 units.
        const box = Size(180, 180);
        SkyPainter sky(double mark) => SkyPainter(
            grade: Grade(Grade.brand.top, Grade.brand.mid, Grade.brand.low, Grade.brand.glow, 0),
            ground: night, at: .5, sag: 15, below: 48, markWidth: mark, trueColors: true);
        await save('sky', const Size(432, 432), (c) => sky(0).paint(c..scale(432 / 180), box));
        await save('icon', const Size(1024, 1024), (c) => sky(100).paint(c..scale(1024 / 120)..translate(-30, -30), box));
        await save('mark', const Size(396, 222), (c) => paintMark(c..scale(396 / 200)));
      }));
}
