import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moean/core/utils/constants/constants.dart';
import 'package:moean/core/utils/ministry_email.dart';
import 'package:url_launcher/url_launcher.dart';

/// One line telling ministry-address users where the confirmation email is:
/// the ministry Outlook inbox. Renders nothing for any other address.
class MinistryOutlookHint extends StatefulWidget {
  final String? email;
  final TextStyle style;
  final Color linkColor;

  const MinistryOutlookHint({
    super.key,
    required this.email,
    required this.style,
    required this.linkColor,
  });

  @override
  State<MinistryOutlookHint> createState() => _MinistryOutlookHintState();
}

class _MinistryOutlookHintState extends State<MinistryOutlookHint> {
  static const String _host = 'outlook.office.com';
  late final TapGestureRecognizer _tap = TapGestureRecognizer()
    ..onTap = () => launchUrl(
          Uri.https(_host),
          mode: LaunchMode.externalApplication,
        );

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isMinistryEmail(widget.email)) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          TextSpan(text: appTranslation().get('ministry_outlook_hint_before')),
          TextSpan(
            text: _host,
            recognizer: _tap,
            style: TextStyle(
              color: widget.linkColor,
              decoration: TextDecoration.underline,
              decorationColor: widget.linkColor,
            ),
          ),
          TextSpan(text: appTranslation().get('ministry_outlook_hint_after')),
        ],
      ),
    );
  }
}
