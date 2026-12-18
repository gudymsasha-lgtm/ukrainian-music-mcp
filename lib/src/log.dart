import 'dart:io';

/// Writes a diagnostic line to stderr.
///
/// stdout belongs to the MCP protocol, so nothing else may be printed there.
void log(String message) => stderr.writeln('[ukrainian-music-mcp] $message');
