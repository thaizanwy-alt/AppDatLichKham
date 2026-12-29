final _vietnameseLetters = {
  RegExp('[àáảãạăằắẳẵặâầấẩẫậ]'): 'a',
  RegExp('[èéẻẽẹêềếểễệ]'): 'e',
  RegExp('[ìíỉĩị]'): 'i',
  RegExp('[òóỏõọôồốổỗộơờớởỡợ]'): 'o',
  RegExp('[ùúủũụưừứửữự]'): 'u',
  RegExp('[ỳýỷỹỵ]'): 'y',
  RegExp('đ'): 'd',
};
final _combiningMarks = RegExp(r'[\u0300-\u036f]');
final _whitespace = RegExp(r'\s+');

String vietnameseSearchKey(String text) {
  var key = text.toLowerCase().replaceAll(_combiningMarks, '');
  for (final letter in _vietnameseLetters.entries) {
    key = key.replaceAll(letter.key, letter.value);
  }
  return key.trim().replaceAll(_whitespace, ' ');
}
