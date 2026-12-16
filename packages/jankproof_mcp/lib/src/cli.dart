/// The environment variable naming the Flutter app folder when
/// `--project` is not given.
const projectEnvVar = 'JANKPROOF_PROJECT';

/// Options that take a number; every other option value stays a string
/// (device ids and folder names can be all digits).
const numericOptions = {'seconds', 'top', 'pairs'};

/// The command line was wrong; [message] says how.
class UsageError implements Exception {
  /// An error explained by [message].
  UsageError(this.message);

  /// What was wrong.
  final String message;

  @override
  String toString() => message;
}

/// A parsed `jankproof_mcp` command line.
class CliArgs {
  /// Parsed arguments.
  const CliArgs({
    required this.command,
    required this.options,
    this.project,
    this.vmUri,
    this.json = false,
  });

  /// The tool to run once (`slow_frames`, `record`, `help` ...), or null
  /// to run the MCP server.
  final String? command;

  /// The other options, passed to the tool. Keys use underscores.
  final Map<String, Object?> options;

  /// The Flutter app folder: `--project`, else [projectEnvVar], else null
  /// (the current folder).
  final String? project;

  /// `--vm-uri`: connect to this app first.
  final String? vmUri;

  /// `--json`: print data instead of text.
  final bool json;

  /// True when this runs the MCP server.
  bool get serve => command == null;
}

/// Parses [argv]. No command (nothing, or only options) means the MCP
/// server, which accepts only `--project`. Throws a [UsageError].
CliArgs parseCli(
  List<String> argv, {
  Map<String, String> environment = const {},
}) {
  String? command;
  var rest = argv;
  if (argv.isNotEmpty && !argv.first.startsWith('-')) {
    command = argv.first.replaceAll('-', '_');
    rest = argv.sublist(1);
  } else if (argv.isNotEmpty &&
      (argv.first == '--help' || argv.first == '-h')) {
    command = 'help';
    rest = argv.sublist(1);
  }

  final options = <String, Object?>{};
  var json = false;
  for (var i = 0; i < rest.length; i++) {
    final a = rest[i];
    if (!a.startsWith('--') || a.length == 2) {
      throw UsageError('Unexpected "$a". See: jankproof_mcp help');
    }
    var name = a.substring(2);
    String? value;
    final eq = name.indexOf('=');
    if (eq >= 0) {
      value = name.substring(eq + 1);
      name = name.substring(0, eq);
    }
    final key = name.replaceAll('-', '_');
    if (key == 'json' || key == 'help') {
      if (value != null) throw UsageError('--$name takes no value.');
      if (key == 'json') json = true;
      if (key == 'help') command ??= 'help';
      continue;
    }
    if (value == null) {
      if (i + 1 >= rest.length) throw UsageError('--$name needs a value.');
      value = rest[++i];
    }
    if (numericOptions.contains(key)) {
      final n = num.tryParse(value);
      if (n == null) throw UsageError('--$name needs a number, not "$value".');
      options[key] = n;
    } else {
      options[key] = value;
    }
  }

  final project = options.remove('project') as String?;
  final envProject = environment[projectEnvVar];
  final vmUri = options.remove('vm_uri') as String?;
  if (command == null && (options.isNotEmpty || vmUri != null || json)) {
    final extra = [
      ...options.keys,
      if (vmUri != null) 'vm_uri',
      if (json) 'json',
    ].map((k) => '--${k.replaceAll('_', '-')}').join(', ');
    throw UsageError(
      'The MCP server only takes --project. Unexpected: $extra. '
      'To run one tool, name it first, for example: jankproof_mcp status',
    );
  }
  return CliArgs(
    command: command,
    options: options,
    project:
        project ?? (envProject?.trim().isEmpty ?? true ? null : envProject),
    vmUri: vmUri,
    json: json,
  );
}
