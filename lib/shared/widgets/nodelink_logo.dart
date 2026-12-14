import 'package:flutter/material.dart';

class NodelinkLogo extends StatelessWidget {
  const NodelinkLogo({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.22),
    child: Image.asset(
      'assets/branding/nodelink.png',
      width: size,
      height: size,
      semanticLabel: 'NodeLink logo',
    ),
  );
}
