import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/charger.dart';
import '../../state/app_state.dart';
import '../widgets/charger_tile.dart';
import '../widgets/common.dart';
import 'add_charger_screen.dart';

/// Owner tools: sign in, review user submissions, manage published chargers.
class OwnerScreen extends StatefulWidget {
  const OwnerScreen({super.key, required this.onShowOnMap});

  final ValueChanged<Charger> onShowOnMap;

  static Future<void> open(BuildContext context, {required ValueChanged<Charger> onShowOnMap}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => OwnerScreen(onShowOnMap: onShowOnMap)));

  @override
  State<OwnerScreen> createState() => _OwnerScreenState();
}

class _OwnerScreenState extends State<OwnerScreen> {
  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    if (s.ownerMode) s.refreshCommunity();
  }

  @override
  Widget build(BuildContext context) {
    final owner = context.select((AppState s) => s.ownerMode);
    return Scaffold(
      backgroundColor: VoltColors.bg,
      appBar: AppBar(
        title: Text('Owner tools', style: VoltText.display(20, weight: FontWeight.w600)),
        actions: [
          if (owner)
            TextButton(
              onPressed: () => context.read<AppState>().ownerSignOut(),
              child: Text('Sign out', style: VoltText.body(14, weight: FontWeight.w600, color: VoltColors.text2)),
            ),
        ],
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: owner ? _Dashboard(onShowOnMap: widget.onShowOnMap) : const _SignIn(),
      ),
    );
  }
}

class _SignIn extends StatefulWidget {
  const _SignIn();

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final s = context.read<AppState>();
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await s.ownerSignIn(_id.text.trim(), _secret.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      HapticFeedback.mediumImpact();
    } else {
      setState(() => _error = s.community.isShared
          ? 'Wrong email or password.'
          : s.community.ownerNeedsSetup
              ? 'Choose a PIN of at least 4 digits.'
              : 'Wrong PIN.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final shared = s.community.isShared;
    final setup = s.community.ownerNeedsSetup;
    InputDecoration deco(String hint) => InputDecoration(
          hintText: hint,
          hintStyle: VoltText.body(15, color: VoltColors.text3),
          filled: true,
          fillColor: VoltColors.surface2,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        );
    return ListView(padding: const EdgeInsets.all(20), children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: VoltColors.volt.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
          child: const Icon(Icons.admin_panel_settings_rounded, color: VoltColors.volt, size: 32),
        ),
      ),
      const SizedBox(height: 16),
      Text(setup ? 'Set up owner access' : 'Owner sign in', style: VoltText.display(24, weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text(
        shared
            ? 'Sign in with the owner account to review submissions and publish chargers for everyone.'
            : setup
                ? 'Choose a PIN to protect owner tools on this phone.'
                : 'Enter your owner PIN.',
        style: VoltText.body(14, color: VoltColors.text2, weight: FontWeight.w400),
      ),
      const SizedBox(height: 20),
      if (shared) ...[
        TextField(controller: _id, keyboardType: TextInputType.emailAddress, style: VoltText.body(15), decoration: deco('Owner email')),
        const SizedBox(height: 12),
      ],
      TextField(
        controller: _secret,
        obscureText: true,
        keyboardType: shared ? TextInputType.visiblePassword : TextInputType.number,
        style: VoltText.body(15),
        decoration: deco(shared ? 'Password' : (setup ? 'New PIN' : 'PIN')),
        onSubmitted: (_) => _go(),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: VoltText.body(13, color: VoltColors.red)),
      ],
      const SizedBox(height: 20),
      PrimaryButton(label: setup ? 'Save PIN & continue' : 'Sign in', loading: _busy, onTap: _go),
    ]);
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({required this.onShowOnMap});

  final ValueChanged<Charger> onShowOnMap;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  int _tab = 0;

