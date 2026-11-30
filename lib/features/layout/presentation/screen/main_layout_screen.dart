import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:curved_navigation_bar/curved_navigation_bar.dart';
import 'package:moean/core/di/injections.dart';
import 'package:moean/core/theme/colors.dart';
import 'package:moean/core/utils/constants/routes.dart';
import 'package:moean/features/layout/presentation/cubit/layout_cubit.dart';
import 'package:moean/features/layout/presentation/cubit/layout_state.dart';
import 'package:moean/features/payment/presentation/cubit/subscription_cubit.dart';
import 'package:moean/features/payment/presentation/cubit/subscription_state.dart';
import 'package:moean/features/payment/presentation/widgets/trial_banner_widget.dart';
import 'package:moean/features/profile/presentation/cubit/profile_cubit.dart';
import 'package:moean/features/profile/presentation/cubit/profile_state.dart';
import 'package:moean/features/verify_email/presentation/widgets/email_verification_banner.dart';

class MainLayoutScreen extends StatelessWidget {
  const MainLayoutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => LayoutCubit(),
      child: BlocBuilder<LayoutCubit, LayoutState>(
        builder: (context, state) {
          var cubit = LayoutCubit.get(context);

          // Get the bottom system inset (navigation bar / gesture bar height)
          final double bottomPadding =
              MediaQuery.of(context).padding.bottom;

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
            ),
            child: Scaffold(
              // Allow the body to extend behind the bottom nav bar
              extendBody: true,
              // «مساعد حضّر», on the home tab only. It belongs to this
              // Scaffold, not HomeScreen's: here Flutter places it above the
              // curved nav bar, which otherwise draws over it.
              floatingActionButton: cubit.currentIndex == 1
                  ? FloatingActionButton(
                      heroTag: 'support-chat',
                      backgroundColor: ColorsManager.primaryColor,
                      foregroundColor: ColorsManager.white,
                      tooltip: 'مساعد حضّر',
                      onPressed: () => Navigator.pushNamed(context, Routes.supportChat),
                      child: const Icon(Icons.support_agent_rounded),
                    )
                  : null,
              // Bottom left, as on the site.
              floatingActionButtonLocation: Directionality.of(context) == TextDirection.rtl
                  ? FloatingActionButtonLocation.endFloat
                  : FloatingActionButtonLocation.startFloat,
              body: BlocBuilder<SubscriptionCubit, SubscriptionState>(
                bloc: sl<SubscriptionCubit>(),
                builder: (context, subState) {
                  final bool showBanner =
                      TrialBannerWidget.isBannerVisible(subState);
                  return Column(
                    children: [
                      BlocBuilder<ProfileCubit, ProfileState>(
                        bloc: sl<ProfileCubit>(),
                        builder: (context, profState) {
                          final user = sl<ProfileCubit>().profileModel?.user;
                          if (user == null || user.isEmailVerified) {
                            return const SizedBox.shrink();
                          }
                          return EmailVerificationBanner(
                            isEmailVerified: user.isEmailVerified,
                            email: user.email,
                          );
                        },
                      ),
                      const TrialBannerWidget(),
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: showBanner,
                          child: IndexedStack(
                            index: cubit.currentIndex,
                            children: cubit.screens,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              bottomNavigationBar: Padding(
                // Push the nav bar above the system navigation area
                padding: EdgeInsets.only(bottom: bottomPadding),
                child: CurvedNavigationBar(
                  key: cubit.bottomNavigationKey,
                  index: cubit.currentIndex,
                  height: 60.0,
                  items: <Widget>[
                    Icon(Icons.person, size: 30, color: ColorsManager.white),
                    Icon(Icons.home, size: 30, color: ColorsManager.white),
                    Icon(Icons.settings, size: 30, color: ColorsManager.white),
                  ],
                  color: ColorsManager.primaryColor,
                  buttonBackgroundColor: ColorsManager.primaryColor,
                  backgroundColor: Colors.transparent,
                  animationCurve: Curves.easeInOut,
                  animationDuration: const Duration(milliseconds: 300),
                  onTap: (index) {
                    cubit.changeBottomNav(index, context);
                  },
                  letIndexChange: (index) => true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
