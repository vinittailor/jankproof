import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/material.dart';

void main() => runApp(const JankProofExtension());

/// Root of the JankProof DevTools tab.
class JankProofExtension extends StatelessWidget {
  const JankProofExtension({super.key});

  @override
  Widget build(BuildContext context) {
    return const DevToolsExtension(child: HomeScreen());
  }
}

/// Phase 1 placeholder: proves the tab loads and sees the connected app.
/// Phase 2 replaces it with the Live, Findings and Prove views.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('JankProof', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          ValueListenableBuilder(
            valueListenable: serviceManager.connectedState,
            builder: (context, state, _) => Text(
              state.connected
                  ? 'Connected to your app. The Live, Findings and Prove views arrive in Phase 2.'
                  : 'Waiting for a running Flutter app...',
            ),
          ),
        ],
      ),
    );
  }
}
