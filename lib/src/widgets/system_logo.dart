import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../utils/logo_utils.dart';

class SystemLogo extends StatefulWidget {
  final String dataUri;
  final double size;
  final double iconSize;
  final Color backgroundColor;
  final Color iconColor;
  final double borderRadius;

  const SystemLogo({
    super.key,
    required this.dataUri,
    required this.size,
    required this.backgroundColor,
    required this.iconColor,
    this.iconSize = 24,
    this.borderRadius = 8,
  });

  @override
  State<SystemLogo> createState() => _SystemLogoState();
}

class _SystemLogoState extends State<SystemLogo> {
  static final Map<String, Uint8List> _decodedCache = <String, Uint8List>{};

  late String _source;
  Uint8List? _imageBytes;

  @override
  void initState() {
    super.initState();
    _source = widget.dataUri;
    _imageBytes = _decodeImage(widget.dataUri);
  }

  @override
  void didUpdateWidget(covariant SystemLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataUri != widget.dataUri) {
      _source = widget.dataUri;
      _imageBytes = _decodeImage(widget.dataUri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageBytes = _imageBytes;
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: imageBytes == null
          ? Icon(
              Icons.local_hospital,
              color: widget.iconColor,
              size: widget.iconSize,
            )
          : Image.memory(
              imageBytes,
              key: ValueKey<String>(_source),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) => Icon(
                Icons.local_hospital,
                color: widget.iconColor,
                size: widget.iconSize,
              ),
            ),
    );
  }

  Uint8List? _decodeImage(String dataUri) {
    final cached = _decodedCache[dataUri];
    if (cached != null) return cached;

    final decoded = decodeLogoDataUri(dataUri);
    if (decoded == null) {
      _decodedCache.remove(dataUri);
      return null;
    }
    _decodedCache[dataUri] = decoded;
    return decoded;
  }
}
