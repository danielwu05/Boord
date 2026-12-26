/// The Today page greeting for the local time [now].
String greeting(DateTime now, String name) {
  final hour = now.toLocal().hour;
  final hello = hour >= 5 && hour < 12
      ? 'Good morning'
      : hour >= 12 && hour < 18
      ? 'Good afternoon'
      : 'Good evening';
  final who = name.trim();
  return who.isEmpty ? hello : '$hello, $who';
}
