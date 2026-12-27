import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:orbit/ui/next/kit.dart';
import 'package:orbit/ui/next/palette.dart';

/// The QR scanner of the new interface: the camera with a torch, or the clipboard, or a picture
/// from the gallery. Returns the text found, or null.
Future<String?> scanQrNext(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<String>(MaterialPageRoute(builder: (_) => const QrPage()));

class QrPage extends StatefulWidget {
  const QrPage({super.key});

  @override
  State<QrPage> createState() => _QrPageState();
}

class _QrPageState extends State<QrPage> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(String value) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(value.trim());
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      toast(context, 'В буфере ничего нет');
      return;
    }
    _finish(text);
  }

  Future<void> _gallery() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (image == null || !mounted) return;
      final capture = await _controller.analyzeImage(image.path, formats: const [BarcodeFormat.qrCode]);
      final value = capture?.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
      if (!mounted) return;
      if (value == null || value.trim().isEmpty) {
        toast(context, 'На картинке не нашёлся QR-код');
      } else {
        _finish(value);
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, 'Не удалось открыть картинку: ${e.message ?? e.code}');
    } on Object catch (e) {
      if (mounted) toast(context, 'Не удалось прочитать картинку: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final inset = MediaQuery.viewPaddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                final value = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
                if (value != null) _finish(value);
              },
              // said inside the frame
              errorBuilder: (context, error) => const SizedBox(),
            ),
          ),
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: _controller,
              builder: (context, state, _) => _Finder(accent: p.accent, noCamera: state.error != null),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: math.max(16, inset.top + 4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  NIconButton(
                    icon: Icons.arrow_back_rounded,
                    size: 24,
                    label: 'Назад',
                    color: Colors.white,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text('QR-код', style: ns(18, FontWeight.w700, Colors.white))),
                  ValueListenableBuilder(
                    valueListenable: _controller,
                    builder: (context, state, _) => NIconButton(
                      icon: state.torchState == TorchState.on ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      size: 24,
                      label: 'Фонарик',
                      color: state.torchState == TorchState.unavailable ? Colors.white38 : Colors.white,
                      onPressed: state.torchState == TorchState.unavailable ? null : _controller.toggleTorch,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: math.max(34, inset.bottom + 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NPrimaryButton(
                  label: 'Вставить из буфера',
                  icon: Icons.content_paste_rounded,
                  radius: 26,
                  gap: 8,
                  iconSize: 19,
                  weight: FontWeight.w700,
                  onPressed: _paste,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _busy ? null : _gallery,
                    child: _busy
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                          )
                        : Text('Выбрать из галереи', style: ns(15, FontWeight.w700, Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The frame to aim with, a little above the middle, and what it reads.
class _Finder extends StatelessWidget {
  const _Finder({required this.accent, required this.noCamera});

  final Color accent;
  final bool noCamera;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          // 210 of 844 as designed; on a short screen, clear of the buttons under it
          top: math.max(72, math.min(box.maxHeight * 210 / 844, box.maxHeight - 480)),
          child: IgnorePointer(
            child: Column(
              children: [
                Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: accent, width: 2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  padding: const EdgeInsets.all(18),
                  alignment: Alignment.center,
                  child: noCamera
                      ? Text(
                          'Нет доступа к камере.\nРазрешите его в настройках Android — или вставьте ссылку из буфера.',
                          textAlign: TextAlign.center,
                          style: ns(13, FontWeight.w400, NextPalette.normal.text2, height: 1.45),
                        )
                      : null,
                ),
                const SizedBox(height: 28),
                Text(
                  'Наведите камеру на QR-код подписки',
                  textAlign: TextAlign.center,
                  style: ns(15, FontWeight.w600, Colors.white),
                ),
                const SizedBox(height: 8),
                Text(
                  'Ссылки, Xray JSON, Happ, INCY и qWDTT',
                  textAlign: TextAlign.center,
                  style: ns(12, FontWeight.w400, NextPalette.normal.text2),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
