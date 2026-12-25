import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'contact_picker_stub.dart'
    if (dart.library.js_interop) 'contact_picker_web.dart';

class PickedContact {
  const PickedContact(this.name, this.phone);
  final String name;
  final String? phone;
}

/// The system contact picker and share sheet (see PeopleBridge.kt). Picking
/// hands over only the chosen contact, so no contacts permission is needed.
class PeoplePlatform {
  const PeoplePlatform();
  static const channel = MethodChannel('simple_money/people');

  bool get canPickContact => !kIsWeb || browserContactPickerAvailable;

  /// Null when nothing was picked.
  Future<PickedContact?> pickContact() async {
    final selected = kIsWeb ? await pickBrowserContact() : await _pickNative();
    final name = selected?.name?.trim();
    if (name == null || name.isEmpty) return null;
    final phone = selected?.phone?.trim();
    return PickedContact(
      name.length > 40 ? name.substring(0, 40).trim() : name,
      phone == null || phone.isEmpty ? null : phone,
    );
  }

  Future<({String? name, String? phone})?> _pickNative() async {
    final row = await channel.invokeMapMethod<String, String>('pickContact');
    return row == null ? null : (name: row['name'], phone: row['phone']);
  }

  Future<void> shareText(String text) =>
      channel.invokeMethod<void>('shareText', {'text': text});

  /// Android shares a real PNG or PDF MIME type. The PDF is the
  /// uncompressed-quality document route for messaging apps.
  Future<void> shareDebtStatement(
    Uint8List bytes, {
    bool document = false,
  }) async {
    final mime = document ? 'application/pdf' : 'image/png';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await channel.invokeMethod<void>('shareDebtStatement', {
        'bytes': bytes,
        'mime': mime,
      });
    } else {
      await FilePicker.saveFile(
        fileName: 'SimpleMoney-Debt-Statement.${document ? 'pdf' : 'png'}',
        bytes: bytes,
        mimeType: mime,
      );
    }
  }

  /// User-initiated report export: same private URI route as debt statements.
  Future<void> shareFinancialReport(Uint8List bytes) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await channel.invokeMethod<void>('shareFinancialReport', {
        'bytes': bytes,
      });
    } else {
      await FilePicker.saveFile(
        fileName: 'SimpleMoney-Financial-Report.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
    }
  }
}
