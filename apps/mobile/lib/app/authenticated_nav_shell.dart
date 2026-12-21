import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/tokens.dart';
import '../features/account/domain/account.dart';
import '../features/auth/presentation/session_controller.dart';

/// Persistent 5-tab bottom navigation shell for authenticated screens.
class AuthenticatedNavShell extends ConsumerWidget {
  const AuthenticatedNavShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider).snapshot?.account.primaryRoleLabel;
    final isCreator = role == ProfessionalRole.creator;

    final destinations = isCreator
        ? const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(
                Icons.home_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.home,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.search_rounded,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.search_rounded,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Discover Work',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.work_outline,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.work,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'My Work',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.inbox_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.inbox,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Inbox',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.person_outline,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.person,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Profile',
            ),
          ]
        : const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(
                Icons.home_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.home,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.person_search_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.person_search,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Discover',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.campaign_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.campaign,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Campaigns',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.inbox_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.inbox,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Inbox',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.business_outlined,
                color: AppColors.secondaryGray,
                size: 22,
              ),
              selectedIcon: Icon(
                Icons.business,
                color: AppColors.burgundy,
                size: 22,
              ),
              label: 'Workspace',
            ),
          ];

    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(child: navigationShell),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        height: 56,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: destinations,
      ),
    );
  }
}
