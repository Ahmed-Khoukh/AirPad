class KeyboardDiffResult {
  final int backspaces;
  final String? textToSend;
  final String? specialKey;
  final String nextBuffer;
  final bool resetController;

  const KeyboardDiffResult({
    this.backspaces = 0,
    this.textToSend,
    this.specialKey,
    required this.nextBuffer,
    this.resetController = false,
  });
}

/// Computes incremental IME edits against a zero-width-space sentinel buffer
/// so mobile soft keyboards can report backspaces, predictions, and non-BMP emojis accurately.
class KeyboardBufferDiff {
  static const String sentinel = '\u200B';

  static KeyboardDiffResult compute(String previousBuffer, String currentText) {
    if (currentText.isEmpty) {
      // Zero-width space was deleted via backspace on empty input
      return const KeyboardDiffResult(
        backspaces: 1,
        nextBuffer: sentinel,
        resetController: true,
      );
    }

    if (!currentText.startsWith(sentinel)) {
      // Fallback if the sentinel character was lost or replaced
      final oldContent = previousBuffer.startsWith(sentinel)
          ? previousBuffer.substring(1)
          : previousBuffer;
      return KeyboardDiffResult(
        backspaces: oldContent.runes.length,
        textToSend: currentText,
        nextBuffer: '$sentinel$currentText',
        resetController: true,
      );
    }

    int backspaces = 0;
    String? textToSend;
    String? specialKey;

    if (!currentText.startsWith(previousBuffer)) {
      // Autocorrect or word prediction replacement
      final oldWord = previousBuffer.startsWith(sentinel)
          ? previousBuffer.substring(1)
          : previousBuffer;
      backspaces = oldWord.runes.length;
      final newWord = currentText.substring(1);
      if (newWord.isNotEmpty) {
        textToSend = newWord;
      }
    } else if (currentText.length > previousBuffer.length) {
      final added = currentText.substring(previousBuffer.length);
      if (added == '\n') {
        specialKey = 'enter';
      } else if (added == ' ') {
        specialKey = 'space';
      } else {
        textToSend = added;
      }
    } else if (currentText.length < previousBuffer.length) {
      final deleted = previousBuffer.substring(currentText.length);
      backspaces = deleted.runes.length;
    }

    // Reset composing buffer on word boundaries to keep sync payloads small
    final shouldReset =
        currentText.endsWith(' ') || currentText.endsWith('\n');

    return KeyboardDiffResult(
      backspaces: backspaces,
      textToSend: textToSend,
      specialKey: specialKey,
      nextBuffer: shouldReset ? sentinel : currentText,
      resetController: shouldReset,
    );
  }
}
