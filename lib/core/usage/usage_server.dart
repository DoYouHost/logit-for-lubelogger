/// The server's version as it is sent: the numbers of the release and nothing
/// else (`1.7.4`).
///
/// Built from the leading numbers, never from the string the server reported.
/// That string is input: a server somebody built or renamed may put anything in
/// it, and a suffix says nothing the numbers do not. What does not start with
/// numbers is not sent.
String? usageServerVersion(String? reported) {
  if (reported == null) return null;
  final match = RegExp(
    r'^v?(\d{1,5})\.(\d{1,5})(?:\.(\d{1,5}))?',
  ).firstMatch(reported.trim());
  if (match == null) return null;
  return [
    match.group(1),
    match.group(2),
    if (match.group(3) != null) match.group(3),
  ].join('.');
}
