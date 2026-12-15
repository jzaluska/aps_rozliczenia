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
  plum,
  strawberry,
  blueberry,
  sweetCherry,
  sourCherry,
  apricot,
  watermelon,
  pomegranate,
  persimmon,
  potato,
  carrot,
  lettuce,
  cauliflower,
  onion,
  redOnion,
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
        ProduceType.plum => 'Śliwka',
        ProduceType.strawberry => 'Truskawka',
        ProduceType.blueberry => 'Borówka',
        ProduceType.sweetCherry => 'Czereśnia',
        ProduceType.sourCherry => 'Wiśnia',
        ProduceType.apricot => 'Morela',
        ProduceType.watermelon => 'Arbuz',
        ProduceType.pomegranate => 'Granat',
        ProduceType.persimmon => 'Kaki',
        ProduceType.potato => 'Ziemniak',
        ProduceType.carrot => 'Marchew',
        ProduceType.lettuce => 'Sałata',
        ProduceType.cauliflower => 'Kalafior',
        ProduceType.onion => 'Cebula',
        ProduceType.redOnion => 'Cebula czerwona',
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

final RegExp _lemonVarietyRegex = RegExp(r'\b(mayer|lamas)\b');
final RegExp _canonicalWhitespaceRegex = RegExp(r'\s+');

