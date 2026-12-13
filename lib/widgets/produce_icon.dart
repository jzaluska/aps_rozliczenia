import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/truck.dart';

/// Recognized fruit and vegetable produce types rendered as crisp vector icons.
enum ProduceType {
  lemon,
  mandarin,
  orange,
  grapefruit,
  tomato,
  cucumber,
  redPepper,
  yellowPepper,
  greenPepper,
  redGrape,
  whiteGrape,
}

extension ProduceTypeLabel on ProduceType {
  String get polishName => switch (this) {
        ProduceType.lemon => 'Cytryna',
        ProduceType.mandarin => 'Mandarynka',
        ProduceType.orange => 'Pomarańcza',
        ProduceType.grapefruit => 'Grejpfrut',
        ProduceType.tomato => 'Pomidor',
        ProduceType.cucumber => 'Ogórek',
        ProduceType.redPepper => 'Papryka czerwona',
        ProduceType.yellowPepper => 'Papryka żółta',
        ProduceType.greenPepper => 'Papryka zielona',
        ProduceType.redGrape => 'Winogrono czerwone',
        ProduceType.whiteGrape => 'Winogrono białe',
      };
}

String _normalizePolish(String text) {
  return text
      .toLowerCase()
      .replaceAll('ą', 'a')
      .replaceAll('ć', 'c')
      .replaceAll('ę', 'e')
      .replaceAll('ł', 'l')
      .replaceAll('ń', 'n')
      .replaceAll('ó', 'o')
      .replaceAll('ś', 's')
      .replaceAll('ź', 'z')
      .replaceAll('ż', 'z')
      .trim();
}

/// Maps a single cargo name (`towar`) to one or more matching [ProduceType]s.
/// Supports Polish/English variants, plural forms, missing diacritics, and
/// combined names like "papryka czerwona i żółta".
List<ProduceType> resolveProduceTypes(String rawName) {
  final n = _normalizePolish(rawName);
  if (n.isEmpty) return const [];

  final matches = <ProduceType>[];

  if (n.contains('cytryn') || n.contains('lemon')) {
    matches.add(ProduceType.lemon);
  }
  if (n.contains('mandaryn') ||
      n.contains('klementyn') ||
      n.contains('tangerin')) {
    matches.add(ProduceType.mandarin);
  }
  if (n.contains('pomarancz') || n.contains('orange')) {
    matches.add(ProduceType.orange);
  }
  if (n.contains('grejpfrut') ||
      n.contains('grejfrut') ||
      n.contains('grapefruit')) {
    matches.add(ProduceType.grapefruit);
  }
  if (n.contains('pomidor') || n.contains('tomato')) {
    matches.add(ProduceType.tomato);
  }
  if (n.contains('ogor') || n.contains('cucumber')) {
    matches.add(ProduceType.cucumber);
  }
  if (n.contains('papryk') || n.contains('pepper')) {
    final hasYellow = n.contains('zolt') || n.contains('yellow');
    final hasRed = n.contains('czerwon') || n.contains('red');
    final hasGreen = n.contains('zielon') || n.contains('green');

    if (hasRed) matches.add(ProduceType.redPepper);
    if (hasYellow) matches.add(ProduceType.yellowPepper);
    if (hasGreen) matches.add(ProduceType.greenPepper);
    if (!hasRed && !hasYellow && !hasGreen) {
      matches.add(ProduceType.redPepper);
    }
  }
  if (n.contains('winogron') || n.contains('grape')) {
    final hasRed = n.contains('czerwon') ||
        n.contains('ciemn') ||
        n.contains('fiolet') ||
        n.contains('czarn') ||
        n.contains('rozow') ||
        n.contains('red') ||
        n.contains('dark') ||
        n.contains('black') ||
        n.contains('purple');
    final hasWhite = n.contains('bial') ||
        n.contains('zielon') ||
        n.contains('jasn') ||
        n.contains('white') ||
        n.contains('green');

    if (hasRed) matches.add(ProduceType.redGrape);
    if (hasWhite) matches.add(ProduceType.whiteGrape);
    // Any unspecified grape variety (e.g. "winogrono", "winogrono bezpestkowe")
    // defaults to white grapes per domain convention.
    if (!hasRed && !hasWhite) {
      matches.add(ProduceType.whiteGrape);
    }
  }

  return matches;
}

