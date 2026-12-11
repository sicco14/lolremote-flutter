import 'package:flutter/material.dart';

/// Network image that shows nothing on error (missing icons shouldn't break layouts).
class NetImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final Alignment alignment;

  const NetImage(this.url, {super.key, this.fit = BoxFit.cover, this.alignment = Alignment.center});

  @override
  Widget build(BuildContext context) {
    final u = url;
    if (u == null) return const SizedBox();
    return Image.network(
      u,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: true, // no flicker when the parent rebuilds
      errorBuilder: (_, _, _) => const SizedBox(),
    );
  }
}
