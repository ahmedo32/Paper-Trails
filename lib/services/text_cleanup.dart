/// Tidies on-device OCR output while keeping line breaks and punctuation intact.
String cleanOcrText(String text) {
  const fixes = {
    r'\btl1e\b': 'the',
    r'\bancl\b': 'and',
    r'\bwlth\b': 'with',
    r'(?<=[a-z])0(?=[a-z])': 'o',
    r'(?<=[a-z])1(?=[a-z])': 'l',
    r'(?<=[a-z])5(?=[a-z])': 's',
  };
  var result = text;
  for (final fix in fixes.entries) {
    result = result.replaceAll(RegExp(fix.key), fix.value);
  }
  return result
      .split('\n')
      .map((line) => line
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .replaceAllMapped(
              RegExp(r' ([,.!?;:])(?=\s|$)'), (m) => m.group(1)!)
          .trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