/// Summarizes recognized produce icons and any unrecognized product labels for a truck.
class TruckProduceSummary {
  const TruckProduceSummary({
    required this.icons,
    required this.unknownNames,
  });

  /// Deduplicated produce types in order of appearance, paired with tooltip labels.
  final List<({ProduceType type, String tooltip})> icons;

  /// Raw names of goods that did not match any known produce icon.
  final List<String> unknownNames;

  static final Expando<TruckProduceSummary> _summaryCache =
      Expando<TruckProduceSummary>();

  bool get isEmpty => icons.isEmpty && unknownNames.isEmpty;

  factory TruckProduceSummary.fromGoods(List<GoodItem> goods) {
    final cached = _summaryCache[goods];
    if (cached != null) return cached;
    final tooltipPartsByType = <ProduceType, List<String>>{};
    final orderedTypes = <ProduceType>[];
    final unknownNames = <String>[];

    for (final good in goods) {
      final name = good.towar.trim();
      if (name.isEmpty) continue;

      final labelWithPalettes = good.iloscPalet.trim().isNotEmpty
          ? '$name (${good.iloscPalet.trim()} pal.)'
          : name;

      final matched = resolveProduceTypes(name);
      if (matched.isEmpty) {
        unknownNames.add(name);
      } else {
        for (final type in matched) {
          if (!tooltipPartsByType.containsKey(type)) {
            orderedTypes.add(type);
            tooltipPartsByType[type] = [];
          }
          tooltipPartsByType[type]!.add(labelWithPalettes);
        }
      }
    }

    final summary = TruckProduceSummary(
      icons: orderedTypes
          .map(
            (type) => (
              type: type,
              tooltip: tooltipPartsByType[type]!.join(', '),
            ),
          )
          .toList(),
      unknownNames: unknownNames,
    );
    _summaryCache[goods] = summary;
    return summary;
  }
}

/// Renders a single colorful, high-contrast vector produce icon.
class ProduceIcon extends StatelessWidget {
  const ProduceIcon({
    super.key,
    required this.type,
    this.size = 22,
    this.tooltip,
  });

  final ProduceType type;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final widget = RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          isComplex: true,
          painter: _ProduceIconPainter(type),
        ),
      ),
    );

    final message = tooltip;
    if (message == null || message.isEmpty) return widget;
    return Tooltip(message: message, child: widget);
  }
}

/// Compact row of produce icons for truck cards and calendar pills.
class TruckProduceIconsRow extends StatelessWidget {
  const TruckProduceIconsRow({
    super.key,
    required this.goods,
    this.iconSize = 22,
    this.spacing = 4,
    this.showUnknownChips = true,
    this.enableTooltips = true,
    this.maxIcons,
  });

  final List<GoodItem> goods;
  final double iconSize;
  final double spacing;
  final bool showUnknownChips;
  final bool enableTooltips;
  final int? maxIcons;

