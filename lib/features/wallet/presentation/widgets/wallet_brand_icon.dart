import 'package:flutter/material.dart';

class WalletBrandIcon extends StatelessWidget {
  const WalletBrandIcon({
    super.key,
    required this.bank,
    required this.fallback,
    this.width = 32,
  });

  final String bank;
  final Widget fallback;
  final double width;

  // Brand marks from idn-finlogos, revision 443e012b93e5ebeb9948a12de054abca4412a7e6.
  static const _assets = {
    'bca': 'bca',
    'jago': 'jago',
    'bank jago': 'jago',
    'gopay': 'gopay',
    'shopeepay': 'shopee-pay',
    'mandiri': 'mandiri',
    'bni': 'bni',
    'bri': 'bri',
    'seabank': 'seabank',
    'dana': 'dana',
    'ovo': 'ovo',
  };

  @override
  Widget build(BuildContext context) {
    final asset = _assets[bank.trim().toLowerCase()];
    if (asset == null) return fallback;

    return Container(
      width: width,
      height: width * .78,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Image.asset(
        'assets/bank_logos/$asset.png',
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
