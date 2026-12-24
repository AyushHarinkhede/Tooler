enum DiffKind { unchanged, added, removed }

class DiffLine {
  final DiffKind kind;
  final String text;
  final int? leftLineNo;
  final int? rightLineNo;

  const DiffLine({
    required this.kind,
    required this.text,
    this.leftLineNo,
    this.rightLineNo,
  });
}

class TextDiffResult {
  final List<DiffLine> lines;
  final int addedCount;
  final int removedCount;
  final int unchangedCount;

  const TextDiffResult({
    required this.lines,
    required this.addedCount,
    required this.removedCount,
    required this.unchangedCount,
  });
}

class DedupeResult {
  final String output;
  final int inputLines;
  final int outputLines;
  final int duplicatesRemoved;
  final int blanksRemoved;

  const DedupeResult({
    required this.output,
    required this.inputLines,
    required this.outputLines,
    required this.duplicatesRemoved,
    required this.blanksRemoved,
  });
}

/// Pure-Dart line-level diff and deduplication utilities for Tasks & Notes.
abstract final class TextDiffUtils {
  static List<String> _splitLines(String text) {
    if (text.isEmpty) return const [];
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  }

  /// Computes an LCS-based line diff between [original] and [modified].
  static TextDiffResult diffLines(
    String original,
    String modified, {
    bool ignoreCase = false,
    bool trimLines = false,
  }) {
    final left = _splitLines(original);
    final right = _splitLines(modified);

    String norm(String s) {
      var v = trimLines ? s.trim() : s;
      if (ignoreCase) v = v.toLowerCase();
      return v;
    }

    final n = left.length;
    final m = right.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (int i = n - 1; i >= 0; i--) {
      final ln = norm(left[i]);
      for (int j = m - 1; j >= 0; j--) {
        if (ln == norm(right[j])) {
          dp[i][j] = 1 + dp[i + 1][j + 1];
        } else {
          dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
        }
      }
    }

    final out = <DiffLine>[];
    int i = 0, j = 0;
    int added = 0, removed = 0, unchanged = 0;
    while (i < n && j < m) {
      if (norm(left[i]) == norm(right[j])) {
        out.add(
          DiffLine(
            kind: DiffKind.unchanged,
            text: right[j],
            leftLineNo: i + 1,
            rightLineNo: j + 1,
          ),
        );
        unchanged++;
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        out.add(DiffLine(kind: DiffKind.removed, text: left[i], leftLineNo: i + 1));
        removed++;
        i++;
      } else {
        out.add(DiffLine(kind: DiffKind.added, text: right[j], rightLineNo: j + 1));
        added++;
        j++;
      }
    }
    while (i < n) {
      out.add(DiffLine(kind: DiffKind.removed, text: left[i], leftLineNo: i + 1));
      removed++;
      i++;
    }
    while (j < m) {
      out.add(DiffLine(kind: DiffKind.added, text: right[j], rightLineNo: j + 1));
      added++;
      j++;
    }

    return TextDiffResult(
      lines: out,
      addedCount: added,
      removedCount: removed,
      unchangedCount: unchanged,
    );
  }

  /// Removes duplicate lines (and optionally trims/sorts/drops blank lines).
  static DedupeResult deduplicateLines(
    String input, {
    bool trimWhitespace = true,
    bool ignoreCase = false,
    bool removeEmpty = false,
    bool sortOutput = false,
  }) {
    final rawLines = _splitLines(input);
    final seen = <String>{};
    final kept = <String>[];
    int duplicates = 0;
    int blanks = 0;

    for (final raw in rawLines) {
      final candidate = trimWhitespace ? raw.trim() : raw;
      if (removeEmpty && candidate.trim().isEmpty) {
        blanks++;
        continue;
      }
      final key = ignoreCase ? candidate.toLowerCase() : candidate;
      if (seen.add(key)) {
        kept.add(candidate);
      } else {
        duplicates++;
      }
    }

    if (sortOutput) {
      kept.sort((a, b) => ignoreCase
          ? a.toLowerCase().compareTo(b.toLowerCase())
          : a.compareTo(b));
    }

    return DedupeResult(
      output: kept.join('\n'),
      inputLines: rawLines.length,
      outputLines: kept.length,
      duplicatesRemoved: duplicates,
      blanksRemoved: blanks,
    );
  }
}
