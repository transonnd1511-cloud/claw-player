import 'schema_validation_exception.dart';

String joinFieldPath(String prefix, String field) =>
    prefix.isEmpty ? field : '$prefix.$field';

Map<String, dynamic> asJsonMap(Object? value, String path) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw SchemaValidationException(path, 'must have String keys');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }
  throw SchemaValidationException(path, 'must be a JSON object');
}

String requireString(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
  bool nonEmpty = false,
}) {
  final path = joinFieldPath(prefix, key);
  final value = json[key];
  if (value == null) {
    throw SchemaValidationException(path, 'is required');
  }
  if (value is! String) {
    throw SchemaValidationException(path, 'must be a String');
  }
  if (nonEmpty && value.trim().isEmpty) {
    throw SchemaValidationException(path, 'must be a non-empty String');
  }
  return value;
}

String? optionalString(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
}) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw SchemaValidationException(
      joinFieldPath(prefix, key),
      'must be a String',
    );
  }
  return value;
}

double? optionalDouble(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
}) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! num || value.isNaN || value.isInfinite) {
    throw SchemaValidationException(
      joinFieldPath(prefix, key),
      'must be a finite num',
    );
  }
  return value.toDouble();
}

int requireInt(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
}) {
  final path = joinFieldPath(prefix, key);
  final value = json[key];
  if (value == null) {
    throw SchemaValidationException(path, 'is required');
  }
  if (value is! int) {
    throw SchemaValidationException(path, 'must be an int');
  }
  return value;
}

bool optionalBool(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
  bool defaultValue = false,
}) {
  final value = json[key];
  if (value == null) {
    return defaultValue;
  }
  if (value is! bool) {
    throw SchemaValidationException(
      joinFieldPath(prefix, key),
      'must be a bool',
    );
  }
  return value;
}

Map<String, String> optionalStringMap(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
}) {
  final value = json[key];
  if (value == null) {
    return const {};
  }
  final path = joinFieldPath(prefix, key);
  if (value is! Map) {
    throw SchemaValidationException(path, 'must be a Map<String, String>');
  }
  final result = <String, String>{};
  for (final entry in value.entries) {
    if (entry.key is! String || entry.value is! String) {
      throw SchemaValidationException(
        '$path.${entry.key}',
        'must have String key and String value',
      );
    }
    result[entry.key as String] = entry.value as String;
  }
  return Map<String, String>.unmodifiable(result);
}

List<String> optionalStringList(
  Map<String, dynamic> json,
  String key, {
  String prefix = '',
}) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  final path = joinFieldPath(prefix, key);
  if (value is! List) {
    throw SchemaValidationException(path, 'must be a List<String>');
  }
  final result = <String>[];
  for (var i = 0; i < value.length; i++) {
    final item = value[i];
    if (item is! String) {
      throw SchemaValidationException('$path[$i]', 'must be a String');
    }
    result.add(item);
  }
  return List<String>.unmodifiable(result);
}

List<T> parseModelList<T>(
  Map<String, dynamic> json,
  String key,
  T Function(Map<String, dynamic> item, String itemPrefix) parse, {
  String prefix = '',
  bool required = true,
}) {
  final path = joinFieldPath(prefix, key);
  final value = json[key];
  if (value == null) {
    if (required) {
      throw SchemaValidationException(path, 'is required');
    }
    return const [];
  }
  if (value is! List) {
    throw SchemaValidationException(path, 'must be a List');
  }
  final result = <T>[];
  for (var i = 0; i < value.length; i++) {
    final itemPrefix = '$path[$i]';
    final map = asJsonMap(value[i], itemPrefix);
    result.add(parse(map, itemPrefix));
  }
  return List<T>.unmodifiable(result);
}