/// Maps a single cargo name (`towar`) to one or more matching [ProduceType]s.
/// Supports Polish/English variants, plural forms, missing diacritics, and
/// combined names like "papryka czerwona i żółta".
List<ProduceType> resolveProduceTypes(String rawName) {
  final n = _normalizePolish(rawName);
  if (n.isEmpty) return const [];

  final matches = <ProduceType>[];

  if (n.contains('cytryn') ||
      n.contains('lemon') ||
      _lemonVarietyRegex.hasMatch(n)) {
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
  if (n.contains('pomidor') ||
      n.contains('tomato') ||
      (n.contains('cherry') && !n.contains('czeresn') && !n.contains('wisn'))) {
    matches.add(ProduceType.tomato);
  }
  if (n.contains('ogor') || n.contains('cucumber')) {
    matches.add(ProduceType.cucumber);
  }
  if (n.contains('papryk') || n.contains('pepper')) {
    final hasYellow = n.contains('zolt') || n.contains('yellow');
    final hasRed = n.contains('czerwon') ||
        n.contains('czerw') ||
        n.contains('czer.') ||
        n.contains('red');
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
  if (n.contains('sliwk') || n.contains('plum')) {
    matches.add(ProduceType.plum);
  }
  if (n.contains('truskawk') || n.contains('strawberry')) {
    matches.add(ProduceType.strawberry);
  }
  if (n.contains('borowk') || n.contains('blueberry')) {
    matches.add(ProduceType.blueberry);
  }
  if (n.contains('czeresn')) {
    matches.add(ProduceType.sweetCherry);
  }
  if (n.contains('wisn')) {
    matches.add(ProduceType.sourCherry);
  }
  if (n.contains('morel') || n.contains('apricot')) {
    matches.add(ProduceType.apricot);
  }
  if (n.contains('arbuz') || n.contains('watermelon')) {
    matches.add(ProduceType.watermelon);
  }
  if (n.contains('granat') || n.contains('pomegranate')) {
    matches.add(ProduceType.pomegranate);
  }
  if (n.contains('kaki') ||
      n.contains('persymon') ||
      n.contains('sharon') ||
      n.contains('persimmon')) {
    matches.add(ProduceType.persimmon);
  }
  if (n.contains('ziemniak') || n.contains('potato')) {
    matches.add(ProduceType.potato);
  }
  if (n.contains('marchew') || n.contains('carrot')) {
    matches.add(ProduceType.carrot);
  }
  if (n.contains('salat') || n.contains('lettuce')) {
    matches.add(ProduceType.lettuce);
  }
  if (n.contains('kalafior') || n.contains('cauliflower')) {
    matches.add(ProduceType.cauliflower);
  }
  if (n.contains('cebul') || n.contains('onion')) {
    final hasRed = n.contains('czerwon') ||
        n.contains('czerw') ||
        n.contains('czer.') ||
        n.contains('fiolet') ||
        n.contains('red') ||
        n.contains('purple');
    final hasRegular = n.contains('zolt') ||
        n.contains('bial') ||
        n.contains('zwykl') ||
        n.contains('yellow') ||
        n.contains('white');

    if (hasRed) matches.add(ProduceType.redOnion);
    if (hasRegular || !hasRed) matches.add(ProduceType.onion);
  }

  return matches;
}

/// Maps any cargo variant (e.g. `"śliwka"` and `"Śliwka Leticia"`, `"truskawka 5 kg"`)
/// to a single canonical product bucket while preserving distinct varieties such as
/// `"Cebula"` vs `"Cebula czerwona"`.
({String key, String label}) resolveCanonicalProductGroup(
  String rawName, {
  String fallback = 'Inny towar',
}) {
  final types = resolveProduceTypes(rawName);
  if (types.length == 1) {
    final label = types.first.polishName;
    return (key: label.toLowerCase(), label: label);
  }
  if (types.length > 1) {
    final label = types.map((t) => t.polishName).join(', ');
    return (key: label.toLowerCase(), label: label);
  }
  final collapsed = rawName.trim().replaceAll(_canonicalWhitespaceRegex, ' ');
  if (collapsed.isEmpty) {
    return (key: fallback.toLowerCase(), label: fallback);
  }
  final label = collapsed[0].toUpperCase() + collapsed.substring(1);
  return (key: label.toLowerCase(), label: label);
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
      case ProduceType.plum:
        _paintPlum(canvas);
      case ProduceType.strawberry:
        _paintStrawberry(canvas);
      case ProduceType.blueberry:
        _paintBlueberry(canvas);
      case ProduceType.sweetCherry:
        _paintCherries(
          canvas,
          lightColor: const Color(0xFFD8436A),
          midColor: const Color(0xFF880E4F),
          darkColor: const Color(0xFF4A0724),
          outlineColor: const Color(0xFF360319),
        );
      case ProduceType.sourCherry:
        _paintCherries(
          canvas,
          lightColor: const Color(0xFFFF7575),
          midColor: const Color(0xFFE53935),
          darkColor: const Color(0xFFB71C1C),
          outlineColor: const Color(0xFF7F1111),
        );
      case ProduceType.apricot:
        _paintApricot(canvas);
      case ProduceType.watermelon:
        _paintWatermelon(canvas);
      case ProduceType.pomegranate:
        _paintPomegranate(canvas);
      case ProduceType.persimmon:
        _paintPersimmon(canvas);
      case ProduceType.potato:
        _paintPotato(canvas);
      case ProduceType.carrot:
        _paintCarrot(canvas);
      case ProduceType.lettuce:
        _paintLettuce(canvas);
      case ProduceType.cauliflower:
        _paintCauliflower(canvas);
      case ProduceType.onion:
        _paintOnion(
          canvas,
          lightColor: const Color(0xFFFFE082),
          midColor: const Color(0xFFE0A43E),
          darkColor: const Color(0xFFA66B15),
          outlineColor: const Color(0xFF633D09),
          ribColor: const Color(0xFF8D550B),
        );
      case ProduceType.redOnion:
        _paintOnion(
          canvas,
          lightColor: const Color(0xFFF48FB1),
          midColor: const Color(0xFFAB2768),
          darkColor: const Color(0xFF6A0F40),
          outlineColor: const Color(0xFF450628),
          ribColor: const Color(0xFFF8BBD0),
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

  /// Deep purple-violet plum with soft bloom highlight, vertical crease, and green leaf.
  void _paintPlum(Canvas canvas) {
    final leaf = Path()
      ..moveTo(12.8, 6.2)
      ..quadraticBezierTo(15.6, 2.5, 19.6, 4.4)
      ..quadraticBezierTo(16.8, 7.6, 12.8, 6.2)
      ..close();
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      leaf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..color = const Color(0xFF1B5E20),
    );

    canvas.drawLine(
      const Offset(12.0, 7.0),
      const Offset(12.6, 3.2),
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4037),
    );

    final body = Path()
      ..moveTo(12.0, 6.6)
      ..cubicTo(16.8, 6.4, 19.6, 10.2, 19.2, 14.8)
      ..cubicTo(18.8, 19.2, 15.6, 21.8, 12.0, 21.6)
      ..cubicTo(8.4, 21.8, 5.2, 19.2, 4.8, 14.8)
      ..cubicTo(4.4, 10.2, 7.2, 6.4, 12.0, 6.6)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.32, -0.35),
          radius: 0.95,
          colors: [Color(0xFFBA68C8), Color(0xFF7B1FA2), Color(0xFF4A148C)],
        ).createShader(const Rect.fromLTWH(4, 6, 16, 16)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF310A5D),
    );

    canvas.drawPath(
      Path()
        ..moveTo(12.0, 7.6)
        ..quadraticBezierTo(13.2, 14.2, 12.0, 20.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF310A5D).withValues(alpha: 0.55),
    );

    canvas.drawPath(
      Path()
        ..moveTo(7.4, 12.6)
        ..quadraticBezierTo(7.5, 9.5, 9.6, 8.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFF3E5F5).withValues(alpha: 0.65),
    );
  }

  /// Bright crimson heart-shaped strawberry with leafy green crown and golden seeds.
  void _paintStrawberry(Canvas canvas) {
    final body = Path()
      ..moveTo(12.0, 6.8)
      ..cubicTo(17.4, 6.5, 20.4, 9.5, 19.4, 13.8)
      ..cubicTo(18.2, 18.2, 14.5, 21.6, 12.0, 21.6)
      ..cubicTo(9.5, 21.6, 5.8, 18.2, 4.6, 13.8)
      ..cubicTo(3.6, 9.5, 6.6, 6.5, 12.0, 6.8)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.28, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFF6E6E), Color(0xFFE51C23), Color(0xFFB71C1C)],
        ).createShader(const Rect.fromLTWH(4, 6, 16, 16)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF6E0E0E),
    );

    final seedPaint = Paint()..color = const Color(0xFFFFE082);
    for (final pt in const [
      Offset(8.3, 11.4),
      Offset(12.0, 11.8),
      Offset(15.7, 11.4),
      Offset(9.8, 14.8),
      Offset(14.2, 14.8),
      Offset(12.0, 17.8),
      Offset(7.3, 14.3),
    ]) {
      canvas.drawOval(
        Rect.fromCenter(center: pt, width: 1.0, height: 1.35),
        seedPaint,
      );
    }

    canvas.drawLine(
      const Offset(12.0, 5.8),
      const Offset(12.4, 2.8),
      Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF2E7D32),
    );
    final calyx = Path()
      ..moveTo(12.0, 5.0)
      ..lineTo(14.8, 5.6)
      ..lineTo(17.8, 7.6)
      ..lineTo(14.0, 8.0)
      ..lineTo(12.0, 10.0)
      ..lineTo(10.0, 8.0)
      ..lineTo(6.2, 7.6)
      ..lineTo(9.2, 5.6)
      ..close();
    canvas.drawPath(calyx, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      calyx,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF1B5E20),
    );
  }

  /// Cluster of three deep indigo blueberries with star calyx crowns and green leaf.
  void _paintBlueberry(Canvas canvas) {
    final leaf = Path()
      ..moveTo(12.0, 7.5)
      ..quadraticBezierTo(15.5, 2.5, 20.4, 4.4)
      ..quadraticBezierTo(17.5, 8.5, 12.0, 7.5)
      ..close();
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      leaf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..color = const Color(0xFF1B5E20),
    );

    const berries = [
      (center: Offset(8.2, 11.0), r: 4.8, calyx: Offset(7.2, 8.4)),
      (center: Offset(16.0, 11.4), r: 4.6, calyx: Offset(17.1, 9.0)),
      (center: Offset(11.8, 16.2), r: 5.2, calyx: Offset(11.6, 13.0)),
    ];

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0xFF0D134A);
    final crownPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF0D134A);
    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE8EAF6).withValues(alpha: 0.72);

    for (final b in berries) {
      canvas.drawCircle(
        b.center,
        b.r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.32, -0.36),
            radius: 0.95,
            colors: [Color(0xFF7986CB), Color(0xFF3949AB), Color(0xFF1A237E)],
          ).createShader(Rect.fromCircle(center: b.center, radius: b.r)),
      );
      canvas.drawCircle(b.center, b.r, strokePaint);
      canvas.drawLine(
        b.calyx + const Offset(-1.2, 0),
        b.calyx + const Offset(1.2, 0),
        crownPaint,
      );
      canvas.drawLine(
        b.calyx + const Offset(0, -1.1),
        b.calyx + const Offset(0, 1.1),
        crownPaint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: b.center, radius: b.r * 0.62),
        math.pi * 1.05,
        0.9,
        false,
        highlightPaint,
      );
    }
  }

  /// Pair of glossy cherries on twin stems (used for dark Czereśnia and bright Wiśnia).
  void _paintCherries(
    Canvas canvas, {
    required Color lightColor,
    required Color midColor,
    required Color darkColor,
    required Color outlineColor,
  }) {
    final leaf = Path()
      ..moveTo(12.2, 4.4)
      ..quadraticBezierTo(16.6, 2.2, 20.0, 5.2)
      ..quadraticBezierTo(16.0, 7.6, 12.2, 4.4)
      ..close();
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      leaf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..color = const Color(0xFF1B5E20),
    );

    final stemPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF2E7D32);
    canvas.drawPath(
      Path()
        ..moveTo(12.2, 3.6)
        ..quadraticBezierTo(9.4, 8.2, 7.8, 12.6),
      stemPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12.2, 3.6)
        ..quadraticBezierTo(15.2, 8.6, 16.4, 13.2),
      stemPaint,
    );

    const cherries = [
      (center: Offset(7.4, 16.4), radius: 4.5),
      (center: Offset(16.4, 16.8), radius: 4.5),
    ];

    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = outlineColor;
    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.68);

    for (final c in cherries) {
      canvas.drawCircle(
        c.center,
        c.radius,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.34, -0.36),
            radius: 0.95,
            colors: [lightColor, midColor, darkColor],
          ).createShader(Rect.fromCircle(center: c.center, radius: c.radius)),
      );
      canvas.drawCircle(c.center, c.radius, strokePaint);
      canvas.drawArc(
        Rect.fromCircle(center: c.center, radius: c.radius * 0.62),
        math.pi * 1.05,
        0.9,
        false,
        highlightPaint,
      );
    }
  }

  /// Warm golden-peach apricot with subtle rosy cheek blush, crease, and green leaf.
  void _paintApricot(Canvas canvas) {
    final leaf = Path()
      ..moveTo(12.5, 6.8)
      ..quadraticBezierTo(15.8, 2.4, 20.0, 4.4)
      ..quadraticBezierTo(17.0, 8.0, 12.5, 6.8)
      ..close();
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(
      leaf,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..color = const Color(0xFF1B5E20),
    );

    canvas.drawLine(
      const Offset(12.0, 7.4),
      const Offset(12.2, 3.8),
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4037),
    );

    final body = Path()
      ..moveTo(12.0, 7.6)
      ..cubicTo(17.0, 6.4, 20.4, 10.2, 20.0, 14.8)
      ..cubicTo(19.6, 19.2, 16.0, 21.6, 12.0, 21.4)
      ..cubicTo(8.0, 21.6, 4.4, 19.2, 4.0, 14.8)
      ..cubicTo(3.6, 10.2, 7.0, 6.4, 12.0, 7.6)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.28, -0.32),
          radius: 0.95,
          colors: [Color(0xFFFFE082), Color(0xFFFF9800), Color(0xFFE65100)],
        ).createShader(const Rect.fromLTWH(4, 6, 16, 16)),
    );

    canvas.drawCircle(
      const Offset(8.5, 13.6),
      4.0,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF5252).withValues(alpha: 0.45),
            const Color(0xFFFF5252).withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: const Offset(8.5, 13.6), radius: 4.0),
        ),
    );

    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF8D3500),
    );

    canvas.drawPath(
      Path()
        ..moveTo(12.0, 8.2)
        ..quadraticBezierTo(13.6, 14.4, 12.0, 20.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF8D3500).withValues(alpha: 0.45),
    );
  }

  /// Tilted watermelon wedge slice with green rind, pale pith rim, red flesh, and seeds.
  void _paintWatermelon(Canvas canvas) {
    canvas.save();
    canvas.translate(12.0, 11.4);
    canvas.rotate(-0.28);

    final outerRect = Rect.fromCircle(center: const Offset(0, -1.6), radius: 10.4);
    final pithRect = Rect.fromCircle(center: const Offset(0, -1.6), radius: 8.8);
    final fleshRect = Rect.fromCircle(center: const Offset(0, -1.6), radius: 7.8);

    final outerPath = Path()
      ..moveTo(-10.4, -1.6)
      ..arcTo(outerRect, math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(
      outerPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF43A047), Color(0xFF1B5E20)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ).createShader(outerRect),
    );
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF0E3B11),
    );

    final pithPath = Path()
      ..moveTo(-8.8, -1.6)
      ..arcTo(pithRect, math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(pithPath, Paint()..color = const Color(0xFFDCEDC8));

    final fleshPath = Path()
      ..moveTo(-7.8, -1.6)
      ..arcTo(fleshRect, math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(
      fleshPath,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFF6B6B), Color(0xFFE53935), Color(0xFFC62828)],
        ).createShader(fleshRect),
    );

    final seedPaint = Paint()..color = const Color(0xFF3E2723);
    for (final pt in const [
      Offset(-4.2, 0.8),
      Offset(-1.8, 3.2),
      Offset(0.2, 1.0),
      Offset(2.4, 3.0),
      Offset(4.5, 0.7),
    ]) {
      canvas.drawOval(
        Rect.fromCenter(center: pt, width: 1.0, height: 1.45),
        seedPaint,
      );
    }

    canvas.drawLine(
      const Offset(-10.2, -1.6),
      const Offset(10.2, -1.6),
      Paint()
        ..strokeWidth = 1.1
        ..color = const Color(0xFF8E1B1B),
    );

    canvas.restore();
  }

  /// Ruby-crimson pomegranate with flared spiked calyx crown at the top.
  void _paintPomegranate(Canvas canvas) {
    final body = Path()
      ..moveTo(9.4, 6.2)
      ..lineTo(8.3, 3.2)
      ..lineTo(10.4, 4.4)
      ..lineTo(12.0, 2.6)
      ..lineTo(13.6, 4.4)
      ..lineTo(15.7, 3.2)
      ..lineTo(14.6, 6.2)
      ..cubicTo(18.6, 7.4, 20.6, 10.8, 20.2, 14.8)
      ..cubicTo(19.8, 19.0, 16.4, 21.8, 12.0, 21.6)
      ..cubicTo(7.6, 21.8, 4.2, 19.0, 3.8, 14.8)
      ..cubicTo(3.4, 10.8, 5.4, 7.4, 9.4, 6.2)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.25),
          radius: 0.95,
          colors: [Color(0xFFFF6B81), Color(0xFFD32F2F), Color(0xFF7F1020)],
        ).createShader(const Rect.fromLTWH(3, 2, 18, 20)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF560813),
    );

    canvas.drawPath(
      Path()
        ..moveTo(6.6, 13.8)
        ..quadraticBezierTo(6.8, 10.4, 9.2, 9.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.6),
    );
  }

  /// Squat bright persimmon (kaki) crowned with a wide 4-lobed olive-green calyx star.
  void _paintPersimmon(Canvas canvas) {
    final body = Path()
      ..moveTo(12.0, 7.2)
      ..cubicTo(17.8, 7.0, 21.0, 10.0, 20.6, 14.5)
      ..cubicTo(20.2, 19.0, 16.6, 21.4, 12.0, 21.2)
      ..cubicTo(7.4, 21.4, 3.8, 19.0, 3.4, 14.5)
      ..cubicTo(3.0, 10.0, 6.2, 7.0, 12.0, 7.2)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.35),
          radius: 0.95,
          colors: [Color(0xFFFFB74D), Color(0xFFFF6D00), Color(0xFFE65100)],
        ).createShader(const Rect.fromLTWH(3, 7, 18, 15)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF8C2D00),
    );

    canvas.drawPath(
      Path()
        ..moveTo(6.5, 13.8)
        ..quadraticBezierTo(6.7, 11.2, 8.8, 10.3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.6),
    );

    canvas.drawLine(
      const Offset(12.0, 6.0),
      const Offset(12.0, 3.4),
      Paint()
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF5D4037),
    );
    final calyx = Path()
      ..moveTo(12.0, 5.2)
      ..quadraticBezierTo(15.8, 4.8, 18.2, 7.6)
      ..quadraticBezierTo(15.2, 8.8, 13.6, 8.0)
      ..quadraticBezierTo(14.0, 10.2, 12.0, 10.6)
      ..quadraticBezierTo(10.0, 10.2, 10.4, 8.0)
      ..quadraticBezierTo(8.8, 8.8, 5.8, 7.6)
      ..quadraticBezierTo(8.2, 4.8, 12.0, 5.2)
      ..close();
    canvas.drawPath(calyx, Paint()..color = const Color(0xFF689F38));
    canvas.drawPath(
      calyx,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF33691E),
    );
  }

  /// Organic golden-russet potato with subtle dimples.
  void _paintPotato(Canvas canvas) {
    canvas.save();
    canvas.translate(12.0, 12.2);
    canvas.rotate(-0.42);

    final body = Path()
      ..moveTo(-9.2, -0.2)
      ..cubicTo(-9.4, -4.4, -4.2, -6.2, 0.8, -5.6)
      ..cubicTo(5.6, -5.0, 9.6, -2.6, 9.2, 1.2)
      ..cubicTo(8.8, 4.8, 4.0, 6.2, -1.0, 5.6)
      ..cubicTo(-6.2, 5.0, -9.0, 3.2, -9.2, -0.2)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.28, -0.35),
          radius: 0.95,
          colors: [Color(0xFFF3D59B), Color(0xFFD4A359), Color(0xFF9C6B2F)],
        ).createShader(const Rect.fromLTWH(-10, -7, 20, 14)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xFF5D3E18),
    );

    canvas.drawPath(
      Path()
        ..moveTo(-5.0, -2.6)
        ..quadraticBezierTo(-1.0, -4.0, 3.2, -2.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.45),
    );

    final eyePaint = Paint()..color = const Color(0xFF6D4C22);
    canvas.drawCircle(const Offset(-3.5, 1.6), 0.7, eyePaint);
    canvas.drawCircle(const Offset(1.4, 2.2), 0.65, eyePaint);
    canvas.drawCircle(const Offset(4.4, -0.5), 0.7, eyePaint);

    canvas.restore();
  }

  /// Diagonal bright-orange carrot with notch markings and feathery green leaves.
  void _paintCarrot(Canvas canvas) {
    final leafPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF43A047);
    canvas.drawPath(
      Path()
        ..moveTo(16.2, 7.6)
        ..quadraticBezierTo(16.6, 3.8, 19.0, 2.2),
      leafPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16.5, 7.8)
        ..quadraticBezierTo(19.5, 5.2, 21.8, 5.0),
      leafPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16.0, 7.4)
        ..quadraticBezierTo(14.6, 4.2, 15.6, 2.0),
      leafPaint,
    );

    canvas.save();
    canvas.translate(10.8, 13.2);
    canvas.rotate(-0.78);

    final body = Path()
      ..moveTo(-9.2, 0.0)
      ..cubicTo(-8.8, -1.2, 2.5, -4.6, 7.2, -4.4)
      ..cubicTo(9.4, -4.2, 9.4, 4.2, 7.2, 4.4)
      ..cubicTo(2.5, 4.6, -8.8, 1.2, -9.2, 0.0)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFAB40), Color(0xFFFF6D00), Color(0xFFE65100)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(const Rect.fromLTWH(-10, -5, 20, 10)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF8C3300),
    );

    final notchPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF8C3300).withValues(alpha: 0.65);
    canvas.drawLine(const Offset(4.4, -4.0), const Offset(4.4, -1.2), notchPaint);
    canvas.drawLine(const Offset(0.5, 0.4), const Offset(0.5, 3.8), notchPaint);
    canvas.drawLine(const Offset(-3.2, -2.5), const Offset(-3.2, -0.3), notchPaint);

    canvas.restore();
  }

  /// Crisp layered green iceberg lettuce head with light leaf veins.
  void _paintLettuce(Canvas canvas) {
    final outer = Path()
      ..moveTo(12.0, 3.2)
      ..cubicTo(15.2, 2.8, 17.8, 4.6, 19.2, 6.8)
      ..cubicTo(21.4, 9.2, 21.4, 13.6, 19.6, 16.4)
      ..cubicTo(18.2, 19.6, 15.2, 21.2, 12.0, 20.8)
      ..cubicTo(8.8, 21.2, 5.8, 19.6, 4.4, 16.4)
      ..cubicTo(2.6, 13.6, 2.6, 9.2, 4.8, 6.8)
      ..cubicTo(6.2, 4.6, 8.8, 2.8, 12.0, 3.2)
      ..close();

    canvas.drawPath(
      outer,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.3),
          radius: 0.95,
          colors: [Color(0xFFC5E1A5), Color(0xFF66BB6A), Color(0xFF2E7D32)],
        ).createShader(const Rect.fromLTWH(3, 3, 18, 18)),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF1B5E20),
    );

    final layerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF1B5E20).withValues(alpha: 0.72);
    final veinPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE8F5E9).withValues(alpha: 0.85);

    canvas.drawPath(
      Path()
        ..moveTo(5.6, 14.2)
        ..cubicTo(7.4, 9.4, 13.4, 8.2, 17.6, 12.6),
      layerPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(7.8, 18.2)
        ..cubicTo(9.4, 13.0, 15.2, 11.4, 18.2, 15.6),
      layerPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12.0, 19.8)
        ..quadraticBezierTo(11.6, 14.2, 9.8, 10.6),
      veinPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12.2, 19.8)
        ..quadraticBezierTo(13.6, 14.6, 15.8, 11.2),
      veinPaint,
    );
  }

  /// Creamy-white bumpy cauliflower curd cradled between twin curled green leaves.
  void _paintCauliflower(Canvas canvas) {
    final curd = Path()
      ..moveTo(6.2, 14.2)
      ..cubicTo(4.2, 11.2, 6.2, 7.2, 9.4, 6.6)
      ..cubicTo(10.0, 4.0, 14.0, 4.0, 14.6, 6.6)
      ..cubicTo(17.8, 7.2, 19.8, 11.2, 17.8, 14.2)
      ..cubicTo(16.6, 16.8, 7.4, 16.8, 6.2, 14.2)
      ..close();

    canvas.drawPath(
      curd,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.3),
          radius: 0.95,
          colors: [Color(0xFFFFFFFF), Color(0xFFF5F1E3), Color(0xFFDCD4BC)],
        ).createShader(const Rect.fromLTWH(4, 4, 16, 14)),
    );
    canvas.drawPath(
      curd,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = const Color(0xFF7A725A),
    );

    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF9E947A);
    canvas.drawArc(
      const Rect.fromLTWH(8.6, 8.2, 6.8, 4.8),
      math.pi * 1.05,
      math.pi * 0.9,
      false,
      innerPaint,
    );

    final leftLeaf = Path()
      ..moveTo(12.0, 20.6)
      ..cubicTo(7.0, 20.8, 3.0, 17.6, 3.6, 12.2)
      ..cubicTo(5.8, 12.8, 8.4, 15.2, 12.0, 18.2)
      ..close();
    final rightLeaf = Path()
      ..moveTo(12.0, 20.6)
      ..cubicTo(17.0, 20.8, 21.0, 17.6, 20.4, 12.2)
      ..cubicTo(18.2, 12.8, 15.6, 15.2, 12.0, 18.2)
      ..close();

    final leafStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF1B5E20);

    canvas.drawPath(leftLeaf, Paint()..color = const Color(0xFF43A047));
    canvas.drawPath(leftLeaf, leafStroke);
    canvas.drawPath(rightLeaf, Paint()..color = const Color(0xFF66BB6A));
    canvas.drawPath(rightLeaf, leafStroke);
  }

  /// Pointed teardrop onion bulb with vertical ribs (golden for yellow onion, magenta-purple for red).
  void _paintOnion(
    Canvas canvas, {
    required Color lightColor,
    required Color midColor,
    required Color darkColor,
    required Color outlineColor,
    required Color ribColor,
  }) {
    final rootPaint = Paint()
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF6D4C41);
    canvas.drawLine(const Offset(12.0, 20.4), const Offset(10.8, 22.2), rootPaint);
    canvas.drawLine(const Offset(12.0, 20.4), const Offset(12.0, 22.4), rootPaint);
    canvas.drawLine(const Offset(12.0, 20.4), const Offset(13.2, 22.2), rootPaint);

    canvas.drawLine(
      const Offset(12.0, 4.8),
      const Offset(12.0, 2.2),
      Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF558B2F),
    );

    final body = Path()
      ..moveTo(12.0, 4.2)
      ..cubicTo(13.6, 7.4, 19.6, 9.6, 19.6, 14.4)
      ..cubicTo(19.6, 18.8, 16.0, 20.8, 12.0, 20.6)
      ..cubicTo(8.0, 20.8, 4.4, 18.8, 4.4, 14.4)
      ..cubicTo(4.4, 9.6, 10.4, 7.4, 12.0, 4.2)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.25),
          radius: 0.95,
          colors: [lightColor, midColor, darkColor],
        ).createShader(const Rect.fromLTWH(4, 4, 16, 17)),
    );
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = outlineColor,
    );

    final ribPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round
      ..color = ribColor.withValues(alpha: 0.55);
    canvas.drawPath(
      Path()
        ..moveTo(12.0, 5.4)
        ..lineTo(12.0, 20.0),
      ribPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(11.3, 5.6)
        ..cubicTo(8.0, 9.8, 7.4, 15.8, 10.2, 19.8),
      ribPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12.7, 5.6)
        ..cubicTo(16.0, 9.8, 16.6, 15.8, 13.8, 19.8),
      ribPaint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(6.6, 14.4)
        ..quadraticBezierTo(6.9, 11.4, 9.2, 9.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant _ProduceIconPainter oldDelegate) =>
      oldDelegate.type != type;
}
