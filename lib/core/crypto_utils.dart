import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

BigInt _bytesToUnsignedBigInt(Uint8List bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

/// 正方教务 RSA PKCS#1 v1.5 加密（与服务端 login_getPublicKey 返回的 Base64 modulus/exponent 严格一致）
String encryptZhengfangPassword(
  String password,
  String modulusB64,
  String exponentB64,
) {
  final modBytes = base64Decode(modulusB64.trim());
  final expBytes = base64Decode(exponentB64.trim());
  final modulus = _bytesToUnsignedBigInt(modBytes);
  final exponent = _bytesToUnsignedBigInt(expBytes);

  final pubKey = RSAPublicKey(modulus, exponent);
  final encryptor = PKCS1Encoding(RSAEngine())
    ..init(true, PublicKeyParameter<RSAPublicKey>(pubKey));

  final plainBytes = Uint8List.fromList(utf8.encode(password));
  final encrypted = encryptor.process(plainBytes);
  return base64Encode(encrypted);
}

/// 超星学习通登录 AES-128-CBC + PKCS7 加密（Key 与 IV 均为 u2oh6Vu^HWe4_AES）
String chaoxingAesEncrypt(String plainText) {
  final keyBytes = Uint8List.fromList(utf8.encode('u2oh6Vu^HWe4_AES'));
  final cipher = PaddedBlockCipherImpl(
    PKCS7Padding(),
    CBCBlockCipher(AESEngine()),
  )..init(
      true,
      PaddedBlockCipherParameters<CipherParameters?, CipherParameters?>(
        ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), keyBytes),
        null,
      ),
    );

  final input = Uint8List.fromList(utf8.encode(plainText));
  final output = cipher.process(input);
  return base64Encode(output);
}

/// 淘宝/菜鸟 MTOP 签名用小写 MD5
String md5Hex(String input) => md5.convert(utf8.encode(input)).toString();
