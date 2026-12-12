/// Text helpers for searching Vietnamese without typing accents.
library;

const _from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

/// Lower case without Vietnamese accents: "Đà Lạt" → "da lat".
String foldVietnamese(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final char in lower.split('')) {
    final i = _from.indexOf(char);
    out.write(i < 0 ? char : _to[i]);
  }
  return out.toString();
}
