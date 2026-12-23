import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/tokens.dart';
import '../features/account/domain/account.dart';
import '../features/auth/presentation/session_controller.dart';

/// Persistent 5-tab bottom navigation shell for authenticated screens.
class AuthenticatedNavShell extends ConsumerStatefulWidget {
  const AuthenticatedNavShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AuthenticatedNavShell> createState() =>
      _AuthenticatedNavShellState();
}

class _AuthenticatedNavShellState extends ConsumerState<AuthenticatedNavShell> {
  final Set<int> _visitedBranches = {0};
  String? _lastAccountId;
  ProfessionalRole? _lastRole;

  String _defaultLocation(ProfessionalRole? role, int index) {
    if (role == ProfessionalRole.creator) {
      return switch (index) {
        0 => '/home/creator',
        1 => '/opportunities',
        2 => '/applications',
        3 => '/creator/contact-requests',
        _ => '/profile',
      };
    }
    final home = switch (role) {
      ProfessionalRole.agency => '/home/agency',
      ProfessionalRole.talentManager => '/home/talent_manager',
      ProfessionalRole.admin => '/home/admin',
      _ => '/home/brand_marketer',
    };
    return switch (index) {
      0 => home,
      1 => '/discover',
      2 => '/campaigns',
      3 => '/outreach',
      _ => '/profile',
    };
  }

  void _onTap(ProfessionalRole? role, int index) {
    final isReselect = index == widget.navigationShell.currentIndex;
    final isFirstVisit = _visitedBranches.add(index);
    if (isFirstVisit || isReselect) {
      context.go(_defaultLocation(role, index));
    } else {
      widget.navigationShell.goBranch(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(sessionProvider).snapshot?.account;
    final accountId = account?.id;
    final role = account?.primaryRoleLabel;
    if (accountId != _lastAccountId || role != _lastRole) {
      _lastAccountId = accountId;
      _lastRole = role;
      _visitedBranches
        ..clear()
        ..add(0);
    }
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
      body: SafeArea(child: widget.navigationShell),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (index) => _onTap(role, index),
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: destinations,
      ),
    );
  }
}
