import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

// `decOfficeBridgeActive` is a JavaScript function defined in
// web/office_bridge.js. It must be called: reading it as a getter returns the
// function object, which dart2js treats as truthy, so the Word bridge looked
// active on every Web page.
@JS('decOfficeBridgeActive')
external JSBoolean _bridgeActive();

@JS('decOfficeReceiveSelection')
external JSPromise<JSString> _receiveSelection();

@JS('decOfficeSendDocx')
external JSPromise<JSString> _sendDocx(JSString base64, JSString fileName);

class OfficeBridge {
  bool get active {
    try {
      return _bridgeActive().toDart == true;
    } catch (_) {
      return false;
    }
  }

  Future<String> receiveSelection() async =>
      (await _receiveSelection().toDart).toDart;

  Future<String> sendDocument(Uint8List bytes, String fileName) async =>
      (await _sendDocx(base64Encode(bytes).toJS, fileName.toJS).toDart).toDart;
}
