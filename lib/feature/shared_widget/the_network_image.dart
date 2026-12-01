import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Standard network image with a shimmer placeholder.
class TheNetworkImage extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  const TheNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final logicalWidth = width ?? constraints.maxWidth;
      // Round up to reuse the same decoded image across nearby layout sizes.
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final boundedWidth = logicalWidth.isFinite
          ? constraints.constrainWidth(logicalWidth)
          : constraints.maxWidth;
      final cacheWidth = boundedWidth.isFinite && boundedWidth > 0
          ? (boundedWidth * dpr / 64).ceil() * 64
          : null;
      return ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.zero,
        child: CachedNetworkImage(
          imageUrl: url,
          memCacheWidth: cacheWidth,
          width: width,
          height: height,
          fit: fit,
          placeholder: (context, _) => Shimmer.fromColors(
            baseColor: Colors.grey.shade300,
            highlightColor: Colors.grey.shade100,
            child: Container(width: width, height: height, color: Colors.white),
          ),
          errorWidget: (context, _, __) => Container(
            width: width,
            height: height,
            color: Colors.grey.shade200,
            child: const Icon(Icons.image_not_supported_outlined),
          ),
        ),
      );
    });
  }
}
