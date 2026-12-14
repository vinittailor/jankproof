import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/material.dart';

import 'src/ui/session.dart';

void main() => runApp(const JankProofExtension());

/// Root of the JankProof DevTools tab.
class JankProofExtension extends StatelessWidget {
  const JankProofExtension({super.key});

  @override
  Widget build(BuildContext context) {
    return const DevToolsExtension(child: ConnectionGate());
  }
}
