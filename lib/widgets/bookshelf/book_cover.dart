import 'dart:io';

import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/models/book.dart';
import 'package:flutter/material.dart';

class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.book,
    this.height,
    this.width,
    this.radius,
  });

  final Book book;
  final double? height;
  final double? width;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final double effectiveRadius = radius ?? 8;
    final BorderRadius borderRadius = BorderRadius.circular(effectiveRadius);
    final File file = File(book.coverFullPath);

    Widget child;

    if (file.existsSync()) {
      child = Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: FileImage(file),
            fit: BoxFit.cover,
          ),
        ),
      );
    } else {
      const inks = [
        Color(0xFF393062),
        Color(0xFF24494A),
        Color(0xFF733E43),
        Color(0xFF3F5076),
        Color(0xFF755335),
        Color(0xFF4A3962),
      ];
      final ink = Prefs().eInkMode
          ? Colors.black
          : inks[book.title.hashCode % inks.length];
      child = LayoutBuilder(builder: (context, bounds) {
        final w = bounds.maxWidth;
        return DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(ink, Colors.white, .15)!, ink],
          )),
          child: CustomPaint(
            painter: const _CoverLines(),
            child: Padding(
              padding: EdgeInsets.fromLTRB(w * .135, w * .15, w * .1, w * .1),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (Prefs().showBookTitleOnDefaultCover)
                      Expanded(
                          flex: 3,
                          child: Text(book.title,
                              textScaler: TextScaler.noScaling,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontFamily: 'serif',
                                  fontSize: w * .136,
                                  height: 1.13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white))),
                    const Spacer(),
                    if (Prefs().showAuthorOnDefaultCover &&
                        bounds.maxHeight > w * .65)
                      Text(book.author,
                          maxLines: 1,
                          textScaler: TextScaler.noScaling,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: w * .078,
                              letterSpacing: w * .005,
                              color: Colors.white)),
                  ]),
            ),
          ),
        );
      });
    }

    final RoundedSuperellipseBorder borderShape = RoundedSuperellipseBorder(
      borderRadius: borderRadius,
      side: const BorderSide(
        width: 0.3,
        color: Colors.grey,
      ),
    );

    return SizedBox(
      height: height,
      width: width,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: borderShape,
        ),
        child: ClipRSuperellipse(
          borderRadius: borderRadius,
          child: child,
        ),
      ),
    );
  }
}

class _CoverLines extends CustomPainter {
  const _CoverLines();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = const Color(0x35FFFFFF);
    canvas.drawCircle(Offset(w * .72, h * .53), w * .093,
        paint..color = const Color(0xF5FFE7BC));
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .005
      ..color = const Color(0x60FFFFFF);
    for (int i = 0; i < 13; ++i) {
      final y = h * (.52 + i * .016);
      canvas.drawPath(
          Path()
            ..moveTo(0, y)
            ..cubicTo(w * .39, y - h * .06, w * .51, y + h * .22, w,
                y + h * (.065 - .007 * i)),
          paint);
    }
    paint
      ..style = PaintingStyle.fill
      ..color = const Color(0x24000000);
    canvas.drawRect(Rect.fromLTWH(w * .047, 0, w * .018, h), paint);
    canvas.drawRect(Rect.fromLTWH(w * .064, 0, w * .009, h),
        paint..color = const Color(0x33FFFFFF));
  }

  @override
  bool shouldRepaint(_CoverLines oldDelegate) => false;
}
