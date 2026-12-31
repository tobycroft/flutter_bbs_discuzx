import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// 支持动画 GIF / WebP / APNG 的图片组件。
///
/// 直接用 dart:ui 的 Codec 逐帧解码并按帧时长驱动重绘，
/// 避免 Image.memory / CachedNetworkImage 在部分场景下只显示首帧的问题。
/// 网络图片复用 [defaultCacheManager] 的磁盘缓存，与原有加载链路共用缓存目录。
class AnimatedImage extends StatefulWidget {
  const AnimatedImage({
    super.key,
    this.url,
    this.bytes,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.placeholder,
    this.errorBuilder,
    this.cacheManager,
  }) : assert(url != null || bytes != null, 'url 或 bytes 必须提供一个');

  final String? url;
  final Uint8List? bytes;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  final Widget Function(BuildContext)? placeholder;
  final Widget Function(BuildContext, Object)? errorBuilder;
  final BaseCacheManager? cacheManager;

  @override
  State<AnimatedImage> createState() => _AnimatedImageState();
}

class _AnimatedImageState extends State<AnimatedImage> {
  ui.Codec? _codec;
  ui.Image? _frame;
  Timer? _timer;
  Object? _error;
  String? _loadedUrl;
  Uint8List? _loadedBytes;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(AnimatedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.bytes != widget.bytes) {
      _reset();
      _prepare();
    }
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _codec?.dispose();
    _codec = null;
    _frame?.dispose();
    _frame = null;
    _loadedUrl = null;
    _loadedBytes = null;
  }

  Future<void> _prepare() async {
    Uint8List? data = widget.bytes;
    final url = widget.url;
    if (data == null && url != null) {
      try {
        final manager = widget.cacheManager ?? DefaultCacheManager();
        FileInfo? fileInfo;
        await for (final event in manager.getFileStream(url)) {
          if (event is FileInfo) fileInfo = event;
        }
        if (fileInfo == null) throw StateError('无法加载图片: $url');
        data = await fileInfo.file.readAsBytes();
      } catch (e) {
        if (!mounted) return;
        setState(() => _error = e);
        return;
      }
    }
    if (!mounted || data == null) return;
    _loadedUrl = url;
    _loadedBytes = data;

    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      // 不提前 dispose buffer：Codec 仍持有底层 native 数据，
      // 提前释放会导致 getNextFrame() 报 native peer collected。
      final codec = await ui.instantiateImageCodecWithSize(buffer);
      if (!mounted || _loadedUrl != url || _loadedBytes != data) {
        codec.dispose();
        return;
      }
      _codec = codec;
      if (codec.frameCount == 1) {
        final frame = await codec.getNextFrame();
        if (!mounted || _codec != codec) return;
        setState(() => _frame = frame.image);
      } else {
        await _nextFrame();
      }
    } catch (e, st) {
      debugPrint('[AnimatedImage] prepare failed: $e\n$st');
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _nextFrame() async {
    final codec = _codec;
    if (!mounted || codec == null) return;
    try {
      final frame = await codec.getNextFrame();
      if (!mounted || _codec != codec) return;
      setState(() {
        if (_frame != frame.image) _frame?.dispose();
        _frame = frame.image;
      });
      final delay = frame.duration > Duration.zero
          ? frame.duration
          : const Duration(milliseconds: 20);
      _timer = Timer(delay, _nextFrame);
    } catch (e, st) {
      debugPrint('[AnimatedImage] nextFrame stopped: $e\n$st');
      // Codec 已释放或页面已卸载，停止逐帧播放。
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return widget.errorBuilder?.call(context, _error!) ??
          const Icon(Icons.broken_image_outlined);
    }
    final frame = _frame;
    if (frame == null) {
      return widget.placeholder?.call(context) ??
          SizedBox(
            width: widget.width,
            height: widget.height ?? 120,
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
    }
    return RawImage(
      image: frame,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
    );
  }
}