  @override
  Widget build(BuildContext context) {
    final summary = TruckProduceSummary.fromGoods(goods);
    if (summary.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final icons = maxIcons != null && summary.icons.length > maxIcons!
        ? summary.icons.take(maxIcons!).toList()
        : summary.icons;
    final extraCount = summary.icons.length - icons.length;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < icons.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          ProduceIcon(
            type: icons[i].type,
            size: iconSize,
            tooltip: enableTooltips ? icons[i].tooltip : null,
          ),
        ],
        if (extraCount > 0) ...[
          SizedBox(width: spacing),
          Text(
            '+$extraCount',
            style: TextStyle(
              fontSize: iconSize * 0.65,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (showUnknownChips && summary.unknownNames.isNotEmpty) ...[
          if (icons.isNotEmpty) SizedBox(width: spacing + 2),
          Flexible(
            child: Tooltip(
              message: summary.unknownNames.join(', '),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    summary.unknownNames.length == 1
                        ? summary.unknownNames.first
                        : '${summary.unknownNames.first} +${summary.unknownNames.length - 1}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Hand-tuned vector painters on a normalized 24x24 canvas.
/// Each citrus fruit uses a distinct silhouette + color combination so lemon,
/// mandarin, orange, and grapefruit are immediately distinguishable even at 15px.
class _ProduceIconPainter extends CustomPainter {
  const _ProduceIconPainter(this.type);

  final ProduceType type;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    switch (type) {
      case ProduceType.lemon:
        _paintLemon(canvas);
      case ProduceType.mandarin:
        _paintMandarin(canvas);
      case ProduceType.orange:
        _paintOrangeSlice(canvas);
      case ProduceType.grapefruit:
        _paintGrapefruitWedge(canvas);
      case ProduceType.tomato:
        _paintTomato(canvas);
      case ProduceType.cucumber:
        _paintCucumber(canvas);
      case ProduceType.redPepper:
        _paintBellPepper(
          canvas,
          lightColor: const Color(0xFFFF5959),
          midColor: const Color(0xFFE52424),
          darkColor: const Color(0xFFB71C1C),
          outlineColor: const Color(0xFF6E0E0E),
        );
      case ProduceType.yellowPepper:
        _paintBellPepper(
          canvas,
          lightColor: const Color(0xFFFFF36B),
          midColor: const Color(0xFFFFD41F),
          darkColor: const Color(0xFFE5A100),
          outlineColor: const Color(0xFF7A5200),
        );
      case ProduceType.greenPepper:
        _paintBellPepper(
          canvas,
          lightColor: const Color(0xFF81C784),
          midColor: const Color(0xFF43A047),
          darkColor: const Color(0xFF2E7D32),
          outlineColor: const Color(0xFF1B5E20),
        );
      case ProduceType.redGrape:
        _paintGrapes(
          canvas,
          lightColor: const Color(0xFFFF6F91),
          midColor: const Color(0xFFC2185B),
          darkColor: const Color(0xFF6A1B4D),
          outlineColor: const Color(0xFF4A0D32),
        );
      case ProduceType.whiteGrape:
        _paintGrapes(
          canvas,
          lightColor: const Color(0xFFF4FF81),
          midColor: const Color(0xFFAED581),
          darkColor: const Color(0xFF689F38),
          outlineColor: const Color(0xFF33691E),
        );
    }

    canvas.restore();
  }

  /// Pointed bright-yellow lemon with a small green leaf.
  void _paintLemon(Canvas canvas) {
    // Leaf behind top-right shoulder
    final leafPath = Path()
      ..moveTo(15.2, 7.6)
      ..quadraticBezierTo(17.4, 2.8, 21.8, 4.3)
      ..quadraticBezierTo(19.6, 8.6, 15.2, 7.6)
      ..close();
    canvas.drawPath(
      leafPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF66BB6A), Color(0xFF2E7D32)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ).createShader(const Rect.fromLTWH(14, 2, 8, 7)),
    );
    canvas.drawPath(
      leafPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF1B5E20),
    );

    // Rotated pointed oval body
    canvas.save();
    canvas.translate(11.6, 13.4);
    canvas.rotate(-0.46);

    final body = Path()
      ..moveTo(-9.4, 0)
      ..cubicTo(-8.2, -1.2, -6.5, -5.8, 0, -5.8)
      ..cubicTo(6.5, -5.8, 8.2, -1.2, 9.4, 0)
      ..cubicTo(8.2, 1.2, 6.5, 5.8, 0, 5.8)
      ..cubicTo(-6.5, 5.8, -8.2, 1.2, -9.4, 0)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.4),
          radius: 0.95,
          colors: [Color(0xFFFFFA78), Color(0xFFFFDF2B), Color(0xFFE6B400)],
        ).createShader(const Rect.fromLTWH(-10, -6, 20, 12)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF7D5A00),
    );

    // Glossy upper highlight
    final shine = Path()
      ..moveTo(-4.6, -2.5)
      ..quadraticBezierTo(-0.8, -4.4, 3.6, -2.7);
    canvas.drawPath(
      shine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.7),
    );

    // Subtle rind dots
    final dotPaint = Paint()..color = const Color(0xFFC49400);
    canvas.drawCircle(const Offset(2.6, 2.2), 0.55, dotPaint);
    canvas.drawCircle(const Offset(4.4, 1.0), 0.5, dotPaint);
    canvas.drawCircle(const Offset(1.2, 3.1), 0.5, dotPaint);

    canvas.restore();
  }

