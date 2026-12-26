import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const brandBlue = Color(0xFF396BF3);

extension AppColors on BuildContext {
  ColorScheme get scheme => Theme.of(this).colorScheme;
  bool get isDark => scheme.brightness == Brightness.dark;
  Color get ink => scheme.onSurface;
  Color get muted => scheme.onSurfaceVariant;
  Color get blue => scheme.primary;
  Color get warning => scheme.error;
  Color get line => scheme.outlineVariant;
  Color get field => scheme.surfaceContainerLow;
  Color get selection => scheme.primaryContainer;
}

class AppMark extends CustomPainter {
  const AppMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64, size.height / 64);
    const rect = Rect.fromLTWH(0, 0, 64, 64);
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF659AFF), Color(0xFF345FEF), Color(0xFF284BD9)],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(17)),
      paint,
    );
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    canvas.drawArc(
      const Rect.fromLTWH(12.5, 12.5, 39, 39),
      -0.1,
      math.pi * 1.70,
      false,
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(23, 31)
        ..lineTo(31, 39)
        ..lineTo(50, 18),
      paint,
    );
    canvas.drawCircle(
      const Offset(50, 18),
      3.8,
      Paint()..color = const Color(0xFF8BFFE5),
    );
  }

  @override
  bool shouldRepaint(AppMark oldDelegate) => false;
}

