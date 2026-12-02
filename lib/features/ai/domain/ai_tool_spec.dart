/// Flutter-free description of a model-callable function.
library;

class AiToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const AiToolSpec({
    required this.name,
    required this.description,
    this.parameters = const {'type': 'object', 'properties': <String, dynamic>{}},
  });

  Map<String, dynamic> toWire() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };

  @override
  String toString() => 'AiToolSpec($name)';
}
