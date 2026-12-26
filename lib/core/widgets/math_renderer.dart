import 'package:flutter/material.dart';

/// Token kind produced by [MathFormulaView.tokenize].
enum MathTokenKind { normal, superscript, subscript }

class MathToken {
  const MathToken(this.text, {this.kind = MathTokenKind.normal});

  final String text;
  final MathTokenKind kind;
}

/// Pure, zero-dependency, LTR-isolated mathematical typography renderer.
///
/// Guarantees:
/// - Always rendered in `TextDirection.ltr`, completely outside Hindi/English
///   translation so toggling languages NEVER corrupts brackets, powers,
///   matrices, determinants, or variable subscripts.
/// - Safe against `null`, literal `"null"`, and accidental JSON blobs.
/// - Horizontal scroll overflow protection prevents mid-exponent line breaks.
class MathFormulaView extends StatelessWidget {
  const MathFormulaView({
    super.key,
    required this.formula,
    this.fontSize = 16.5,
    this.fontWeight = FontWeight.w600,
    this.color,
    this.padding = EdgeInsets.zero,
    this.scrollable = true,
  });

  final String? formula;
  final double fontSize;
  final FontWeight fontWeight;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final bool scrollable;

  static const String mathFontFamily = 'monospace';
  static const List<String> mathFontFallback = [
    'Roboto Mono',
    'Courier New',
    'DejaVu Sans',
    'sans-serif',
  ];

  /// Sanitizes formula input so literal "null" or JSON objects never leak.
  static String sanitize(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return '';
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return '';
    }
    return trimmed;
  }

  /// Display-only symbol prettification (does not mutate underlying model data).
  static String prettifySymbols(String raw) {
    var out = raw;
    out = out.replaceAll('->', '→');
    out = out.replaceAll('=>', '⇒');
    out = out.replaceAll('!=', '≠');
    out = out.replaceAll('<=', '≤');
    out = out.replaceAll('>=', '≥');
    out = out.replaceAll(' . ', ' · ');
    out = out.replaceAll(' x ', ' × ');
    out = out.replaceAll('approx', '≈');
    out = out.replaceAll('sqrt(', '√(');
    out = out.replaceAll('oint', '∮');
    out = out.replaceAll('eps0', 'ε₀');
    out = out.replaceAll('mu0', 'μ₀');
    out = out.replaceAll('omega0', 'ω₀');
    out = out.replaceAll('omega', 'ω');
    out = out.replaceAll('Lambda', 'Λ');
    out = out.replaceAll('lambda', 'λ');
    out = out.replaceAll('sigma', 'σ');
    out = out.replaceAll('theta', 'θ');
    out = out.replaceAll('kappa', 'κ');
    out = out.replaceAll('alpha', 'α');
    out = out.replaceAll('beta', 'β');
    out = out.replaceAll('tau', 'τ');
    out = out.replaceAll('Phi', 'Φ');
    out = out.replaceAll('phi', 'φ');
    out = out.replaceAll('Psi', 'Ψ');
    // Word-boundary replacements avoid mangling ordinary words like "integral"
    out = out.replaceAll(RegExp(r'\bsum\b'), '∑');
    out = out.replaceAll(RegExp(r'\bint\b'), '∫');
    out = out.replaceAll(RegExp(r'(?<![a-zA-Z])pi(?![a-zA-Z])'), 'π');
    out = out.replaceAll(RegExp(r'(?<![a-zA-Z])nu(?![a-zA-Z])'), 'ν');
    return out;
  }

  /// Parses `^` superscripts and `_` subscripts cleanly, supporting
  /// parenthesized groups like `e^(-λ t)` and `(R^2 + x^2)^(3/2)` as well as
  /// simple signed tokens like `A^-1`, `x^2`, `sin^-1`, and `T_1/2`.
  static List<MathToken> tokenize(String raw) {
    final source = prettifySymbols(sanitize(raw));
    if (source.isEmpty) return const [];

    final tokens = <MathToken>[];
    final buffer = StringBuffer();
    var i = 0;

    void flushNormal() {
      if (buffer.isNotEmpty) {
        tokens.add(MathToken(buffer.toString()));
        buffer.clear();
      }
    }

    (String text, int nextIndex) readScript(int start) {
      if (start >= source.length) return ('', start);
      // Parenthesized group: ^(-λ t) or ^(3/2)
      if (source[start] == '(') {
        var depth = 0;
        var j = start;
        while (j < source.length) {
          if (source[j] == '(') depth++;
          if (source[j] == ')') {
            depth--;
            if (depth == 0) {
              return (source.substring(start + 1, j), j + 1);
            }
          }
          j++;
        }
        return (source.substring(start + 1), source.length);
      }
      // Simple token: -1, 2, 1/2, axial, sp, enc, etc.
      final rest = source.substring(start);
      final match = RegExp(r'^[+\-]?(?:[0-9]+(?:/[0-9]+)?|[a-zA-Z0-9]+)')
          .firstMatch(rest);
      if (match != null) {
        return (match.group(0)!, start + match.end);
      }
      return (source[start], start + 1);
    }

    while (i < source.length) {
      final ch = source[i];
      if ((ch == '^' || ch == '_') && i + 1 < source.length) {
        final next = source[i + 1];
        if (next != ' ') {
          flushNormal();
          final parsed = readScript(i + 1);
          if (parsed.$1.isNotEmpty) {
            tokens.add(
              MathToken(
                parsed.$1,
                kind: ch == '^'
                    ? MathTokenKind.superscript
                    : MathTokenKind.subscript,
              ),
            );
          }
          i = parsed.$2;
          continue;
        }
      }
      buffer.write(ch);
      i++;
    }
    flushNormal();
    return tokens;
  }

  static TextStyle baseStyle({
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
  }) {
    return TextStyle(
      fontFamily: mathFontFamily,
      fontFamilyFallback: mathFontFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: 0.0,
      height: 1.45,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  Widget build(BuildContext context) {
    final clean = sanitize(formula);
    if (clean.isEmpty) return const SizedBox.shrink();

    final effectiveColor = color ?? Theme.of(context).colorScheme.onSurface;
    final style = baseStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: effectiveColor,
    );
    final tokens = tokenize(clean);

    final rich = Text.rich(
      TextSpan(
        style: style,
        children: tokens.map((token) {
          if (token.kind == MathTokenKind.normal) {
            return TextSpan(text: token.text);
          }
          final isSup = token.kind == MathTokenKind.superscript;
          return WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Transform.translate(
              offset: Offset(0, isSup ? -fontSize * 0.42 : fontSize * 0.22),
              child: Text(
                token.text,
                textDirection: TextDirection.ltr,
                style: style.copyWith(
                  fontSize: fontSize * 0.70,
                  height: 1.0,
                ),
              ),
            ),
          );
        }).toList(),
      ),
      textDirection: TextDirection.ltr,
      softWrap: !scrollable,
      maxLines: scrollable ? 1 : null,
    );

    final padded = Padding(
      padding: padding,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: scrollable
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const ClampingScrollPhysics(),
                child: rich,
              )
            : rich,
      ),
    );
    return padded;
  }
}

