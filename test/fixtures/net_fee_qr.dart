import 'dart:convert';
import 'dart:typed_data';

/// Synthetic 1-bit PNG encoding weixin://wxpay/bizpayurl?pr=TESTONLYTOKEN.
/// No real payment token; the 1-bit format also exercises pixel conversion.
final Uint8List sampleWeChatQrPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAKQAAACkAQAAAAAxzrjsAAABFUlEQVR42u2XsZHsMAxDH3cuhzrY'
  '/styB2AFuMDe6H6I7C+dSAwwmicKGE/4W/viX/Xt/h/dmTkcYO9lS1cJA4OOks55fwBGyGQEoy6d'
  'iznaPvVzxMpd3RjBlYW4ozuBAX2cAeSGP5C7RPCzjju6OMTi/jq6L8DCA0arS6c2vzqs4H0hhlR0'
  'SYJsQ4QS9fgaK8TkucbWvSWxY6NnU5ozGxFZ99FrHEKMhWOVOEyA0Yo1aEHU3huKIiSTEocXcMzs'
  'bJbjlp9xm4Mj2S77g4ySO4LocYgVlj1SUI8D8DxhCfc4PK6gSKHkD5883jfGM3I3N98XuxPtlHP+'
  'jcgxJV//8JUAPyFXmrOdgbUijenl/Pc/4Nv91C9F2PqLdBaxlwAAAABJRU5ErkJggg==',
);

/// Synthetic QR with the payment endpoint but no payment token.
final Uint8List sampleIncompleteWeChatQrPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAG8AAABvAQAAAADKvqPNAAAA4UlEQVR42u3Uuw2EMAwGYEcU'
  '6bgFIrEGXVaCBUAswEzuvAYSE9CliPA5VwBXHPf3d67yIVngRyC9xk4/TyaXdBIiD1B046X2'
  'jR0AUp+qPQYHktdJYWroBaRu0uzx8pE3tHrFci/l37BEHt8a+5lMHQVq1zkC1GVke2glI2y'
  '2tAxEgwfIOreVjQmi5NL2FDqE/JqmbYsClKYcvG0LQqp96CINESBTL9nxObI7annXJpkiw'
  'DJ9Sw+DB2h7lVbLHQWhrTdZOAWZ+3MK31m3doUR2v21tocHwlLv4vSY/i3/v9yDT5D4qYa1'
  'goSjAAAAAElFTkSuQmCC',
);