  /// Squat deep-tangerine mandarin with a signature pair of green leaves on top.
  void _paintMandarin(Canvas canvas) {
    final body = Path()
      ..moveTo(12, 8.4)
      ..cubicTo(16.6, 7.2, 21.0, 10.2, 20.8, 14.8)
      ..cubicTo(20.6, 19.2, 16.8, 21.6, 12, 21.4)
      ..cubicTo(7.2, 21.6, 3.4, 19.2, 3.2, 14.8)
      ..cubicTo(3.0, 10.2, 7.4, 7.2, 12, 8.4)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFFAB40), Color(0xFFFF6D00), Color(0xFFD84315)],
        ).createShader(const Rect.fromLTWH(3, 7, 18, 15)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF7F2300),
    );

    // Glossy highlight
    final highlight = Path()
      ..moveTo(6.4, 13.0)
      ..quadraticBezierTo(6.6, 10.3, 9.2, 9.7);
    canvas.drawPath(
      highlight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.6),
    );

    // Two distinct green leaves fanning left and right
    final leftLeaf = Path()
      ..moveTo(11.6, 8.0)
      ..quadraticBezierTo(8.5, 3.5, 4.4, 5.5)
      ..quadraticBezierTo(7.5, 9.2, 11.6, 8.0)
      ..close();
    final rightLeaf = Path()
      ..moveTo(12.4, 8.0)
      ..quadraticBezierTo(15.2, 2.5, 20.0, 4.6)
      ..quadraticBezierTo(16.8, 9.2, 12.4, 8.0)
      ..close();

    final leafFill = Paint()..color = const Color(0xFF43A047);
    final leafStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const Color(0xFF1B5E20);

    canvas.drawPath(leftLeaf, leafFill);
    canvas.drawPath(leftLeaf, leafStroke);
    canvas.drawPath(rightLeaf, Paint()..color = const Color(0xFF66BB6A));
    canvas.drawPath(rightLeaf, leafStroke);

    // Tiny brown stem
    canvas.drawLine(
      const Offset(12, 8.6),
      const Offset(12, 5.2),
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4037),
    );
  }

  /// Full circular cut orange slice with crisp white membranes and golden-orange segments.
  void _paintOrangeSlice(Canvas canvas) {
    const center = Offset(12, 12);

    // Outer orange rind
    canvas.drawCircle(
      center,
      10.0,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFA726), Color(0xFFE65100)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(2, 2, 20, 20)),
    );
    canvas.drawCircle(
      center,
      10.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF8C3B00),
    );

    // White pith ring
    canvas.drawCircle(center, 8.3, Paint()..color = const Color(0xFFFFF8E7));

    // 8 juicy orange pulp wedges
    const segmentCount = 8;
    const sweep = (2 * math.pi) / segmentCount;
    final pulpPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFFFCA28), Color(0xFFFF8F00)],
      ).createShader(Rect.fromCircle(center: center, radius: 7.4));

    for (var i = 0; i < segmentCount; i++) {
      final startAngle = i * sweep + 0.09;
      final wedgeSweep = sweep - 0.18;
      final path = Path()
        ..moveTo(
          center.dx + math.cos(startAngle + wedgeSweep / 2) * 1.4,
          center.dy + math.sin(startAngle + wedgeSweep / 2) * 1.4,
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: 7.3),
          startAngle,
          wedgeSweep,
          false,
        )
        ..close();
      canvas.drawPath(path, pulpPaint);
    }

    // Bright center pith dot
    canvas.drawCircle(center, 1.4, Paint()..color = const Color(0xFFFFF8E7));
  }

  /// Tilted half-moon grapefruit wedge with vivid ruby-pink segments.
  void _paintGrapefruitWedge(Canvas canvas) {
    canvas.save();
    canvas.translate(12, 11.5);
    canvas.rotate(-0.32);

    final outerRect = Rect.fromCircle(center: const Offset(0, -1.5), radius: 10.2);
    final pithRect = Rect.fromCircle(center: const Offset(0, -1.5), radius: 8.5);
    final pulpRect = Rect.fromCircle(center: const Offset(0, -1.5), radius: 7.4);

    // Outer pale golden-pink grapefruit peel
    final outerPath = Path()
      ..moveTo(-10.2, -1.5)
      ..arcTo(outerRect, math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(
      outerPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFD180), Color(0xFFFF8A80)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ).createShader(outerRect),
    );
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF7D243C),
    );

    // Creamy white pith interior
    final pithPath = Path()
      ..moveTo(-8.5, -1.5)
      ..arcTo(pithRect, math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(pithPath, Paint()..color = const Color(0xFFFFF5F7));

    // 5 ruby-pink segments fanning downwards
    const count = 5;
    const step = math.pi / count;
    final rubyPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.3),
        radius: 1.0,
        colors: [Color(0xFFFF6B8B), Color(0xFFE91E63), Color(0xFFC2185B)],
      ).createShader(pulpRect);

    for (var i = 0; i < count; i++) {
      final start = 0.08 + i * step;
      final sweep = step - 0.16;
      final mid = start + sweep / 2;
      final seg = Path()
        ..moveTo(math.cos(mid) * 1.1, -1.5 + math.sin(mid) * 1.1)
        ..arcTo(pulpRect, start, sweep, false)
        ..close();
      canvas.drawPath(seg, rubyPaint);
    }

    // Crisp top cut-edge line
    canvas.drawLine(
      const Offset(-10.0, -1.5),
      const Offset(10.0, -1.5),
      Paint()
        ..strokeWidth = 1.2
        ..color = const Color(0xFF7D243C),
    );

    canvas.restore();
  }

  /// Glossy red round tomato with a 5-pointed green star calyx.
  void _paintTomato(Canvas canvas) {
    final body = Path()
      ..moveTo(12, 6.8)
      ..cubicTo(17.5, 6.4, 21.2, 9.6, 21.0, 14.3)
      ..cubicTo(20.8, 19.2, 16.8, 21.6, 12, 21.4)
      ..cubicTo(7.2, 21.6, 3.2, 19.2, 3.0, 14.3)
      ..cubicTo(2.8, 9.6, 6.5, 6.4, 12, 6.8)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFF6B5B), Color(0xFFE52424), Color(0xFFB71C1C)],
        ).createShader(const Rect.fromLTWH(3, 6, 18, 16)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF751212),
    );

    // Glossy left highlight
    final shine = Path()
      ..moveTo(6.3, 13.4)
      ..quadraticBezierTo(6.5, 10.6, 8.7, 9.8);
    canvas.drawPath(
      shine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.65),
    );

    // 5-pointed star green calyx on top
    final calyx = Path()
      ..moveTo(12, 3.2)
      ..lineTo(13.1, 6.3)
      ..lineTo(17.2, 6.0)
      ..lineTo(14.0, 8.0)
      ..lineTo(15.4, 10.6)
      ..lineTo(12.0, 8.8)
      ..lineTo(8.6, 10.6)
      ..lineTo(10.0, 8.0)
      ..lineTo(6.8, 6.0)
      ..lineTo(10.9, 6.3)
      ..close();

    canvas.drawPath(calyx, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      calyx,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF1B5E20),
    );
  }

  /// Diagonal curved green cucumber with lighter stripes and characteristic bumps.
  void _paintCucumber(Canvas canvas) {
    canvas.save();
    canvas.translate(12, 12.2);
    canvas.rotate(-0.74);

    final body = Path()
      ..moveTo(-9.2, -0.5)
      ..cubicTo(-8.8, -3.7, -3.5, -4.6, 0.5, -4.4)
      ..cubicTo(5.0, -4.1, 9.2, -2.8, 9.5, 0.2)
      ..cubicTo(9.8, 3.2, 5.2, 3.6, 0.5, 3.4)
      ..cubicTo(-4.0, 3.2, -9.6, 2.7, -9.2, -0.5)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF8BC34A), Color(0xFF43A047), Color(0xFF2E7D32)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(const Rect.fromLTWH(-10, -5, 20, 10)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF1B5E20),
    );

    // Pale-green longitudinal ridge highlight
    final ridge = Path()
      ..moveTo(-6.2, -1.8)
      ..quadraticBezierTo(0, -3.0, 6.4, -1.4);
    canvas.drawPath(
      ridge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFC5E1A5),
    );

    // Small characteristic cucumber bumps
    final bumpPaint = Paint()..color = const Color(0xFF1B5E20);
    for (final pt in const [
      Offset(-4.5, 1.0),
      Offset(-1.0, 1.4),
      Offset(2.8, 1.1),
      Offset(5.8, 0.3),
      Offset(0.8, -0.5),
    ]) {
      canvas.drawCircle(pt, 0.65, bumpPaint);
    }

    // Tiny stem nub on right end
    canvas.drawLine(
      const Offset(9.4, 0.0),
      const Offset(11.1, -0.8),
      Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF2E7D32),
    );

    canvas.restore();
  }

  /// Chunky 3-lobed bell pepper with curved green stem (used for red, yellow, green).
  void _paintBellPepper(
    Canvas canvas, {
    required Color lightColor,
    required Color midColor,
    required Color darkColor,
    required Color outlineColor,
  }) {
    // Curved green stem sprouting from top indentation
    final stem = Path()
      ..moveTo(11.8, 7.6)
      ..quadraticBezierTo(11.5, 3.6, 15.2, 2.8);
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF1B5E20),
    );
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF66BB6A),
    );

    // Iconic 3-lobed bell pepper body
    final body = Path()
      ..moveTo(12.0, 7.8)
      ..cubicTo(14.5, 6.2, 19.6, 6.8, 19.8, 11.4)
      ..cubicTo(20.0, 15.8, 18.4, 20.6, 15.5, 21.2)
      ..cubicTo(14.0, 21.5, 13.0, 20.5, 12.0, 21.3)
      ..cubicTo(11.0, 20.5, 10.0, 21.5, 8.5, 21.2)
      ..cubicTo(5.6, 20.6, 4.0, 15.8, 4.2, 11.4)
      ..cubicTo(4.4, 6.8, 9.5, 6.2, 12.0, 7.8)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          colors: [lightColor, midColor, darkColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(4, 6, 16, 16)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = outlineColor,
    );

    // Subtle vertical lobe creases
    final creasePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round
      ..color = outlineColor.withValues(alpha: 0.45);
    canvas.drawPath(
      Path()
        ..moveTo(9.4, 9.0)
        ..quadraticBezierTo(8.3, 14.5, 9.3, 19.6),
      creasePaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(14.6, 9.0)
        ..quadraticBezierTo(15.7, 14.5, 14.7, 19.6),
      creasePaint,
    );

    // Glossy lobe highlight
    final shine = Path()
      ..moveTo(6.7, 11.0)
      ..quadraticBezierTo(6.5, 14.2, 7.2, 16.5);
    canvas.drawPath(
      shine,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.6),
    );
  }

  /// Triangular grape bunch with green vine leaf, curved stem, and glossy berries.
  void _paintGrapes(
    Canvas canvas, {
    required Color lightColor,
    required Color midColor,
    required Color darkColor,
    required Color outlineColor,
  }) {
    // Curved brown vine stem at top
    final stem = Path()
      ..moveTo(12.0, 8.2)
      ..quadraticBezierTo(11.6, 4.2, 14.8, 2.4);
    canvas.drawPath(
      stem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4037),
    );

    // Fresh green grapevine leaf fanning upper-left
    final leaf = Path()
      ..moveTo(11.5, 6.6)
      ..cubicTo(9.4, 2.8, 5.2, 3.0, 4.2, 6.2)
      ..cubicTo(6.8, 8.2, 9.4, 8.0, 11.5, 6.6)
      ..close();
    canvas.drawPath(
      leaf,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF66BB6A), Color(0xFF2E7D32)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(4, 2, 8, 7)),
    );
    canvas.drawPath(
      leaf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF1B5E20),
    );

    // Small curling vine tendril on the right
    final tendril = Path()
      ..moveTo(13.2, 4.8)
      ..quadraticBezierTo(16.6, 4.4, 17.6, 6.4)
      ..quadraticBezierTo(18.2, 7.6, 16.9, 8.0);
    canvas.drawPath(
      tendril,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF2E7D32),
    );

    // Back-to-front berry positions forming an unmistakable V-shaped cluster
    const berries = [
      (Offset(8.0, 10.0), 3.0),
      (Offset(16.0, 10.0), 3.0),
      (Offset(12.0, 9.6), 3.15),
      (Offset(9.3, 13.8), 3.0),
      (Offset(14.7, 13.8), 3.0),
      (Offset(12.0, 13.6), 3.1),
      (Offset(10.5, 17.4), 2.85),
      (Offset(13.5, 17.4), 2.85),
      (Offset(12.0, 20.1), 2.65),
    ];

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = outlineColor;
    final highlightPaint = Paint()..color = Colors.white.withValues(alpha: 0.65);

    for (final (center, radius) in berries) {
      final fillPaint = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 0.95,
          colors: [lightColor, midColor, darkColor],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, fillPaint);
      canvas.drawCircle(center, radius, strokePaint);
      canvas.drawCircle(
        Offset(center.dx - radius * 0.32, center.dy - radius * 0.34),
        radius * 0.24,
        highlightPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProduceIconPainter oldDelegate) =>
      oldDelegate.type != type;
}
