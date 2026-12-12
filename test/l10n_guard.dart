/// Strips ICU syntax so the Arabic guard tests can inspect the words a user
/// actually sees. Plural headers (`{n, plural,`), branch selectors (`=0{`,
/// `one{`, `few{` ...) and plain placeholders (`{n}`) are syntax, not copy;
/// the branch text stays and is still checked for Latin letters and digits.
String userVisibleText(String raw) => raw
    .replaceAll(RegExp(r'\{\s*\w+\s*,\s*(plural|select|selectordinal)\s*,'), '')
    .replaceAll(RegExp(r'(=\d+|zero|one|two|few|many|other)\s*\{'), '')
    .replaceAll(RegExp(r'\{[^{},]*\}'), '')
    .replaceAll('{', '')
    .replaceAll('}', '');