  Future<void> _confirmRemove(Charger c) async {
    final s = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VoltColors.surface,
        title: Text('Remove charger?', style: VoltText.display(20, weight: FontWeight.w600)),
        content: Text('"${c.name}" will disappear from the map for everyone.', style: VoltText.body(14, color: VoltColors.text2)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Remove', style: VoltText.body(14, weight: FontWeight.w700, color: VoltColors.red))),
        ],
      ),
    );
    if (ok == true) await s.removePublished(c);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final pending = s.community.isShared
        ? s.pendingReview
        : s.mySubmissions.where((x) => x.status == SubmissionStatus.pending).toList();
    final published = s.communityApproved;
    return Column(children: [
      if (!s.community.isShared)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: VoltColors.amber.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(VoltRadii.md),
            border: Border.all(color: VoltColors.amber.withValues(alpha: 0.4)),
          ),
          child: Text(
            'Server not connected — changes stay on this phone. Connect Firebase (see README) to share chargers with every user.',
            style: VoltText.body(12.5, color: VoltColors.text),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(children: [
          Expanded(child: _Tab(label: 'Review (${pending.length})', selected: _tab == 0, onTap: () => setState(() => _tab = 0))),
          const SizedBox(width: 8),
          Expanded(child: _Tab(label: 'Published (${published.length})', selected: _tab == 1, onTap: () => setState(() => _tab = 1))),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: s.refreshCommunity,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: _tab == 0
                ? [
                    if (pending.isEmpty)
                      const EmptyState(icon: Icons.inbox_rounded, title: 'All caught up', message: 'New charger suggestions from users appear here.'),
                    for (final sub in pending) _SubmissionCard(sub: sub, onShow: () => widget.onShowOnMap(sub.charger)),
                  ]
                : [
                    if (published.isEmpty)
                      const EmptyState(icon: Icons.ev_station_outlined, title: 'Nothing published yet', message: 'Chargers you add or approve are listed here.'),
                    for (final c in published) ...[
                      ChargerTile(
                        charger: c,
                        onTap: () => widget.onShowOnMap(c),
                        footnote: c.origin == ChargerOrigin.community ? 'Community — approved' : 'Added by owner',
                        footnoteColor: VoltColors.text2,
                        distance: null,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _confirmRemove(c),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: VoltColors.red),
                          label: Text('Remove', style: VoltText.body(13, weight: FontWeight.w600, color: VoltColors.red)),
                        ),
                      ),
                    ],
                  ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: PrimaryButton(
            label: 'Add a charger',
            icon: Icons.add_location_alt_rounded,
            onTap: () async {
              final msg = await AddChargerScreen.open(context);
              if (msg != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
              }
            },
          ),
        ),
      ),
    ]);
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 42,
            decoration: BoxDecoration(
              color: selected ? VoltColors.text : VoltColors.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Text(label, style: VoltText.body(13.5, weight: FontWeight.w700, color: selected ? VoltColors.bg : VoltColors.text)),
          ),
        ),
      );
}

class _SubmissionCard extends StatefulWidget {
  const _SubmissionCard({required this.sub, required this.onShow});

  final Submission sub;
  final VoidCallback onShow;

  @override
  State<_SubmissionCard> createState() => _SubmissionCardState();
}

class _SubmissionCardState extends State<_SubmissionCard> {
  bool _busy = false;

  Future<void> _act(bool approve) async {
    final s = context.read<AppState>();
    setState(() => _busy = true);
    try {
      approve ? await s.approveSubmission(widget.sub) : await s.rejectSubmission(widget.sub);
      HapticFeedback.mediumImpact();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t update. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.sub.charger;
    final ago = DateTime.now().difference(widget.sub.submittedAt);
    final when = ago.inDays > 0 ? '${ago.inDays} d ago' : ago.inHours > 0 ? '${ago.inHours} h ago' : '${ago.inMinutes} min ago';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: VoltColors.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: VoltColors.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(c.name, style: VoltText.body(16, weight: FontWeight.w700))),
          Text(when, style: VoltText.body(12, color: VoltColors.text3)),
        ]),
        const SizedBox(height: 4),
        Text([if (c.operator != null) c.operator!, chargerSummary(c)].join(' · '), style: VoltText.body(13, color: VoltColors.text2)),
        if (c.home) ...[
          const SizedBox(height: 4),
          Row(children: [
            const Icon(Icons.home_outlined, size: 15, color: VoltColors.text2),
            const SizedBox(width: 5),
            Text('Home charger — address shown without house number', style: VoltText.body(12.5, color: VoltColors.text2)),
          ]),
        ],
        if (c.address != null) ...[
          const SizedBox(height: 2),
          Text(c.displayAddress!, style: VoltText.body(13, color: VoltColors.text2)),
        ],
        Text('${c.position.latitude.toStringAsFixed(5)}, ${c.position.longitude.toStringAsFixed(5)}',
            style: VoltText.body(12, color: VoltColors.text3)),
        if (c.notes != null) ...[
          const SizedBox(height: 6),
          Text('“${c.notes}”', style: VoltText.body(13, color: VoltColors.text)),
        ],
        const SizedBox(height: 12),
        Row(children: [
          SecondaryButton(label: 'Map', icon: Icons.map_outlined, onTap: widget.onShow, height: 44),
          const Spacer(),
          if (_busy)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
          else ...[
            TextButton(
              onPressed: () => _act(false),
              child: Text('Reject', style: VoltText.body(14, weight: FontWeight.w700, color: VoltColors.red)),
            ),
            const SizedBox(width: 6),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: VoltColors.volt, foregroundColor: VoltColors.onVolt, minimumSize: const Size(0, 44)),
              onPressed: () => _act(true),
              child: Text('Approve', style: VoltText.body(14, weight: FontWeight.w700, color: VoltColors.onVolt)),
            ),
          ],
        ]),
      ]),
    );
  }
}
