/// Splits whole minor units. A remainder of up to people-1 minor units
/// is distributed from the first participant, including the user.
List<int> equalBillShares(int total, int people) {
  if (total <= 0 || people < 2 || people > 20) {
    throw ArgumentError('Enter a positive bill and 2-20 people.');
  }
  final base = total ~/ people;
  final remainder = total % people;
  return List.generate(people, (i) => base + (i < remainder ? 1 : 0));
}

/// Custom shares are exact amounts; no silently rounded or missing money.
bool validCustomBillShares(int total, List<int?> shares) =>
    total > 0 &&
    shares.length >= 2 &&
    shares.length <= 20 &&
    shares.every((x) => x != null && x >= 0) &&
    shares.fold<int>(0, (sum, x) => sum + (x ?? 0)) == total;
