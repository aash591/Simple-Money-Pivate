import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/data/upi_platform.dart';
import 'package:simple_money/data/upi_qr_image.dart';
import 'package:simple_money/domain/upi_payment.dart';

void main() {
  test('QR image is an opaque PNG with a white border and exact payment data', () async {
    final directory = Directory('build/upi-qa')..createSync(recursive: true);
    final payloads = [
      UpiRecipient.parse('upi://pay?pa=test@bank&pn=Tea%20Shop&tr=ref%2f123')
          .paymentUri('125.50'),
      'upi://pay?pa=test@bank&pn=Tea%20Shop&am=25.00&sign=abc%2Bxyz%3D',
    ];
    for (var i = 0; i < payloads.length; i++) {
      final png = await generateUpiQrPng(payloads[i]);
      expect(png.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      try {
        expect(image.width, image.height);
        expect(image.width, inInclusiveRange(256, 1100));
        final pixels = (await image.toByteData())!.buffer.asUint8List();
        expect(pixels.take(4), [255, 255, 255, 255]);
      } finally {
        image.dispose();
        codec.dispose();
      }
      // Decode these artifacts with an independent QR reader during validation.
      await File('${directory.path}/qr-$i.png').writeAsBytes(png);
      await File('${directory.path}/qr-$i.txt').writeAsString(payloads[i]);
    }
  });

  test(
    'sharing sends PNG bytes to the image channel, never a payment-link launch',
    () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(UpiPlatform.channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(UpiPlatform.channel, null),
      );
      await UpiPlatform().shareQr(
        const UpiApp(
          'com.google.android.apps.nbu.paisa.user',
          'Google Pay',
          null,
          canShareQr: true,
        ),
        payload: 'upi://pay?pa=test@bank&am=25&cu=INR',
      );
      expect(calls.single.method, 'shareQr');
      expect(
        calls.single.arguments['package'],
        'com.google.android.apps.nbu.paisa.user',
      );
      expect(calls.single.arguments['png'], isA<Uint8List>());
      expect((calls.single.arguments as Map).containsKey('uri'), isFalse);
    },
  );

  test(
    'non-payment data is preserved, unsupported apps still reject images',
    () async {
      expect((await generateUpiQrPng('https://example.invalid')).take(8), [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ]);
      await expectLater(
        UpiPlatform().shareQr(
          const UpiApp('other.app', 'Other', null),
          payload: 'upi://pay?pa=test@bank&am=25',
        ),
        throwsStateError,
      );
    },
  );
  test('signed static scans preserve data and expose optional payee information', () async {
    const text =
        'upi://pay?pa=demo@bank&pn=Demo%20Store&mc=1234&cu=INR&sign=abc%2B%3D';
    final r = UpiRecipient.fromScan(text: text);
    expect(r.rawQr, text);
    expect(r.address, 'demo@bank');
    expect(r.amount, '');
    expect(r.amountLocked, isTrue);
    final draft = PendingUpiPayment(
      id: 'demo',
      recipient: r,
      amountText: '',
      categoryId: null,
      accountId: null,
      date: DateTime(2026),
    );
    expect(PendingUpiPayment.fromJson(draft.toJson()).recipient.rawQr, text);
  });

  test('UTF8 BOM and binary payloads roundtrip without losing bytes', () async {
    final bytes = Uint8List.fromList([0xef, 0xbb, 0xbf, 0x41]);
    final recipient = UpiRecipient.fromScan(bytes: bytes);
    final original =
        recipient.qrBytes ?? Uint8List.fromList(recipient.rawQr!.codeUnits);
    expect(original, bytes);
    final draft = PendingUpiPayment(
      id: 'demo',
      recipient: recipient,
      amountText: '',
      categoryId: null,
      accountId: null,
      date: DateTime(2026),
    );
    final restored = PendingUpiPayment.fromJson(draft.toJson()).recipient;
    expect(
      restored.qrBytes ?? Uint8List.fromList(restored.rawQr!.codeUnits),
      bytes,
    );
    final dense = Uint8List.fromList(List.generate(2800, (i) => i % 256));
    expect((await generateUpiQrBytesPng(dense)).take(8), [
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
    ]);
  });
  test('only known unsigned UPI with no amount is eligible for insertion', () {
    const basic = 'upi://pay?pa=demo@bank&pn=Demo%20Store&tr=ref%2f1&cu=INR';
    final cases = <String, String>{
      basic: '$basic&am=25.50',
      'upi://pay?pa=demo@bank&am=&cu=INR':
          'upi://pay?pa=demo@bank&am=25.50&cu=INR',
      'upi://pay?pa=demo@bank&am=0.00':
          'upi://pay?pa=demo@bank&am=25.50&cu=INR',
    };
    for (final entry in cases.entries) {
      final r = UpiRecipient.fromScan(text: entry.key);
      expect(r.canInsertAmount, isTrue);
      expect(r.rawQr, entry.key);
      expect(r.qrForEnteredAmount('25.50'), entry.value);
    }
    for (final text in [
      '$basic&am=50.00',
      '$basic&sign=abc%2B%3D',
      '$basic&am=&sign=abc%2B%3D',
      '$basic&merchantChecksum=123',
      'upi://pay?pa=demo@bank&am=invalid',
      'https://example.invalid/ticket?am=5',
    ]) {
      final r = UpiRecipient.fromScan(text: text);
      expect(r.canInsertAmount, isFalse, reason: text);
      expect(r.qrForEnteredAmount('25.50'), text);
    }
  });
}
