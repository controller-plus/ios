import XCTest

/// How much of a painter matrix one run covers (Kaan, 18 Dec 2026: "Optimize the tests - so its
/// faster"). By default a matrix test takes every value of each of its axes in turn instead of
/// painting the full cross product: every finish, every shape and every layout is still painted
/// and checked, each against a spread of the others. `FULL_MATRIX=1` (TEST_RUNNER_FULL_MATRIX=1
/// for xcodebuild) runs every combination, as the tests did before.
enum TestMatrix {
  static let full = ProcessInfo.processInfo.environment["FULL_MATRIX"] == "1"

  /// Pairs of `rows` and `columns`. A full run gives the cross product. Otherwise each row takes
  /// `each` different columns spread evenly over the list, starting at its own index (row i takes
  /// columns i, i + n/each, i + 2n/each, ... of n), so every column is taken by at least one row;
  /// `each` grows when there are too few rows for that.
  static func pairs<Row, Column>(_ rows: [Row], _ columns: [Column], each: Int) -> [(Row, Column)] {
    if full || rows.isEmpty || columns.isEmpty { return rows.flatMap { r in columns.map { (r, $0) } } }
    let n = columns.count, turns = min(n, max(each, (n + rows.count - 1) / rows.count))
    return rows.enumerated().flatMap { i, row in (0..<turns).map { k in (row, columns[(i + k * n / turns) % n]) } }
  }
}

/// Pictures written for a person to look at. Tests that only write pictures, and the pictures
/// other tests write alongside their checks, wait for `TEST_PICTURES=1`
/// (TEST_RUNNER_TEST_PICTURES=1 for xcodebuild); a normal run checks and moves on.
enum TestPictures {
  static let wanted = ProcessInfo.processInfo.environment["TEST_PICTURES"] == "1"
  static func required() throws { if !wanted { throw XCTSkip("Writes pictures only: set TEST_PICTURES=1") } }
}
