import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui show ImageByteFormat, PictureRecorder;

import 'package:material_ui/material_ui.dart';
import 'package:path_parsing/path_parsing.dart';

import '../../app/theme.dart';
import '../../core/fa_icons.dart';
import '../../core/models.dart';
import '../../core/smb_icons.dart';

class _PathBuilder extends PathProxy {
  final path = Path();
  @override
  void close() => path.close();
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}

final _paths = <String, Path>{};

class _FaPainter extends CustomPainter {
  _FaPainter(this.name, this.color);
  final String name;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final icon = faIcons[name];
    if (icon == null) return;
    final path = _paths.putIfAbsent(name, () {
      final builder = _PathBuilder();
      writeSvgPathDataToPath(icon.$3, builder);
      return builder.path;
    });
    final (width, height, _) = icon;
    final scale = size.width / (width > height ? width : height);
    canvas
      ..translate((size.width - width * scale) / 2, (size.height - height * scale) / 2)
      ..scale(scale)
      ..drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FaPainter old) => old.name != name || old.color != color;
}

/// A bundled Font Awesome icon, tinted like a system one.
class Fa extends StatelessWidget {
  const Fa(this.name, {super.key, this.size = 19, this.color});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FaPainter(name, color ?? IconTheme.of(context).color ?? SmbTheme.of(context).primary)),
  );
}

String faName(String? icon) {
  if (icon == null) return 'fa-tag';
  if (faIcons.containsKey(icon)) return icon;
  return SmbIcon.symbols[icon] ?? 'fa-tag';
}

final _images = <String, MemoryImage>{};

/// A category or account icon: an SMB Font Awesome name, or "img:<base64 PNG>" for an imported picture.
/// The picture lives in the item itself, so backup and sync carry it along.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(this.icon, {super.key, this.size = 19, this.color});
  final String? icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final value = icon;
    if (value != null && value.startsWith('img:')) {
      try {
        final image = _images.putIfAbsent(value, () => MemoryImage(base64Decode(value.substring(4))));
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image(image: image, width: 22, height: 22, fit: BoxFit.contain),
        );
      } on FormatException {
        return Fa('fa-tag', size: size, color: color);
      }
    }
    return Fa(faName(value), size: size, color: color);
  }
}

final _menuIcons = <String, Uint8List>{};

/// A category's icon as a picture for the system's menu: 20 points at three pixels each.
Future<Map<String, Object?>> menuIcon(String icon) async {
  if (icon.startsWith('img:')) {
    try {
      return {'image': base64Decode(icon.substring(4)), 'tinted': false};
    } on FormatException {
      icon = 'fa-tag';
    }
  }
  final name = faName(icon);
  var png = _menuIcons[name];
  if (png == null) {
    const side = 60;
    final recorder = ui.PictureRecorder();
    _FaPainter(name, const Color(0xff000000)).paint(Canvas(recorder), const Size.square(60));
    final picture = recorder.endRecording();
    final image = await picture.toImage(side, side);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    image.dispose();
    if (data == null) return const {};
    png = _menuIcons[name] = data.buffer.asUint8List();
  }
  return {'image': png, 'tinted': true};
}

/// A category or account icon in its tinted circle.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.size = 36});
  final String? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = SmbTheme.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: theme.primary.withValues(alpha: 0.14), shape: BoxShape.circle),
        child: CategoryIcon(icon, color: theme.primary),
      ),
    );
  }
}

const accountIcons = [
  'fa-wallet',
  'fa-money-bill-wave',
  'fa-building-columns',
  'fa-credit-card',
  'fa-piggy-bank',
  'fa-mobile-screen-button',
  'fa-coins',
  'fa-sack-dollar',
  'fa-landmark',
  'fa-chart-line',
  'fa-vault',
  'fa-house',
];

String accountIcon(Account a) => a.icon ?? (a.accountKind == AccountKind.credit ? 'fa-credit-card' : 'fa-wallet');
