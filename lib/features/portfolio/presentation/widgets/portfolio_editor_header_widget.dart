import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:moean/core/theme/colors.dart';
import 'package:moean/core/theme/text_styles.dart';
import 'package:moean/core/utils/constants/constants.dart';
import 'package:moean/core/utils/constants/routes.dart';
import 'package:moean/core/utils/constants/spacing.dart';
import 'package:moean/features/portfolio/presentation/cubit/portfolio_editor_cubit.dart';
import 'package:moean/features/portfolio/presentation/widgets/portfolio_completion_ring_widget.dart';
import 'package:moean/core/utils/constants/primary/primary_confirm_dialog.dart';
import 'package:moean/features/portfolio/presentation/widgets/portfolio_header_action_widget.dart';
import 'package:moean/core/utils/constants/primary/primary_input_dialog.dart';
import 'package:moean/features/portfolio/presentation/widgets/portfolio_missing_chips_widget.dart';

class PortfolioEditorHeaderWidget extends StatelessWidget {
  final ValueChanged<String> onMissingTap;
  final VoidCallback onShareTap;

  const PortfolioEditorHeaderWidget({super.key, required this.onMissingTap, required this.onShareTap});

  Future<void> _rename(BuildContext context, String current) async {
    final cubit = PortfolioEditorCubit.get(context);
    final values = await PrimaryInputDialog.show(
      context,
      titleKey: 'portfolio_rename',
      fields: [PrimaryInputField(hintKey: 'portfolio_title_hint', initialValue: current)],
    );
    if (values != null) cubit.rename(values.first);
  }

  /// Evidence and documents may change there, so the editor reloads after.
  Future<void> _openPerformance(BuildContext context, int portfolioId) async {
    final cubit = PortfolioEditorCubit.get(context);
    await Navigator.pushNamed(context, Routes.portfolioPerformance, arguments: portfolioId);
    cubit.refresh();
  }

  Future<void> _delete(BuildContext context) async {
    final cubit = PortfolioEditorCubit.get(context);
    final confirmed = await showPrimaryConfirmDialog(
      context,
      titleKey: 'portfolio_delete',
      messageKey: 'portfolio_delete_confirm',
    );
    if (confirmed) cubit.deletePortfolio();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PortfolioEditorCubit, PortfolioEditorState>(
      buildWhen: (previous, current) =>
          previous.portfolio != current.portfolio || previous.isExporting != current.isExporting,
      builder: (context, state) {
        final portfolio = state.portfolio!;
        final completion = portfolio.completion;
        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: ColorsManager.surfacePrimary,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: ColorsManager.borderLightGray),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PortfolioCompletionRingWidget(percent: completion.percent, size: 72),
                  horizontalSpace16,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: () => _rename(context, portfolio.title),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  portfolio.title,
                                  style: TextStylesManager.bold18.copyWith(color: ColorsManager.mainText),
                                ),
                              ),
                              horizontalSpace6,
                              Icon(Icons.edit_outlined, size: 16, color: ColorsManager.secondaryText),
                            ],
                          ),
                        ),
                        verticalSpace4,
                        Text(
                          completion.missing.isEmpty
                              ? appTranslation().get('portfolio_complete')
                              : appTranslation()
                                  .get('portfolio_add_evidence_to')
                                  .replaceAll('{n}', '${completion.missing.length}'),
                          style: TextStylesManager.regular13.copyWith(color: ColorsManager.secondaryText),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (completion.missing.isNotEmpty) ...[
                verticalSpace14,
                PortfolioMissingChipsWidget(missing: completion.missing, onTap: onMissingTap),
              ],
              verticalSpace16,
              Row(
                children: [
                  PortfolioHeaderActionWidget(
                    icon: Icons.picture_as_pdf_outlined,
                    label: appTranslation().get('portfolio_pdf'),
                    isLoading: state.isExporting,
                    onTap: PortfolioEditorCubit.get(context).exportPdf,
                  ),
                  horizontalSpace8,
                  PortfolioHeaderActionWidget(
                    icon: Icons.insights_outlined,
                    label: appTranslation().get('performance_title'),
                    onTap: () => _openPerformance(context, portfolio.id),
                  ),
                  horizontalSpace8,
                  PortfolioHeaderActionWidget(
                    icon: Icons.share_outlined,
                    label: appTranslation().get('portfolio_share'),
                    onTap: onShareTap,
                  ),
                  horizontalSpace8,
                  PortfolioHeaderActionWidget(
                    icon: Icons.delete_outline_rounded,
                    label: appTranslation().get('portfolio_delete'),
                    color: ColorsManager.errorColor,
                    onTap: () => _delete(context),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
