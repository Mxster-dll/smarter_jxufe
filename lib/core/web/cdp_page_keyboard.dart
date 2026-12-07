/// A small allowlisted keyboard interface for trusted CDP key events.
library;

typedef CdpPageKeyboardSend = Future<Map<String, Object?>> Function(
  String method,
  Map<String, Object?> params,
);

class CdpPageKeyboard {
  CdpPageKeyboard({required CdpPageKeyboardSend send}) : _send = send;

  final CdpPageKeyboardSend _send;

  static const _keys = <String, ({String code, int virtualKeyCode, String key})>{
    'Enter': (code: 'Enter', virtualKeyCode: 13, key: 'Enter'),
    'Tab': (code: 'Tab', virtualKeyCode: 9, key: 'Tab'),
    'Escape': (code: 'Escape', virtualKeyCode: 27, key: 'Escape'),
    'ArrowUp': (code: 'ArrowUp', virtualKeyCode: 38, key: 'ArrowUp'),
    'ArrowDown': (code: 'ArrowDown', virtualKeyCode: 40, key: 'ArrowDown'),
    'ArrowLeft': (code: 'ArrowLeft', virtualKeyCode: 37, key: 'ArrowLeft'),
    'ArrowRight': (code: 'ArrowRight', virtualKeyCode: 39, key: 'ArrowRight'),
    'Home': (code: 'Home', virtualKeyCode: 36, key: 'Home'),
    'End': (code: 'End', virtualKeyCode: 35, key: 'End'),
    'PageUp': (code: 'PageUp', virtualKeyCode: 33, key: 'PageUp'),
    'PageDown': (code: 'PageDown', virtualKeyCode: 34, key: 'PageDown'),
    'Backspace': (code: 'Backspace', virtualKeyCode: 8, key: 'Backspace'),
    'Delete': (code: 'Delete', virtualKeyCode: 46, key: 'Delete'),
    'Space': (code: 'Space', virtualKeyCode: 32, key: ' '),
  };

  static bool supports(String key) => _keys.containsKey(key);

  Future<void> press(String key) async {
    final value = _keys[key];
    if (value == null) throw FormatException('Unsupported browser key: $key');
    final params = <String, Object?>{
      'key': value.key,
      'code': value.code,
      'windowsVirtualKeyCode': value.virtualKeyCode,
      'nativeVirtualKeyCode': value.virtualKeyCode,
    };
    await _send('Input.dispatchKeyEvent', {...params, 'type': 'keyDown'});
    await _send('Input.dispatchKeyEvent', {...params, 'type': 'keyUp'});
  }
}
