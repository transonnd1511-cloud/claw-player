class SchemaValidationException implements Exception {
  const SchemaValidationException(this.field, this.message);

  final String field;
  final String message;

  @override
  String toString() => 'SchemaValidationException($field): $message';
}
