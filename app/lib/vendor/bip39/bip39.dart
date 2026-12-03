// Vendor 自 pub.dev bip39 1.0.6（BSD-3-Clause，原作者 bitcoinjs/bip39 的 Dart 移植）。
//
// 为什么 vendor 而不直接依赖：bip39 1.0.6 锁 pointycastle ^3，而 web3dart 3.x
// 要 pointycastle ^4，二者版本解冲突失败（2026-12-03）。bip39 已 5 年未更新，
// 它用到的 pointycastle API（PBKDF2KeyDerivator/HMac/SHA512Digest）在 4.x 完全兼容，
// 故把仅有的两个源文件拷进本目录，依赖改为 ^4.0.0，随主工程一起编译。
//
// 原包 pubspec 依赖：pointycastle / hex / crypto（后两个主工程已有）。
library bip39;

export 'bip39_base.dart';
