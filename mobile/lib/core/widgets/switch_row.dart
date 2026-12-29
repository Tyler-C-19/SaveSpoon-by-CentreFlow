import 'package:flutter/material.dart';

// Words with a switch at the end. Only the switch answers a tap, so brushing
// the words while scrolling changes nothing; TalkBack still reads them as one.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.switchKey,
    required this.title,
    this.subtitle,
    this.leading,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        enabled: onChanged != null,
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: Switch(key: switchKey, value: value, onChanged: onChanged),
      ),
    );
  }
}
