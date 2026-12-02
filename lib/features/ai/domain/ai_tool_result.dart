/// Flutter-free result returned after an AI-requested tool operation.
library;

class AiToolResult {
  final bool ok;
  final String content;
  final Map<String, dynamic>? ui;

  const AiToolResult.ok(this.content, {this.ui}) : ok = true;
  const AiToolResult.fail(this.content, {this.ui}) : ok = false;

  @override
  String toString() => 'AiToolResult(ok=$ok, ${content.length}字)';
}
