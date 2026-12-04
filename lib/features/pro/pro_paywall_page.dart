import 'package:bcc_chat/core/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../app/di.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_feedback.dart';
import '../../core/widgets/gradient_button.dart';
import '../auth/presentation/bloc/session/session_bloc.dart';
import '../users/domain/entities/user_entity.dart';
import 'pro_store.dart';

/// Opens the BCC Chat PRO screen. Returns true if the account is PRO afterwards.
Future<bool> showProPaywall(BuildContext context, {String? reason}) async {
  final r = await Navigator.of(
    context,
    rootNavigator: true,
  ).push<bool>(MaterialPageRoute(builder: (_) => ProPaywallPage(reason: reason)));
  return r ?? false;
}

class ProPaywallPage extends StatefulWidget {
  const ProPaywallPage({super.key, this.reason});

  /// Why the screen opened (e.g. "You've used your 3 free groups").
  final String? reason;

  @override
  State<ProPaywallPage> createState() => _ProPaywallPageState();
}

class _ProPaywallPageState extends State<ProPaywallPage> {
  final _store = sl<ProStore>();
  String? _shownError;

  @override
  void initState() {
    super.initState();
    _store.init();
    _store.addListener(_onStore);
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    super.dispose();
  }

  void _onStore() {
    final err = _store.error;
    if (err != null && err != _shownError && mounted) AppFeedback.error(context, err);
    _shownError = err;
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SessionBloc, SessionState>(
      listenWhen: (p, c) => c is SessionAuthenticated && c.user.isPro && !(p is SessionAuthenticated && p.user.isPro),
      listener: (context, _) {
        AppFeedback.info(context, tr('Welcome to BCC Chat PRO!'));
        Navigator.of(context).pop(true);
      },
      builder: (context, session) {
        if (session is! SessionAuthenticated) return const Scaffold();
        final me = session.user;
        final secondary = TextStyle(color: context.palette.textSecondary, height: 1.4);
        return Scaffold(
          appBar: AppBar(title: const Text('BCC Chat PRO')),
          body: ListenableBuilder(
            listenable: _store,
            builder:
                (context, _) => ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.brandGradient),
                        child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 44),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'BCC Chat PRO',
                      textAlign: TextAlign.center,
                      style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (widget.reason != null) ...[
                      const SizedBox(height: 8),
                      Text(widget.reason!, textAlign: TextAlign.center, style: secondary),
                    ],
                    const SizedBox(height: 24),
                    _Feature(Icons.groups_rounded, tr('Create unlimited groups')),
                    _Feature(Icons.person_add_alt_1_rounded, tr('No member limit in your groups')),
                    _Feature(Icons.all_inclusive_rounded, tr('Pay once — no monthly or yearly subscription')),
                    _Feature(Icons.phonelink_rounded, tr('Linked to your account — restore it on any new phone')),
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Free accounts: 3 groups for the life of the account (deleting a group doesn\'t give one back), up to 5 people per group including you. Chats, calls and everything else stay free.',
                      ),
                      style: secondary.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 28),
                    if (me.isPro)
                      Center(
                        child: Text(
                          tr('You have BCC Chat PRO'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                      )
                    else if (!_store.supported)
                      Text(
                        tr('Buy PRO from the BCC Chat app on your phone — it then works here too.'),
                        textAlign: TextAlign.center,
                        style: secondary,
                      )
                    else ...[
                      GradientButton(
                        label: tr('Get PRO — {0} once', [_store.price]),
                        icon: Icons.workspace_premium_rounded,
                        isLoading: _store.busy,
                        onPressed: () => _store.buy(me.id),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _store.busy ? null : () => _store.restore(me.id),
                        child: Text(tr('Restore purchase')),
                      ),
                    ],
                  ],
                ),
          ),
        );
      },
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Icon(icon, color: AppColors.primary),
        const SizedBox(width: 14),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600))),
      ],
    ),
  );
}

/// Before "New group": free accounts get 3 groups for the life of the account.
Future<bool> ensureCanCreateGroup(BuildContext context) async {
  final s = context.read<SessionBloc>().state;
  if (s is! SessionAuthenticated) return false;
  if (s.user.canCreateGroup) return true;
  return showProPaywall(
    context,
    reason: tr('You\'ve used your {0} free groups. Get PRO to create unlimited groups.', [UserEntity.freeGroupLimit]),
  );
}

/// Before adding people: a group whose owner isn't PRO holds at most 5 people
/// (members + pending invitations, owner included). [ownerIsPro] null = me.
Future<bool> ensureGroupRoom(BuildContext context, {required int total, bool? ownerIsPro}) async {
  final s = context.read<SessionBloc>().state;
  if (s is! SessionAuthenticated) return false;
  if (total <= UserEntity.freeGroupMembers || (ownerIsPro ?? s.user.isPro)) return true;
  if (ownerIsPro != null) {
    // Someone else owns the group: only they can upgrade it.
    AppFeedback.error(
      context,
      tr('Free groups can have up to {0} people. The group owner needs PRO to add more.', [UserEntity.freeGroupMembers]),
    );
    return false;
  }
  return showProPaywall(
    context,
    reason: tr('Free groups can have up to {0} people including you. Get PRO for groups with no member limit.', [
      UserEntity.freeGroupMembers,
    ]),
  );
}