/// A lakeside panorama anchored to the right of the summary.
class AlpineLake extends CustomPainter {
  const AlpineLake({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFBCDFFF), Color(0xFFEAF6FF), Color(0xFFACDBFF)],
          stops: [0, .6, 1],
        ).createShader(rect),
    );
    canvas.save();
    final scale = size.height / 164;
    final wide = math.min(1.18, size.width / 840);
    canvas.translate(size.width - 550 * scale * wide, 0);
    canvas.scale(scale * wide, scale);
    void shape(int color, List<double> points) {
      final p = Path()..moveTo(points.first, points[1]);
      for (var i = 2; i < points.length; i += 2) {
        p.lineTo(points[i], points[i + 1]);
      }
      canvas.drawPath(p..close(), Paint()..color = Color(color));
    }

    void slab(double x, double y, double width, double height, int color) {
      canvas.drawRect(
        Rect.fromLTWH(x, y, width, height),
        Paint()..color = Color(color),
      );
    }

    void cloud(double x, double y, double k) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(k);
      canvas.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(7, -7, 16, -5)
          ..cubicTo(29, -28, 52, -21, 58, -12)
          ..quadraticBezierTo(75, -16, 83, -6)
          ..quadraticBezierTo(96, -6, 100, 0)
          ..close(),
        Paint()..color = const Color(0x99FFFFFF),
      );
      canvas.restore();
    }

    for (final (r, c) in [
      (34.0, 0x28FFFFFF),
      (26.0, 0x44FFFFFF),
      (20.0, 0xFFFFE1A0),
    ]) {
      canvas.drawCircle(const Offset(356, 43), r, Paint()..color = Color(c));
    }
    cloud(391, 27, .75);
    cloud(100, 54, .93);
    cloud(303, 62, .66);
    cloud(471, 18, .5);
    for (final (x, y, s) in [
      (191.0, 27.0, 1.0),
      (205.0, 22.0, .64),
      (179.0, 37.0, .6),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x - 6 * s, y - 2 * s)
          ..quadraticBezierTo(x - 2 * s, y - 2 * s, x, y + 2 * s)
          ..quadraticBezierTo(x + 2 * s, y - 2 * s, x + 6 * s, y - 3 * s),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.45 * s
          ..color = const Color(0xFF547AA7),
      );
    }
    shape(0xFFBBD9FA, [
      -60,
      83,
      40,
      64,
      107,
      72,
      144,
      56,
      197,
      81,
      275,
      56,
      342,
      70,
      397,
      46,
      457,
      64,
      505,
      43,
      550,
      41,
      550,
      122,
      -60,
      119,
    ]);
    shape(0xFF96C0F4, [
      0,
      114,
      155,
      77,
      191,
      70,
      225,
      43,
      234,
      47,
      266,
      24,
      285,
      37,
      294,
      39,
      321,
      62,
      333,
      58,
      366,
      76,
      467,
      111,
      0,
      116,
    ]);
    shape(0xFF76A7E8, [
      266,
      24,
      285,
      37,
      294,
      39,
      321,
      62,
      333,
      58,
      366,
      76,
      430,
      100,
      314,
      90,
      272,
      59,
      282,
      61,
      262,
      41,
    ]);
    shape(0xFFF1FAFF, [
      203,
      60,
      225,
      43,
      234,
      47,
      266,
      24,
      285,
      37,
      294,
      39,
      309,
      52,
      285,
      44,
      288,
      51,
      265,
      35,
      251,
      55,
      251,
      47,
      239,
      54,
      225,
      49,
    ]);
    shape(0xFF8BB6ED, [
      314,
      98,
      395,
      51,
      404,
      51,
      428,
      34,
      454,
      51,
      481,
      59,
      534,
      83,
      549,
      113,
      322,
      106,
    ]);
    shape(0xFFD8EEFF, [
      376,
      63,
      395,
      51,
      404,
      51,
      428,
      34,
      454,
      51,
      432,
      43,
      433,
      50,
      425,
      45,
      407,
      59,
      397,
      56,
    ]);
    shape(0xFF739FDA, [428, 34, 454, 51, 481, 59, 519, 84, 478, 77, 441, 58]);
    shape(0xFF77ABE5, [
      0,
      64,
      74,
      71,
      141,
      61,
      178,
      70,
      228,
      86,
      271,
      76,
      314,
      91,
      350,
      98,
      394,
      107,
      0,
      115,
    ]);
    shape(0xFF508BD3, [
      39,
      75,
      153,
      84,
      189,
      93,
      217,
      90,
      264,
      96,
      299,
      108,
      365,
      111,
      0,
      116,
    ]);
    shape(0xFF649DDF, [
      266,
      112,
      303,
      101,
      340,
      91,
      377,
      90,
      419,
      71,
      445,
      76,
      527,
      51,
      550,
      63,
      550,
      115,
    ]);
    shape(0xFF3C7DC0, [
      302,
      111,
      361,
      102,
      411,
      84,
      446,
      88,
      550,
      65,
      550,
      113,
    ]);
    canvas.drawRect(
      const Rect.fromLTWH(-100, 110, 651, 54),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFB8EBFF), Color(0xFF68BBF4)],
        ).createShader(const Rect.fromLTWH(0, 110, 550, 54)),
    );
    shape(0x506090E6, [
      112,
      110,
      309,
      110,
      261,
      113,
      253,
      118,
      206,
      119,
      225,
      124,
      149,
      129,
    ]);
    shape(0xFF549FDB, [
      343,
      110,
      550,
      110,
      550,
      131,
      391,
      126,
      408,
      121,
      351,
      116,
      388,
      115,
    ]);
    final random = math.Random(17);
    for (var i = 0; i < 45; i++) {
      slab(
        111 + random.nextDouble() * 316,
        111 + random.nextDouble() * 50,
        4 + random.nextDouble() * 32,
        random.nextDouble() + .3,
        0x80FFFFFF,
      );
    }
    void pine(double x, double y, double h, int color) {
      final w = h * .19;
      shape(color, [
        x,
        y - h,
        x - w * .67,
        y - h * .52,
        x - w * .39,
        y - h * .56,
        x - w * .9,
        y - h * .25,
        x - w * .63,
        y - h * .27,
        x - w,
        y,
        x + w,
        y,
        x + w * .59,
        y - h * .28,
        x + w * .9,
        y - h * .25,
        x + w * .39,
        y - h * .56,
        x + w * .62,
        y - h * .52,
      ]);
      slab(x - h * .018, y - 2, h * .036, h * .115, color);
    }

    for (var i = 0; i < 53; i++) {
      final x = 353 + i * 4.0;
      pine(
        x,
        111 - (x - 350) * .09,
        8 + random.nextDouble() * (10 + (x - 350) * .12),
        0xFF3771B5,
      );
    }
    shape(0xFF2F67AC, [
      321,
      133,
      366,
      121,
      403,
      109,
      445,
      101,
      491,
      103,
      550,
      75,
      550,
      164,
      268,
      164,
      298,
      146,
      351,
      139,
    ]);
    shape(0xFF66B7AC, [
      299,
      146,
      368,
      121,
      416,
      105,
      463,
      105,
      506,
      97,
      521,
      110,
      484,
      142,
      357,
      151,
    ]);
    shape(0xFF8DCFB2, [
      320,
      139,
      417,
      105,
      446,
      106,
      482,
      100,
      433,
      122,
      398,
      125,
    ]);
    for (final (x, y, h) in [
      (383.0, 114.0, 29.0),
      (400.0, 110.0, 46.0),
      (463.0, 106.0, 40.0),
      (477.0, 110.0, 55.0),
    ]) {
      pine(x, y, h, 0xFF236297);
    }
    // The little cabin at the water's edge.
    slab(438, 72, 5, 13, 0xFF9B5355);
    shape(0xFFFFE3B2, [407, 90, 420, 77, 433, 90, 433, 111, 407, 111]);
    slab(433, 91, 23, 20, 0xFFCC7D53);
    shape(0xFFF87548, [420, 76, 445, 76, 460, 93, 432, 93]);
    shape(0xFFAE4936, [
      402,
      93,
      418,
      74,
      422,
      75,
      437,
      93,
      431,
      93,
      420,
      80,
      407,
      93,
    ]);
    slab(418, 96, 7, 15, 0xFF6E5260);
    slab(410, 95, 5, 7, 0xFFFEAB48);
    slab(438, 96, 6, 7, 0xFFFFDF7D);
    slab(448, 96, 5, 7, 0xFFFFDF7D);
    shape(0xFFFFDA9D, [
      418,
      111,
      425,
      111,
      437,
      115,
      399,
      122,
      427,
      126,
      409,
      133,
      381,
      135,
      398,
      127,
      385,
      123,
      427,
      115,
    ]);
    shape(0xFF22629A, [
      309,
      158,
      358,
      142,
      399,
      138,
      449,
      127,
      496,
      105,
      550,
      91,
      550,
      164,
      285,
      164,
    ]);
    for (final (x, h) in [
      (347.0, 23.0),
      (363.0, 31.0),
      (449.0, 35.0),
      (466.0, 45.0),
      (482.0, 80.0),
      (502.0, 62.0),
      (530.0, 112.0),
      (552.0, 95.0),
    ]) {
      pine(x, 148 - (x - 350) * .12, h, 0xFF1D568C);
    }
    shape(0xFF17467D, [372, 164, 470, 143, 510, 130, 550, 113, 550, 164]);
    pine(511, 153, 90, 0xFF17467D);
    pine(548, 153, 124, 0xFF143D70);
    // Sail and reflection.
    shape(0xFF355D9D, [256, 131, 282, 131, 277, 135, 261, 135]);
    shape(0xFFFFFFFF, [258, 129, 271, 109, 271, 129]);
    shape(0xFFFFB36D, [273, 116, 280, 129, 273, 129]);
    slab(261, 137, 14, 1.5, 0x8DFFFFFF);
    canvas.restore();
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: dark
              ? const [
                  Color(0xFF1C2D49),
                  Color(0xFF1C2D49),
                  Color(0xFA1C2D49),
                  Color(0x78112C56),
                ]
              : const [
                  Color(0xFFEBF3FF),
                  Color(0xFFEBF3FF),
                  Color(0xF4EBF3FF),
                  Color(0x00EBF3FF),
                ],
          stops: const [0, .30, .42, .67],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(AlpineLake oldDelegate) => dark != oldDelegate.dark;
}

