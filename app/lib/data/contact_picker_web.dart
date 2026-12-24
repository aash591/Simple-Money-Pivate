import 'dart:js_interop';

@JS('isSecureContext')
external bool get _isSecureContext;

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator(JSObject _) implements JSObject {
  external _ContactsManager? get contacts;
}

extension type _ContactsManager(JSObject _) implements JSObject {
  external JSPromise<JSArray<_Contact>> select(
    JSArray<JSString> properties,
    _ContactOptions options,
  );
}

extension type _ContactOptions._(JSObject _) implements JSObject {
  external factory _ContactOptions({required bool multiple});
}

extension type _Contact(JSObject _) implements JSObject {
  external JSArray<JSString>? get name;
  external JSArray<JSString>? get tel;
}

bool get browserContactPickerAvailable =>
    _isSecureContext && _navigator.contacts != null;

Future<({String? name, String? phone})?> pickBrowserContact() async {
  if (!browserContactPickerAvailable) return null;
  // Call select directly from the tap to retain browser user activation.
  final contacts = await _navigator.contacts!
      .select(['name'.toJS, 'tel'.toJS].toJS, _ContactOptions(multiple: false))
      .toDart;
  final contact = contacts.toDart.firstOrNull;
  if (contact == null) return null;
  return (
    name: contact.name?.toDart.firstOrNull?.toDart,
    phone: contact.tel?.toDart.firstOrNull?.toDart,
  );
}
