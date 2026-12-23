import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/receipt_parser.dart';

enum ReceiptImageSource { camera, gallery }

class ScannedReceipt {
  const ScannedReceipt({
    required this.image,
    required this.imageHash,
    required this.reading,
    this.invoiceHint,
    this.rawText = '',
  });
  final XFile image;
  final String imageHash;
  final ReceiptReading reading;
  final String? invoiceHint;
  final String rawText;
}

abstract interface class ReceiptScanner {
  Future<ScannedReceipt?> scan(ReceiptImageSource source);
  Future<ScannedReceipt?> takeRecovered();
}

class AndroidReceiptScanner implements ReceiptScanner {
  AndroidReceiptScanner({bool recoverPicker = true}) {
    if (recoverPicker) _recovered = _recover();
  }
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final _picker = ImagePicker();
  Future<XFile?>? _recovered;

  Future<XFile?> _recover() async {
    try {
      final result = await _picker.retrieveLostData();
      return result.files?.firstOrNull;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ScannedReceipt?> takeRecovered() async {
    final recovery = _recovered;
    _recovered = null;
    final image = await recovery;
    return image == null ? null : _read(image);
  }

  @override
  Future<ScannedReceipt?> scan(ReceiptImageSource source) async {
    final image = await _pick(source);
    return image == null ? null : _read(image);
  }

  Future<XFile?> _pick(ReceiptImageSource source) async {
    if (source == ReceiptImageSource.camera) {
      try {
        return await _scanDocument();
      } on _DocumentScannerUnavailable {
        // Devices without Google Play services fall back to the plain camera.
      }
    }
    return _picker.pickImage(
      source: source == ReceiptImageSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      requestFullMetadata: false,
    );
  }

  /// ML Kit Document Scanner: finds the receipt edges, crops, straightens and
  /// removes shadows before OCR. The UI and model come from Google Play
  /// services, so the app needs no camera permission for this path.
  Future<XFile?> _scanDocument() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        mode: ScannerMode.full,
        pageLimit: 1,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final path = result.images?.firstOrNull;
      return path == null ? null : XFile(path);
    } on PlatformException catch (error) {
      if (error.message == 'Operation cancelled') return null;
      throw const _DocumentScannerUnavailable();
    } on MissingPluginException {
      throw const _DocumentScannerUnavailable();
    } finally {
      try {
        await scanner.close();
      } catch (_) {}
    }
  }

  Future<RecognizedText> _recognize(XFile image) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return await recognizer.processImage(InputImage.fromFilePath(image.path));
    } finally {
      await recognizer.close();
    }
  }

  /// The developer entry point presents this in memory, local to the device.
  Future<Map<String, Object?>?> inspect(ReceiptImageSource source) async {
    if (!kDebugMode || !supported) return null;
    final image = await _pick(source);
    return image == null ? null : inspectFile(image);
  }

  Future<Map<String, Object?>> inspectFile(XFile image) async {
    if (!kDebugMode || !supported) {
      throw UnsupportedError(
        'Receipt inspection requires an Android debug build.',
      );
    }
    final trace = <String, Object?>{};
    await _read(image, trace: trace);
    return trace;
  }

  Future<ScannedReceipt> _read(
    XFile image, {
    Map<String, Object?>? trace,
  }) async {
    final clock = Stopwatch()..start();
    final hash = await sha256.bind(image.openRead()).first;
    final hashUs = clock.elapsedMicroseconds;
    final recognized = await _recognize(image);
    final ocrUs = clock.elapsedMicroseconds - hashUs;
    clock.reset();
    final lines = [
      for (final (blockId, block) in recognized.blocks.indexed)
        for (final (lineId, line) in block.lines.indexed)
          ReceiptLine(
            line.text,
            line.boundingBox.left,
            line.boundingBox.top,
            line.boundingBox.right,
            line.boundingBox.bottom,
            angleDegrees: line.angle,
            id: '$blockId.$lineId',
            block: blockId,
            confidence: line.confidence,
          ),
    ];
    final reading = const ReceiptParser().parse(lines);
    final parseUs = clock.elapsedMicroseconds;
    final identity = reading.invoiceIdentity;
    if (trace != null) {
      trace.addAll({
        'image': await _imageInfo(image, lines),
        'timeUs': {
          'hash': hashUs,
          'ocr': ocrUs,
          'layoutAndExtraction': parseUs,
        },
        'ocrPassCount': 1,
        'rawText': recognized.text,
        'lines': [
          for (final line in lines)
            {
              'text': line.text,
              'box': line.bounds.toJson(),
              'id': line.id,
              'block': line.block,
              'angle': line.angleDegrees,
              'ocrConfidence': line.confidence,
            },
        ],
        'blocks': [
          for (final (blockId, block) in recognized.blocks.indexed)
            {
              'id': blockId,
              'text': block.text,
              'box': _box(block.boundingBox),
              'corners': [
                for (final p in block.cornerPoints) [p.x, p.y],
              ],
              'lines': [
                for (final (lineId, line) in block.lines.indexed)
                  {
                    'id': '$blockId.$lineId',
                    'corners': [
                      for (final p in line.cornerPoints) [p.x, p.y],
                    ],
                    'elements': [
                      for (final element in line.elements)
                        {
                          'text': element.text,
                          'box': _box(element.boundingBox),
                          'corners': [
                            for (final p in element.cornerPoints) [p.x, p.y],
                          ],
                          'angle': element.angle,
                          'ocrConfidence': element.confidence,
                        },
                    ],
                  },
              ],
            },
        ],
        'extraction': reading.toDebugJson(),
      });
    }
    return ScannedReceipt(
      image: image,
      imageHash: hash.toString(),
      reading: reading,
      rawText: recognized.text,
      invoiceHint: identity == null
          ? null
          : sha256.convert(utf8.encode(identity)).toString(),
    );
  }
}

class _DocumentScannerUnavailable implements Exception {
  const _DocumentScannerUnavailable();
}

List<double> _box(ui.Rect box) => [box.left, box.top, box.right, box.bottom];

Future<Map<String, Object?>> _imageInfo(
  XFile image,
  List<ReceiptLine> lines,
) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(image.path);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return {
        'encodedSize': [descriptor.width, descriptor.height],
        'sentToOcr': 'Original file path, without app resize or re-encoding',
        'boundsCheck': lines.isEmpty ? 'noText' : 'hasText',
        'qualityHints': [
          if (lines.isEmpty)
            'No OCR lines. The image may be unclear or cropped.',
          if (descriptor.width < 320 || descriptor.height < 320)
            'Short side below 320 pixels. Inspect small text before use.',
        ],
      };
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}
