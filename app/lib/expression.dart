num evaluate(String source) => _Parser(source).parse();

class _Parser {
  _Parser(this.source);
  final String source;
  int i = 0;
  static final number = RegExp(r'(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?');

  Never fail(String message) => throw FormatException(message);

  bool take(String token) {
    if (!source.startsWith(token, i)) return false;
    i += token.length;
    return true;
  }

  num parse() {
    if (source.isEmpty) fail('Введите выражение');
    final value = sum();
    if (i != source.length) fail('Проверьте скобки и запись числа');
    if (!value.isFinite) fail('Слишком большое число');
    return value;
  }

  num sum() {
    var value = product(signed: true);
    while (true) {
      if (take('+')) {
        value += product();
      } else if (take('−')) {
        value -= product();
      } else {
        return value;
      }
    }
  }

  num product({bool signed = false}) {
    final negative = signed && take('−');
    var value = atom() * (negative ? -1 : 1);
    while (true) {
      if (take('*') || take('*')) {
        value *= atom();
      } else if (take('/') || take('/')) {
        final divisor = atom();
        if (divisor == 0) fail('Деление на ноль');
        value /= divisor;
      } else {
        return value;
      }
    }
  }

  num atom() {
    num value;
    if (take('(')) {
      value = sum();
      if (!take(')')) fail('Ожидается закрывающая скобка');
    } else {
      final match = number.matchAsPrefix(source, i);
      if (match == null) fail('Ожидается число или открывающая скобка');
      value = double.parse(match[0]!);
      i = match.end;
    }
    while (take('%')) {
      value /= 100;
    }
    return value;
  }
}
