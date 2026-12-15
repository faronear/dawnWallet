import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../l10n/app_localizations.dart';

/// 扫码识别弹层（老板 2026-12-13）：全屏摄像头取景，识别到二维码即 pop
/// 回传内容。摄像头不可用（权限拒绝/无摄像头）显示占位提示。
/// mobile_scanner 处理放大/对焦；识别一次即停防重复回调。
/// 共享组件（2026-12-15 抽取）：转账弹层扫地址、向导导入流扫助记词共用。
class AddressScanDialog extends StatefulWidget {
  const AddressScanDialog({super.key, required this.title});

  final String title;

  @override
  State<AddressScanDialog> createState() => _AddressScanDialogState();
}

class _AddressScanDialogState extends State<AddressScanDialog> {
  final _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(widget.title),
      ),
      body: Stack(
        children: [
          // 摄像头不可用（权限拒绝/无设备）时由 errorBuilder 渲染占位提示，
          // 正常取景时不显示（code review 2026-12-15：此前无条件渲染会
          // 盖在正常画面上误导用户）
          MobileScanner(
            controller: _controller,
            errorBuilder: (context, error) => Positioned.fill(
              child: Container(
                color: Colors.black,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  AppLocalizations.of(context)!.assetPageScanCameraOff,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ),
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final value = barcode.rawValue;
                if (value != null && value.isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, value);
                  return;
                }
              }
            },
          ),
        ],
      ),
    );
  }
}
