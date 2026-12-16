import 'dart:async';

import 'package:devtools_extensions/api.dart';
import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/material.dart';

import '../link.dart';
import '../live_controller.dart';
import '../prove_controller.dart';
import 'tabs.dart';

/// Waits for a connected app, then shows the tab for it. Rebuilt from
/// scratch when the main isolate changes (hot restart, new app).
class ConnectionGate extends StatelessWidget {
  const ConnectionGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: serviceManager.connectedState,
      builder: (context, state, _) {
        if (!state.connected) {
          return const _Message(
            'Waiting for a running Flutter app. Start your app with '
            '"flutter run --profile" and open DevTools from it.',
          );
        }
        return ValueListenableBuilder(
          valueListenable: serviceManager.isolateManager.mainIsolate,
          builder: (context, isolate, _) {
            final service = serviceManager.service;
            if (isolate?.id == null || service == null) {
              return const _Message('Connecting to the app...');
            }
            return Session(
              key: ValueKey(isolate!.id),
              linkBuilder: () async {
                final link = VmAppLink(service, isolate.id!);
                await link.start();
                return link;
              },
              appOperation: () async {
                // What the app is busy with ("recording" after the tab was
                // reloaded mid-recording). Read from the raw info reply.
                final r = await service.callServiceExtension(
                  'ext.jankproof.info',
                  isolateId: isolate.id,
                );
                return r.json?['operation'] as String?;
              },
            );
          },
        );
      },
    );
  }
}

/// One connected app: owns the link and the controllers.
class Session extends StatefulWidget {
  const Session({super.key, required this.linkBuilder, this.appOperation});

  final Future<AppLink> Function() linkBuilder;

  /// What the app is doing right now (`recording`, `replaying` or null).
  final Future<String?> Function()? appOperation;

  @override
  State<Session> createState() => _SessionState();
}

class _SessionState extends State<Session> {
  AppLink? _link;
  AppInfo? _info;
  LiveController? _live;
  ProveController? _prove;
  String? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    AppLink? link;
    try {
      link = await widget.linkBuilder();
      final info = await link.info();
      if (!mounted) return link.dispose();
      final live = LiveController(link, info);
      final prove = ProveController(
        link,
        info,
        onBusy: (busy) => live.paused = busy,
        budget: () => live.budget,
      );
      setState(() {
        _link = link;
        _info = info;
        _live = live;
        _prove = prove;
      });
      if (info.deepMode) unawaited(_resumeRecording(prove));
    } catch (e) {
      // Not handed over to the state yet, so nobody else disposes it.
      if (!identical(link, _link)) link?.dispose();
      if (mounted) setState(() => _error = 'Could not talk to the app: $e');
    }
  }

  Future<void> _resumeRecording(ProveController prove) async {
    try {
      final operation = await widget.appOperation?.call();
      if (mounted && operation == 'recording') prove.resumeRecording();
    } catch (_) {
      // Only a convenience: Record restarts a recording anyway.
    }
  }

  @override
  void dispose() {
    _live?.dispose();
    _prove?.dispose();
    _link?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) return _Message(error);
    final info = _info, live = _live, prove = _prove;
    if (info == null || live == null || prove == null) {
      return const _Message('Connecting to the app...');
    }
    if (info.protocolMismatch) {
      return _Message(
        'The jankproof package in your app (protocol ${info.protocol}) and '
        'this tab (protocol $supportedProtocol) are different versions. '
        'Run "flutter pub upgrade jankproof" and restart the app.',
      );
    }
    return JankProofTabs(
      info: info,
      live: live,
      prove: prove,
      copyText: (text, what) => extensionManager.postMessageToDevTools(
        CopyToClipboardExtensionEvent(content: text, successMessage: what),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
