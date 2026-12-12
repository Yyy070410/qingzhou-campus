import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 标准 ISO/IEC 15417 CODE128-B 编码器（与 lab-web/public/code128.js 1:1 一致，驿站扫码枪直接识别）
class Code128Encoder {
  static const List<String> patterns = [
    '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213',
    '221312', '231212', '112232', '122132', '122231', '113222', '123122', '123221', '223211', '221132',
    '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211',
    '212123', '212321', '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313',
    '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', '313121', '211331',
    '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111',
    '314111', '221411', '431111', '111224', '111422', '121124', '121421', '141122', '141221', '112214',
    '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111',
    '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141',
    '214121', '412121', '111143', '111341', '131141', '114113', '114311', '411113', '411311', '113141',
    '114131', '311141', '411131', '211412', '211214', '211232', '2331112',
  ];

  static List<int>? encodeB(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final codes = <int>[104]; // START_B
    var checksum = 104;
    for (var i = 0; i < text.length; i++) {
      final ch = text.codeUnitAt(i);
      if (ch < 32 || ch > 126) return null;
      final val = ch - 32;
      codes.add(val);
      checksum += val * (i + 1);
    }
    codes.add(checksum % 103);
    codes.add(106); // STOP
    return codes;
  }
}

class _Code128Painter extends CustomPainter {
  final List<int> codes;

  _Code128Painter(this.codes);

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    const quiet = 10;
    var totalUnits = quiet * 2;
    for (final c in codes) {
      final pat = Code128Encoder.patterns[c];
      for (var i = 0; i < pat.length; i++) {
        totalUnits += pat.codeUnitAt(i) - 48;
      }
    }

    final unitWidth = size.width / totalUnits;
    final barPaint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;

    var xUnits = quiet.toDouble();
    final top = 6.0;
    final barHeight = (size.height - 12.0).clamp(24.0, size.height);

    for (final c in codes) {
      final pat = Code128Encoder.patterns[c];
      for (var i = 0; i < pat.length; i++) {
        final w = (pat.codeUnitAt(i) - 48).toDouble();
        if (i.isEven) {
          canvas.drawRect(
            Rect.fromLTWH(xUnits * unitWidth, top, w * unitWidth, barHeight),
            barPaint,
          );
        }
        xUnits += w;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Code128Painter oldDelegate) =>
      oldDelegate.codes != codes;
}

class Code128BarcodeView extends StatelessWidget {
  final String data;
  final double height;

  const Code128BarcodeView({
    super.key,
    required this.data,
    this.height = 88,
  });

  @override
  Widget build(BuildContext context) {
    final codes = Code128Encoder.encodeB(data);
    if (codes == null) {
      return Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: SelectableText(
          data,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
            letterSpacing: 1.2,
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        color: Colors.white,
        width: double.infinity,
        height: height,
        child: CustomPaint(painter: _Code128Painter(codes)),
      ),
    );
  }
}

/// 身份码展示卡片：本页高清直出 + 点击全屏白底放大供驿站扫码枪扫描
class IdentityBarcodeCard extends StatelessWidget {
  final String title;
  final String code;
  final String? subtitle;
  final Color accentColor;

  const IdentityBarcodeCard({
    super.key,
    required this.title,
    required this.code,
    this.subtitle,
    required this.accentColor,
  });

  void _openFullscreen(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              const SizedBox(height: 18),
              Code128BarcodeView(data: code, height: 145),
              const SizedBox(height: 14),
              SelectableText(
                code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.6,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('已复制身份码文本')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('复制'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _openFullscreen(context),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accentColor.withOpacity(0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accentColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const Icon(Icons.fullscreen, size: 18, color: Colors.black45),
                const SizedBox(width: 2),
                const Text(
                  '点此放大扫码',
                  style: TextStyle(fontSize: 11, color: Colors.black45),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Code128BarcodeView(data: code, height: 82),
            const SizedBox(height: 6),
            Text(
              code,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
                color: Colors.black87,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