/// Structured LTR Matrix widget with crisp symmetric square brackets (`[  ]`).
class MathMatrixView extends StatelessWidget {
  const MathMatrixView({
    super.key,
    required this.rows,
    this.label,
    this.suffix,
    this.fontSize = 15,
    this.color,
    this.bracketColor,
  });

  final List<List<String>> rows;
  final String? label;
  final String? suffix;
  final double fontSize;
  final Color? color;
  final Color? bracketColor;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return _MathBracketBox(
      rows: rows,
      isDeterminant: false,
      label: label,
      suffix: suffix,
      fontSize: fontSize,
      color: fg,
      bracketColor: bracketColor ?? fg,
    );
  }
}

/// Structured LTR Determinant widget with crisp vertical bars (`|  |`).
class MathDeterminantView extends StatelessWidget {
  const MathDeterminantView({
    super.key,
    required this.rows,
    this.label,
    this.result,
    this.fontSize = 15,
    this.color,
    this.barColor,
  });

  final List<List<String>> rows;
  final String? label;
  final String? result;
  final double fontSize;
  final Color? color;
  final Color? barColor;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Theme.of(context).colorScheme.onSurface;
    return _MathBracketBox(
      rows: rows,
      isDeterminant: true,
      label: label,
      suffix: result,
      fontSize: fontSize,
      color: fg,
      bracketColor: barColor ?? fg,
    );
  }
}

class _MathBracketBox extends StatelessWidget {
  const _MathBracketBox({
    required this.rows,
    required this.isDeterminant,
    required this.fontSize,
    required this.color,
    required this.bracketColor,
    this.label,
    this.suffix,
  });

  final List<List<String>> rows;
  final bool isDeterminant;
  final double fontSize;
  final Color color;
  final Color bracketColor;
  final String? label;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final style = MathFormulaView.baseStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: color,
    );
    final safeRows = rows
        .map((r) => r.map((cell) => MathFormulaView.sanitize(cell)).toList())
        .toList();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (label != null && label!.trim().isNotEmpty) ...[
              MathFormulaView(
                formula: label,
                fontSize: fontSize,
                color: color,
                scrollable: false,
              ),
              const SizedBox(width: 8),
            ],
            CustomPaint(
              painter: _BracketPainter(
                color: bracketColor,
                isDeterminant: isDeterminant,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isDeterminant ? 10 : 12,
                  vertical: 6,
                ),
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: safeRows.map((row) {
                    return TableRow(
                      children: row.map((cell) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          child: Center(
                            child: Text(
                              cell,
                              textDirection: TextDirection.ltr,
                              style: style,
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  }).toList(),
                ),
              ),
            ),
            if (suffix != null && suffix!.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              MathFormulaView(
                formula: suffix,
                fontSize: fontSize,
                color: color,
                scrollable: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter({
    required this.color,
    required this.isDeterminant,
  });

  final Color color;
  final bool isDeterminant;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.square
      ..style = PaintingStyle.stroke;

    const tick = 6.0;
    const inset = 1.5;

    // Left vertical bar / bracket
    canvas.drawLine(
      Offset(inset, inset),
      Offset(inset, size.height - inset),
      p,
    );
    // Right vertical bar / bracket
    canvas.drawLine(
      Offset(size.width - inset, inset),
      Offset(size.width - inset, size.height - inset),
      p,
    );

    if (!isDeterminant) {
      // Square matrix bracket caps
      canvas.drawLine(const Offset(inset, inset), const Offset(inset + tick, inset), p);
      canvas.drawLine(
        Offset(inset, size.height - inset),
        Offset(inset + tick, size.height - inset),
        p,
      );
      canvas.drawLine(
        Offset(size.width - inset - tick, inset),
        Offset(size.width - inset, inset),
        p,
      );
      canvas.drawLine(
        Offset(size.width - inset - tick, size.height - inset),
        Offset(size.width - inset, size.height - inset),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BracketPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.isDeterminant != isDeterminant;
}
