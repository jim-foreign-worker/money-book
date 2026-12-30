import 'package:material_ui/material_ui.dart';

/// Google 로그인 단추에 쓰는 공식 4색 G 로고. 브랜드 규정에 따라 색과 모양을 바꾸지 않는다.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _GoogleLogoPainter());
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    void fill(int color, Path path) => canvas.drawPath(path..close(), Paint()..color = Color(color));
    fill(
        0xFFEA4335,
        Path()
          ..moveTo(24, 9.5)
          ..relativeCubicTo(3.54, 0, 6.71, 1.22, 9.21, 3.6)
          ..relativeLineTo(6.85, -6.85)
          ..cubicTo(35.9, 2.38, 30.47, 0, 24, 0)
          ..cubicTo(14.62, 0, 6.51, 5.38, 2.56, 13.22)
          ..relativeLineTo(7.98, 6.19)
          ..cubicTo(12.43, 13.72, 17.74, 9.5, 24, 9.5));
    fill(
        0xFF4285F4,
        Path()
          ..moveTo(46.98, 24.55)
          ..relativeCubicTo(0, -1.57, -.15, -3.09, -.38, -4.55)
          ..lineTo(24, 20)
          ..relativeLineTo(0, 9.02)
          ..relativeLineTo(12.94, 0)
          ..relativeCubicTo(-.58, 2.96, -2.26, 5.48, -4.78, 7.18)
          ..relativeLineTo(7.73, 6)
          ..relativeCubicTo(4.51, -4.18, 7.09, -10.36, 7.09, -17.65));
    fill(
        0xFFFBBC05,
        Path()
          ..moveTo(10.53, 28.59)
          ..relativeCubicTo(-.48, -1.45, -.76, -2.99, -.76, -4.59)
          ..relativeCubicTo(0, -1.6, .27, -3.14, .76, -4.59)
          ..relativeLineTo(-7.98, -6.19)
          ..cubicTo(.92, 16.46, 0, 20.12, 0, 24)
          ..relativeCubicTo(0, 3.88, .92, 7.54, 2.56, 10.78)
          ..relativeLineTo(7.97, -6.19));
    fill(
        0xFF34A853,
        Path()
          ..moveTo(24, 48)
          ..relativeCubicTo(6.48, 0, 11.93, -2.13, 15.89, -5.81)
          ..relativeLineTo(-7.73, -6)
          ..relativeCubicTo(-2.15, 1.45, -4.92, 2.3, -8.16, 2.3)
          ..relativeCubicTo(-6.26, 0, -11.57, -4.22, -13.47, -9.91)
          ..relativeLineTo(-7.98, 6.19)
          ..cubicTo(6.51, 42.62, 14.62, 48, 24, 48));
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter oldDelegate) => false;
}
