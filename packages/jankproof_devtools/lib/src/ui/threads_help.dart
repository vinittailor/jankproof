import 'package:flutter/material.dart';

/// An info button that explains the UI and raster threads in plain words,
/// and why a slow API on its own does not make frames slow.
///
/// The same button and text are used wherever the tab shows UI and raster
/// time, so the help is always found the same way.
class ThreadsHelpButton extends StatelessWidget {
  const ThreadsHelpButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.info_outline, size: 18),
      tooltip: 'What UI and raster mean',
      // Small enough to sit in a line of 12 px text, like DevTools' own
      // icon buttons, without making that line taller.
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => const _ThreadsHelpDialog(),
      ),
    );
  }
}

class _ThreadsHelpDialog extends StatelessWidget {
  const _ThreadsHelpDialog();

  @override
  Widget build(BuildContext context) {
    final heading = Theme.of(context).textTheme.titleSmall;
    Widget section(String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: heading),
          const SizedBox(height: 4),
          Text(body),
        ],
      ),
    );
    return AlertDialog(
      title: const Text('UI and raster time'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text(
                  'Flutter makes every frame in two steps, on two threads. '
                  'The frame is smooth only when both steps finish within '
                  'the budget.',
                ),
              ),
              section(
                'UI thread: your Dart code',
                'Runs your build() methods, layout, and anything else your '
                    'Dart code does on the main isolate, such as decoding '
                    'JSON, sorting a list or a long loop. When the UI bar is '
                    'over budget, the fix is in your code: click the frame '
                    'to see which of your functions were running.',
              ),
              section(
                'Raster thread: drawing',
                'Turns what the UI thread built into pixels on the GPU. '
                    "It runs inside Flutter's engine, so none of your lines "
                    'show up for it. Blur, opacity, clips, shadows, large '
                    'images and the first use of a shader make it slow.',
              ),
              section(
                'What about a slow API?',
                'Waiting for a network reply does not slow frames down. '
                    'While your app waits, the UI thread is free and keeps '
                    'drawing, so a slow API shows up as a long spinner, not '
                    'as red bars. The work after the reply arrives can cause '
                    'jank: decoding a large JSON body or building a long '
                    'list in one go runs on the UI thread, so the function '
                    'that does it shows up in the slow frame. Move big '
                    'decoding off the UI thread with compute() or '
                    'Isolate.run().',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Got it'),
        ),
      ],
    );
  }
}
