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

  /// Android offers the image as an original PNG document rather than media.
  /// Other platforms can download/save the same unmodified file.
  Future<void> shareDebtStatement(Uint8List png) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await channel.invokeMethod<void>('shareDebtStatement', {'png': png});
    } else {
      await FilePicker.saveFile(
        fileName: 'SimpleMoney-Debt-Statement.png',
        bytes: png,
        mimeType: 'image/png',
      );
    }
  }
}