class EmptyPage extends CustomPainter {
  const EmptyPage({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 156, size.height / 116);
    void box(Rect r, double radius, int color) => canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(radius)),
      Paint()..color = Color(color),
    );
    canvas.drawOval(
      const Rect.fromLTWH(20, 95, 118, 13),
      Paint()..color = dark ? const Color(0xFF202C42) : const Color(0xFFEFF4FE),
    );
    canvas.save();
    canvas.translate(75, 54);
    canvas.rotate(-.24);
    box(
      const Rect.fromLTWH(-33, -37, 64, 80),
      10,
      dark ? 0xFF3C5277 : 0xFFCBDEFF,
    );
    canvas.rotate(.36);
    box(const Rect.fromLTWH(-30, -39, 64, 81), 10, 0xFF87ADFB);
    box(
      const Rect.fromLTWH(-28, -37, 60, 76),
      8,
      dark ? 0xFF233853 : 0xFFFAFCFF,
    );
    box(const Rect.fromLTWH(-12, -44, 28, 12), 5, 0xFF5A8FF4);
    for (var i = 0; i < 3; i++) {
      final t = -21.0 + i * 17;
      box(Rect.fromLTWH(-17, t, 8, 8), 2.5, 0xFF9DBFFF);
      box(Rect.fromLTWH(-3, t + 2, i == 2 ? 14 : 24, 4), 2, 0xFFCCDEFC);
    }
    canvas.restore();
    canvas.drawCircle(const Offset(104, 81), 22, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(104, 81), 19, Paint()..color = brandBlue);
    canvas.drawPath(
      Path()
        ..moveTo(95, 81)
        ..lineTo(102, 87)
        ..lineTo(113, 75),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (final (x, y, r, c) in [
      (25.0, 50.0, 7.0, 0xFFFFC565),
      (130.0, 28.0, 8.0, 0xFF96BAFF),
      (28.0, 83.0, 4.0, 0xFF96BAFF),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x - r, y)
          ..quadraticBezierTo(x, y, x, y - r)
          ..quadraticBezierTo(x, y, x + r, y)
          ..quadraticBezierTo(x, y, x, y + r)
          ..quadraticBezierTo(x, y, x - r, y),
        Paint()..color = Color(c),
      );
    }
  }

  @override
  bool shouldRepaint(EmptyPage oldDelegate) => dark != oldDelegate.dark;
}
