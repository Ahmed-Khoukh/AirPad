import 'package:air_pad/utils/keyboard_buffer_diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sentinel = KeyboardBufferDiff.sentinel;

  group('KeyboardBufferDiff.compute', () {
    test('sends single backspace and resets when sentinel is deleted', () {
      final result = KeyboardBufferDiff.compute(sentinel, '');
      expect(result.backspaces, 1);
      expect(result.textToSend, isNull);
      expect(result.specialKey, isNull);
      expect(result.nextBuffer, sentinel);
      expect(result.resetController, isTrue);
    });

    test('sends incremental typed characters without resetting buffer', () {
      final result = KeyboardBufferDiff.compute('${sentinel}he', '${sentinel}hel');
      expect(result.backspaces, 0);
      expect(result.textToSend, 'l');
      expect(result.specialKey, isNull);
      expect(result.nextBuffer, '${sentinel}hel');
      expect(result.resetController, isFalse);
    });

    test('sends space key and resets composing buffer on word boundary', () {
      final result = KeyboardBufferDiff.compute('${sentinel}hi', '${sentinel}hi ');
      expect(result.backspaces, 0);
      expect(result.specialKey, 'space');
      expect(result.textToSend, isNull);
      expect(result.nextBuffer, sentinel);
      expect(result.resetController, isTrue);
    });

    test('sends enter key and resets composing buffer on newline', () {
      final result = KeyboardBufferDiff.compute('${sentinel}hi', '${sentinel}hi\n');
      expect(result.backspaces, 0);
      expect(result.specialKey, 'enter');
      expect(result.textToSend, isNull);
      expect(result.nextBuffer, sentinel);
      expect(result.resetController, isTrue);
    });

    test('handles autocorrect replacement with accurate rune backspaces', () {
      final result =
          KeyboardBufferDiff.compute('${sentinel}teh', '${sentinel}the ');
      expect(result.backspaces, 3);
      expect(result.textToSend, 'the ');
      expect(result.nextBuffer, sentinel);
      expect(result.resetController, isTrue);
    });

    test('sends 1 backspace when deleting a non-BMP emoji (2 UTF-16 units)', () {
      final result = KeyboardBufferDiff.compute('$sentinel😀', sentinel);
      expect(result.backspaces, 1);
      expect(result.textToSend, isNull);
      expect(result.nextBuffer, sentinel);
      expect(result.resetController, isFalse);
    });

    test('recovers cleanly when sentinel is missing or overwritten', () {
      final result = KeyboardBufferDiff.compute('${sentinel}ab', 'xyz');
      expect(result.backspaces, 2);
      expect(result.textToSend, 'xyz');
      expect(result.nextBuffer, '${sentinel}xyz');
      expect(result.resetController, isTrue);
    });
  });
}
