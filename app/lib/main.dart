import 'package:flutter/material.dart';
import 'expression.dart';

void main() =>
    runApp(const MaterialApp(restorationScopeId: 'app', home: Calculator()));

String display(num value) => value
    .toString()
    .replaceFirst(RegExp(r'\.0$'), '')
    .replaceFirst(RegExp(r'^-'), '−');

class Calculator extends StatefulWidget {
  const Calculator({super.key});
  @override
  State<Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<Calculator> with RestorationMixin {
  final input = RestorableString('');
  final result = RestorableString('');
  final error = RestorableString('');
  final memory = RestorableDouble(0);
  final history = RestorableString('');
  static final leadingZero = RegExp(r'(^|[+−*/(])0+$');
  static final trailingOperator = RegExp(r'[+−*/]$');
  static final decimalTail = RegExp(r'\.\d*(?:[eE][+-]?\d+)?%*$');
  static final digit = RegExp(r'^\d$');
  final tail = RegExp(
      r'\(−(\d*\.?\d+(?:[eE][+-]?\d+)?%*)\)$|(\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?%*$');

  @override
  String get restorationId => 'calculator';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(input, 'input');
    registerForRestoration(result, 'result');
    registerForRestoration(error, 'error');
    registerForRestoration(memory, 'memory');
    registerForRestoration(history, 'history');
  }

  @override
  void dispose() {
    for (final field in [input, result, error, memory, history]) {
      field.dispose();
    }
    super.dispose();
  }

  List<String> get entries =>
      history.value.isEmpty ? [] : history.value.split('\n');

  void press(String key) {
    final text = input.value;
    if (trailingOperator.hasMatch(key) && trailingOperator.hasMatch(text)) {
      return;
    }
    if (key == '.' && decimalTail.hasMatch(text)) return;
    setState(() {
      error.value = '';
      try {
        switch (key) {
          case '=':
            result.value = display(evaluate(text));
            history.value =
                ['$text = ${result.value}', ...entries].take(10).join('\n');
          case 'C':
            input.value = result.value = '';
          case 'del':
            if (text.isNotEmpty)
              input.value = text.substring(0, text.length - 1);
          case '±':
            final match = tail.firstMatch(text);
            if (match == null)
              throw const FormatException('Введите число для смены знака');
            input.value =
                text.substring(0, match.start) + (match[1] ?? '(−${match[0]})');
          case 'M+' || 'M−':
            final next = memory.value + evaluate(text) * (key == 'M+' ? 1 : -1);
            if (!next.isFinite)
              throw const FormatException('Переполнение памяти');
            memory.value = next.toDouble();
          case 'MC':
            memory.value = 0;
          case 'MR':
            input.value = memory.value < 0
                ? '(${display(memory.value)})'
                : display(memory.value);
          default:
            input.value = digit.hasMatch(key)
                ? text.replaceFirstMapped(leadingZero, (match) => match[1]!) +
                    key
                : text + key;
        }
      } on FormatException catch (problem) {
        error.value = problem.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final expression = Text(input.value.isEmpty ? '0' : input.value,
        style: landscape
            ? Theme.of(context).textTheme.titleLarge
            : Theme.of(context).textTheme.headlineMedium);
    const rows = [
      'MC MR M+ M−',
      'C ( ) del',
      '7 8 9 /',
      '4 5 6 *',
      '1 2 3 −',
      '± 0 . +',
      '% =',
    ];
    final compactButton = OutlinedButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    Widget keyRow(String row) => Row(
          crossAxisAlignment: landscape
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          children: [
            for (final key in row.split(' '))
              Expanded(
                child: OutlinedButton(
                  style: landscape ? compactButton : null,
                  onPressed: () => press(key),
                  child: Text(key),
                ),
              ),
          ],
        );

    final displayItems = [
      if (landscape)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: expression,
        )
      else
        expression,
      Text(error.value.isNotEmpty
          ? error.value
          : 'Последний результат: ${result.value}'),
      Text('Память: ${display(memory.value)}'),
    ];
    final historyItems = [
      const Text('История'),
      for (final entry in entries)
        ListTile(
            title: Text(entry),
            onTap: () => setState(() {
                  input.value = entry.split(' = ').first;
                  error.value = '';
                })),
    ];

    Widget panel(List<Widget> children) => ListView(
          padding: EdgeInsets.all(landscape ? 8 : 12),
          children: children,
        );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: landscape ? 40 : kToolbarHeight,
        title: const Text('Калькулятор'),
      ),
      body: SafeArea(
        child: landscape
            ? Row(children: [
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...displayItems,
                        for (final row in rows) Expanded(child: keyRow(row)),
                      ],
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: panel(historyItems)),
              ])
            : panel([...displayItems, ...rows.map(keyRow), ...historyItems]),
      ),
    );
  }
}
