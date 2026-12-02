import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// One page per image, in input order. Each page retains the image's aspect
/// ratio and fits inside A4 portrait or landscape, without cropping.
Future<Uint8List> imagesToPdf(List<Uint8List> imageBytes) =>
    Isolate.run(() => _buildPdf(imageBytes));

Uint8List _buildPdf(List<Uint8List> imageBytes) {
  if (imageBytes.isEmpty) throw ArgumentError('至少选择一张图片');
  final document = _JpegPagePdf(imageBytes.length);
  for (var i = 0; i < imageBytes.length; i++) {
    final img.Image? image;
    try {
      image = img.decodeImage(imageBytes[i]);
    } catch (_) {
      throw FormatException('第 ${i + 1} 张图片无法识别');
    }
    if (image == null || image.width <= 0 || image.height <= 0) {
      throw FormatException('第 ${i + 1} 张图片无法识别');
    }
    final decoded = img.bakeOrientation(image);
    // Composite transparency onto white before converting to JPEG.
    final flattened = img.Image(width: decoded.width, height: decoded.height);
    img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flattened, decoded);
    document.addPage(
      img.encodeJpg(flattened, quality: 92), decoded.width, decoded.height,
    );
  }
  return document.finish();
}

/// Minimal PDF writer for a fixed layout: one opaque RGB JPEG fills each page.
/// No supplied text or metadata is interpolated into the PDF syntax.
class _JpegPagePdf {
  _JpegPagePdf(int pageCount) {
    _write('%PDF-1.4\n%');
    _bytes.add(const [0xe2, 0xe3, 0xcf, 0xd3, 0x0a]);
    _object('<< /Type /Catalog /Pages 2 0 R >>');
    final pages = List.generate(pageCount, (i) => '${i * 3 + 3} 0 R').join(' ');
    _object('<< /Type /Pages /Count $pageCount /Kids [$pages] >>');
  }

  final _bytes = BytesBuilder(copy: false);
  final _offsets = <int>[0];

  void _write(String value) => _bytes.add(ascii.encode(value));

  void _startObject() {
    final id = _offsets.length;
    _offsets.add(_bytes.length);
    _write('$id 0 obj\n');
  }

  void _object(String value) {
    _startObject();
    _write('$value\nendobj\n');
  }

  void _stream(List<int> data, {String entries = ''}) {
    _startObject();
    _write('<< /Length ${data.length}$entries >>\nstream\n');
    _bytes.add(data);
    _write('\nendstream\nendobj\n');
  }

  void addPage(Uint8List jpeg, int width, int height) {
    final landscape = width > height;
    final scale = math.min(
      (landscape ? 841.89 : 595.28) / width,
      (landscape ? 595.28 : 841.89) / height,
    );
    final w = (width * scale).toStringAsFixed(6);
    final h = (height * scale).toStringAsFixed(6);
    final page = _offsets.length;
    _object(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $w $h] '
      '/Resources << /XObject << /Im0 ${page + 2} 0 R >> >> '
      '/Contents ${page + 1} 0 R >>',
    );
    _stream(ascii.encode('q\n$w 0 0 $h 0 0 cm\n/Im0 Do\nQ\n'));
    _stream(
      jpeg,
      entries: ' /Type /XObject /Subtype /Image /Width $width /Height $height'
          ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode',
    );
  }

  Uint8List finish() {
    final xrefStart = _bytes.length;
    _write('xref\n0 ${_offsets.length}\n0000000000 65535 f \n');
    for (final offset in _offsets.skip(1)) {
      _write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    _write(
      'trailer\n<< /Size ${_offsets.length} /Root 1 0 R >>\n'
      'startxref\n$xrefStart\n%%EOF\n',
    );
    return _bytes.takeBytes();
  }
}
