import 'package:material_ui/material_ui.dart';
import 'package:moean/core/theme/colors.dart';
import 'package:moean/core/theme/text_styles.dart';
import 'package:moean/core/utils/constants/constants.dart';
import 'package:moean/core/utils/constants/primary/ministry_outlook_hint.dart';
import 'package:moean/core/utils/ministry_email.dart';
import 'package:moean/core/utils/constants/spacing.dart';

class VerifyEmailStepsWidget extends StatelessWidget {
  final String email;

  const VerifyEmailStepsWidget({super.key, required this.email});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ColorsManager.surfacePrimary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ColorsManager.verifyStepBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            appTranslation().get('verify_email_steps_title'),
            style: TextStylesManager.bold14.copyWith(
              color: ColorsManager.verifySuccessDark,
            ),
          ),
          verticalSpace10,
          Text(
            appTranslation().get('verify_email_step_1'),
            style: TextStylesManager.regular13.copyWith(
              color: ColorsManager.verifyStepText,
              height: 1.5,
            ),
          ),
          verticalSpace8,
          Text(
            appTranslation().get('verify_email_step_2'),
            style: TextStylesManager.regular13.copyWith(
              color: ColorsManager.verifyStepText,
              height: 1.5,
            ),
          ),
          verticalSpace8,
          Text(
            appTranslation().get('verify_email_step_3'),
            style: TextStylesManager.regular13.copyWith(
              color: ColorsManager.verifyStepText,
              height: 1.5,
            ),
          ),
          verticalSpace8,
          Text(
            appTranslation().get('verify_email_step_4'),
            style: TextStylesManager.regular13.copyWith(
              color: ColorsManager.verifyStepText,
              height: 1.5,
            ),
          ),
          if (isMinistryEmail(email)) verticalSpace8,
          MinistryOutlookHint(
            email: email,
            style: TextStylesManager.regular13.copyWith(
              color: ColorsManager.verifyStepText,
              height: 1.5,
            ),
            linkColor: ColorsManager.primaryColor,
          ),
        ],
      ),
    );
  }
}
