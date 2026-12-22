import 'accounts_admin.dart';
import 'dart:async';

import 'reply_assist.dart';
import 'schatzauth_admin.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'data.dart';
import 'ui.dart';

// ===================================================================
// SchatzPay admin: overview, merchants (review), payments, settings
// ===================================================================

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.onSignOut});
  final VoidCallback onSignOut;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _page = 0;
  final _tick = ValueNotifier(0);
  RealtimeChannel? _ch;
  Timer? _deb;

  static const _items = [
    (Icons.space_dashboard_rounded, 'Overview'),
    (Icons.storefront_rounded, 'Merchants'),
    (Icons.receipt_long_rounded, 'Payments'),
    (Icons.tune_rounded, 'Fees and limits'),
    (Icons.admin_panel_settings_rounded, 'Admins'),
    (Icons.headset_mic_rounded, 'Support chats'),
    (Icons.mark_unread_chat_alt_outlined, 'Merchant inbox'),
    (Icons.flag_outlined, 'Flags'),
    (Icons.emoji_events_outlined, 'Top merchants'),
    (Icons.fact_check_outlined, 'Audit log'),
    (Icons.verified_user_outlined, 'SchatzAuth'),
    (Icons.storefront_rounded, 'Merchant accounts'),
  ];

  // Which admin roles see each page (Main admins see everything).
  static const _who = [
    {'reviewer', 'finance', 'support'}, // Overview
    {'reviewer'}, // Merchants
    {'finance'}, // Payments
    {'finance'}, // Fees and limits
    <String>{}, // Admins (main only)
    {'support'}, // Support chats
    {'support'}, // Merchant inbox
    {'support'}, // Flags
    {'finance'}, // Top merchants
    <String>{}, // Audit log (Main, Directors, Managers)
    {'finance'}, // SchatzAuth
    {'reviewer'}, // Merchant accounts
  ];

  int _inboxUnread = 0; // Merchant inbox badge
  Timer? _inboxPoll;

  // Badges for other pages: merchants waiting for review, open flags and
  // requests for more merchant accounts (page index -> count).
  Map<int, int> _badges = const {};

  Future<void> _refreshInbox() async {
    try {
      final r = await sb.rpc('sp_admin_inbox_unread');
      final n = (r as num?)?.toInt() ?? 0;
      if (mounted && n != _inboxUnread) setState(() => _inboxUnread = n);
    } catch (_) {}
    try {
      final b = Map<String, dynamic>.from(await sb.rpc('sp_admin_badges') as Map);
      int v(String k) => (b[k] as num?)?.toInt() ?? 0;
      final next = {1: v('merchants'), 7: v('flags'), 11: v('account_requests')};
      if (mounted) setState(() => _badges = next);
    } catch (_) {}
  }

  int _badgeFor(int i) => i == 6 ? _inboxUnread : (_badges[i] ?? 0);

  String _role = '';
  bool _can(int i) {
    if (_role == 'main' || _role == 'director') return true;
    if (_role == 'manager') return i != 4; // everything except staff
    final r = _role == 'customer_support' ? 'support' : _role;
    if (i == 0) return _role.isNotEmpty; // Overview for everyone
    return _who[i].contains(r);
  }

  @override
  void initState() {
    super.initState();
    sb.rpc('sp_my_admin_role').then((r) {
      if (mounted) setState(() => _role = '${r ?? ''}');
      _refreshInbox();
    }).catchError((_) {});
    _inboxPoll = Timer.periodic(const Duration(seconds: 30), (_) => _refreshInbox());
    void changed(_) {
      _deb?.cancel();
      _deb = Timer(const Duration(milliseconds: 700), () => _tick.value++);
    }

    _ch = sb
        .channel('admin-live')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'merchants', callback: changed)
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'sp_payments', callback: changed)
        .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'merchant_admin_messages',
            callback: (_) => _refreshInbox())
        .subscribe();
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _deb?.cancel();
    _inboxPoll?.cancel();
    super.dispose();
  }

  Widget _nav({bool drawer = false}) => Container(
        width: 240,
        color: Colors.white,
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 22, 20, 4), child: BrandMark(size: 32)),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Text('Admin', style: TextStyle(color: brand, fontWeight: FontWeight.w800)),
            ),
            if (_role.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: StatusChip(_roleName(_role)),
              ),
            for (final (i, it) in _items.indexed)
              if (_can(i))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                child: ListTile(
                  dense: true,
                  selected: _page == i,
                  selectedTileColor: tint,
                  selectedColor: brand,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: Icon(it.$1),
                  title: Text(it.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: _badgeFor(i) > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(12)),
                          child: Text('${_badgeFor(i)}',
                              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                        )
                      : null,
                  onTap: () {
                    setState(() => _page = i);
                    if (drawer) Navigator.pop(context);
                  },
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(10),
              child: ListTile(
                leading: const Icon(Icons.logout_rounded, color: red),
                title: const Text('Sign out', style: TextStyle(color: red, fontWeight: FontWeight.w600)),
                onTap: widget.onSignOut,
              ),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final body = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 16, wide ? 24 : 16, wide ? 32 : 16, wide ? 24 : 16),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: ValueListenableBuilder<int>(
            valueListenable: _tick,
            builder: (_, t, _) => switch (_page) {
              0 => AdminOverview(key: ValueKey('o$t'), onOpen: (i) => setState(() => _page = i)),
              1 => MerchantsPage(key: ValueKey('m$t')),
              2 => AllPaymentsPage(key: ValueKey('p$t')),
              3 => const FeesPage(),
              _ when !_can(_page) => const Empty(Icons.lock_outline_rounded, 'Not for your role',
                  'Ask a main admin if you need this page.'),
              4 => const AdminsPage(),
              5 => const AdminSupportPage(),
              6 => MerchantInboxPage(onRead: _refreshInbox),
              7 => const FlagsPage(),
              8 => const TopMerchantsPage(),
              10 => const SchatzAuthAdminPage(),
              11 => const AccountsAdminPage(),
              _ => const AdminAuditPage(),
            },
          ),
        ),
      ),
    );
    if (wide) {
      return Scaffold(body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_nav(), const VerticalDivider(width: 1, color: line), Expanded(child: body)]));
    }
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, title: Text(_items[_page].$2)),
      drawer: Drawer(child: _nav(drawer: true)),
      body: body,
    );
  }
}

// ---------------------------------------------------------------------
class AdminOverview extends StatefulWidget {
  const AdminOverview({super.key, required this.onOpen});
  final ValueChanged<int> onOpen;

  @override
  State<AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends State<AdminOverview> {
  List<Map<String, dynamic>>? _m;
  Map<String, dynamic> _month = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        sb.rpc('sp_admin_merchants'),
        sb.rpc('sp_admin_month_totals'),
      ]);
      if (!mounted) return;
      setState(() {
        _m = [for (final e in r[0] as List) Map<String, dynamic>.from(e)];
        _month = Map<String, dynamic>.from(r[1] as Map);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _m ??= []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Widget _stat(String label, Widget value, IconData icon, {String? sub, VoidCallback? onTap}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: CardBox(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: brand, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: const TextStyle(color: soft, fontSize: 13))),
            ]),
            const SizedBox(height: 8),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
            if (sub != null) Text(sub, style: const TextStyle(color: soft, fontSize: 12)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_m == null) return const Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator(color: brand)));
    final m = _m!;
    const big = TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800);
    final pending = m.where((x) => x['status'] == 'pending').toList();
    final month = '${_month['month'] ?? 'This month'}';
    final stats = [
      _stat('Waiting for review', Text('${pending.length}', style: big), Icons.pending_actions_rounded,
          onTap: () => widget.onOpen(1)),
      _stat('Approved merchants', Text('${m.where((x) => x['status'] == 'approved').length}', style: big),
          Icons.verified_rounded),
      _stat('Payment volume', SfzAmount(_month['volume_sfz'] as num?, style: big), Icons.payments_rounded,
          sub: '$month · ${_month['payments'] ?? 0} payments', onTap: () => widget.onOpen(2)),
      _stat('Fees earned', SfzAmount(_month['fees_sfz'] as num?, style: big), Icons.savings_rounded, sub: month),
    ];
    final wide = MediaQuery.sizeOf(context).width > 760;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Overview', sub: 'SchatzPay this month. Totals start again on the 1st of every month.'),
      wide
          ? Row(children: [for (final s in stats) Expanded(child: Padding(padding: const EdgeInsets.only(right: 12), child: s))])
          : Wrap(spacing: 12, runSpacing: 12, children: [
              for (final s in stats) SizedBox(width: (MediaQuery.sizeOf(context).width - 44) / 2, child: s),
            ]),
      const SizedBox(height: 22),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Waiting for review', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (pending.isEmpty)
            const Empty(Icons.task_alt_rounded, 'All caught up', 'No merchant is waiting for review.')
          else
            for (final x in pending) MerchantTile(row: x, onChanged: _load),
        ]),
      ),
      const SizedBox(height: 18),
      const HistoryCard(),
    ]);
  }
}

// ---------------------------------------------------------------------
class MerchantTile extends StatelessWidget {
  const MerchantTile({super.key, required this.row, this.onChanged});
  final Map<String, dynamic> row;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MerchantReview(id: '${row['id']}')));
          onChanged?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(children: [
            MerchantLogo(url: '${row['logo_url'] ?? ''}', name: '${row['business_name'] ?? ''}', size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text('${row['business_name']}',
                        overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                  ),
                  if (row['verified'] == true)
                    const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.verified_rounded, color: Color(0xFF1D9BF0), size: 16)),
                ]),
                Text(
                  '${row['owner_name'] ?? ''} · ${row['owner_account'] ?? ''} · '
                  '${row['kyc_submitted_at'] == null ? 'Verification not submitted' : 'Submitted ${when(row['kyc_submitted_at'])}'}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: soft, fontSize: 12.5),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              StatusChip('${row['status']}'),
              const SizedBox(height: 4),
              Text('${row['payments'] ?? 0} payments', style: const TextStyle(color: soft, fontSize: 12)),
            ]),
          ]),
        ),
      );
}

class MerchantsPage extends StatefulWidget {
  const MerchantsPage({super.key});

  @override
  State<MerchantsPage> createState() => _MerchantsPageState();
}

class _MerchantsPageState extends State<MerchantsPage> {
  List<Map<String, dynamic>>? _rows;
  String _filter = 'pending';
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sp_admin_merchants');
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    } catch (e) {
      if (mounted) setState(() => _rows = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final rows = (_rows ?? []).where((r) {
      if (_filter != 'all' && r['status'] != _filter) return false;
      return q.isEmpty || '${r['business_name']} ${r['owner_name']} ${r['owner_account']}'.toLowerCase().contains(q);
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Merchants', sub: 'Review, approve, reject or suspend businesses'),
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 300,
          child: TextField(onChanged: (v) => setState(() => _q = v),
              decoration: field('Search', hint: 'Business, owner, SFZ…', icon: Icons.search_rounded)),
        ),
        for (final (k, l) in [
          ('pending', 'Waiting'), ('approved', 'Approved'), ('rejected', 'Rejected'), ('suspended', 'Suspended'), ('all', 'All'),
        ])
          ChoiceChip(label: Text(l), selected: _filter == k, selectedColor: tint, onSelected: (_) => setState(() => _filter = k)),
      ]),
      const SizedBox(height: 16),
      CardBox(
        child: _rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.storefront_rounded, 'No merchants here', 'Try another filter.')
                : Column(children: [for (final r in rows) MerchantTile(row: r, onChanged: _load)]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------
class MerchantReview extends StatefulWidget {
  const MerchantReview({super.key, required this.id});
  final String id;

  @override
  State<MerchantReview> createState() => _MerchantReviewState();
}

class _MerchantReviewState extends State<MerchantReview> {
  Map<String, dynamic>? _m;
  List<Map<String, dynamic>> _dirs = [];
  Map<String, dynamic>? _owner;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await sb.rpc('sp_admin_merchant', params: {'p_id': widget.id});
      final d = await sb.from('merchant_directors').select().eq('merchant_id', widget.id).order('created_at', ascending: true);
      final list = await sb.rpc('sp_admin_merchants');
      if (!mounted) return;
      setState(() {
        _m = Map<String, dynamic>.from(m);
        _dirs = [for (final e in d as List) Map<String, dynamic>.from(e)];
        _owner = [for (final e in list as List) Map<String, dynamic>.from(e)]
            .where((x) => x['id'] == widget.id)
            .firstOrNull;
      });
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _open(String path) async {
    try {
      final url = await sb.storage.from('merchant-kyc').createSignedUrl(path, 300);
      web.window.open(url, '_blank');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _set(String status) async {
    String? reason;
    bool verified = true;
    if (status == 'rejected' || status == 'suspended') {
      final c = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(status == 'rejected' ? 'Reject this business' : 'Suspend this business'),
          content: SizedBox(
            width: 440,
            child: TextField(
              controller: c,
              maxLines: 3,
              decoration: field('Reason (the merchant will see this)', icon: Icons.notes_rounded),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              style: FilledButton.styleFrom(backgroundColor: red),
              child: Text(status == 'rejected' ? 'Reject' : 'Suspend'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      reason = c.text.trim();
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
          builder: (d, set) => AlertDialog(
            title: const Text('Approve this business'),
            content: CheckboxListTile(
              value: verified,
              onChanged: (v) => set(() => verified = v ?? true),
              title: const Text('Show the verified badge'),
              subtitle: const Text('Customers see a blue tick at checkout'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Approve')),
            ],
          ),
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      await sb.rpc('sp_admin_set_status', params: {
        'p_merchant': widget.id,
        'p_status': status,
        'p_reason': reason,
        'p_verified': verified,
      });
      if (mounted) toast(context, 'Merchant ${status == 'approved' ? 'approved' : status}');
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _kv(String k, dynamic v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 200, child: Text(k, style: const TextStyle(color: soft))),
          Expanded(
            child: SelectableText('${v ?? ''}'.isEmpty ? '-' : '$v',
                style: const TextStyle(color: ink, fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  Widget _doc(String label, String? path) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(path == null ? Icons.remove_circle_outline_rounded : Icons.description_rounded,
              color: path == null ? soft : brand, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(color: ink))),
          path == null
              ? const Text('Not provided', style: TextStyle(color: soft))
              : TextButton.icon(
                  onPressed: () => _open(path),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open'),
                ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final m = _m;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: m == null
            ? const Text('Merchant')
            : Row(children: [
                MerchantLogo(url: '${m['logo_url'] ?? ''}', name: '${m['business_name'] ?? ''}', size: 34),
                const SizedBox(width: 10),
                Expanded(child: Text('${m['business_name']}')),
              ]),
        actions: [if (m != null) Padding(padding: const EdgeInsets.only(right: 16), child: StatusChip('${m['status']}'))],
      ),
      body: m == null
          ? const Center(child: CircularProgressIndicator(color: brand))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (m['status_reason'] != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(10)),
                        child: Text('Reason: ${m['status_reason']}', style: const TextStyle(color: red)),
                      ),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      if (m['status'] != 'approved')
                        PrimaryButton('Approve', () => _set('approved'), busy: _busy, icon: Icons.check_rounded),
                      if (m['status'] == 'approved' && m['verified'] != true)
                        PrimaryButton('Add verified badge', () => _set('approved'), busy: _busy, icon: Icons.verified_rounded),
                      if (m['status'] == 'pending')
                        PrimaryButton('Reject', () => _set('rejected'), busy: _busy, danger: true, icon: Icons.close_rounded),
                      if (m['status'] == 'approved')
                        PrimaryButton('Suspend', () => _set('suspended'), busy: _busy, danger: true, icon: Icons.pause_rounded),
                    ]),
                    const SizedBox(height: 18),
                    CardBox(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Business information', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        _kv('Business / company name', m['business_name']),
                        _kv('Trading name', m['trading_name']),
                        _kv('Business type', m['business_type']),
                        _kv('Country of registration', m['country_of_registration']),
                        _kv('Registration number', m['registration_number']),
                        _kv('Date of registration', m['registration_date']),
                        _kv('Industry / category', m['category']),
                        _kv('Description', m['description']),
                        _kv('Email', m['business_email']),
                        _kv('Phone', m['business_phone']),
                        _kv('Website', m['website']),
                        _kv('Address', m['address']),
                        _kv('Owner (SchatzApp)', '${_owner?['owner_name'] ?? ''}  ${_owner?['owner_account'] ?? ''}'),
                        _kv('Merchant Wallet', sfz(m['balance_sfz'] as num?)),
                        _kv('Submitted for review', when(m['kyc_submitted_at'])),
                        _kv('Last reviewed', when(m['reviewed_at'])),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    CardBox(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Business documents', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        _kv('Tax Identification Number', m['tin']),
                        _doc('Certificate of Incorporation', m['doc_certificate'] as String?),
                        _doc('Tax registration certificate', m['doc_tax_certificate'] as String?),
                        _doc('Proof of business address', m['doc_address_proof'] as String?),
                      ]),
                    ),
                    const SizedBox(height: 14),
                    CardBox(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Owners and directors', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        if (_dirs.isEmpty) const Text('None added yet', style: TextStyle(color: soft)),
                        for (final d in _dirs)
                          Container(
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${d['full_name']}  ·  ${d['role'] == 'owner' ? 'Owner' : 'Director'}',
                                  style: const TextStyle(color: ink, fontWeight: FontWeight.w800)),
                              _kv('Date of birth', d['date_of_birth']),
                              _kv('Nationality', d['nationality']),
                              _kv('Residential address', d['residential_address']),
                              _kv('ID', '${d['id_type'] ?? ''} ${d['id_number'] ?? ''}'),
                              _doc('ID document', d['id_document'] as String?),
                              _doc('Selfie', d['selfie'] as String?),
                              _doc('Signature', d['signature'] as String?),
                            ]),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------
class AllPaymentsPage extends StatefulWidget {
  const AllPaymentsPage({super.key});

  @override
  State<AllPaymentsPage> createState() => _AllPaymentsPageState();
}

class _AllPaymentsPageState extends State<AllPaymentsPage> {
  List<Map<String, dynamic>>? _rows;
  String _q = '';

  @override
  void initState() {
    super.initState();
    sb.rpc('sp_admin_payments', params: {'p_limit': 1000}).then((r) {
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    }).catchError((_) {
      if (mounted) setState(() => _rows = []);
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final rows = (_rows ?? [])
        .where((r) => q.isEmpty ||
            '${r['sp_reference']} ${r['reference']} ${r['merchant_name']} ${r['payer_name']} ${r['payer_account']}'.toLowerCase().contains(q))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Payments', sub: 'Every SchatzPay payment'),
      SizedBox(
        width: 340,
        child: TextField(onChanged: (v) => setState(() => _q = v),
            decoration: field('Search', hint: 'Reference, merchant, customer…', icon: Icons.search_rounded)),
      ),
      const SizedBox(height: 16),
      CardBox(
        child: _rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.receipt_long_rounded, 'No payments', 'Nothing matches.')
                : Column(children: [
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['merchant_name']}  ←  ${r['payer_name'] ?? '-'}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                              Text('${r['sp_reference'] ?? r['reference']}'
                                  '${_orderRef(r)} · ${when(r['paid_at'] ?? r['created_at'])}',
                                  style: const TextStyle(color: soft, fontSize: 12.5)),
                            ]),
                          ),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            // Amounts in Schatz (the price the merchant set, when not paid yet).
                            r['amount_sfz'] != null
                                ? SfzAmount(r['amount_sfz'] as num?,
                                    style: const TextStyle(color: ink, fontWeight: FontWeight.w800))
                                : Text('${r['currency'] ?? 'NGN'} ${(r['amount'] ?? r['amount_ngn'])}',
                                    style: const TextStyle(color: ink, fontWeight: FontWeight.w800)),
                            r['fee_sfz'] != null
                                ? Row(mainAxisSize: MainAxisSize.min, children: [
                                    const Text('Fee ', style: TextStyle(color: soft, fontSize: 12)),
                                    SfzAmount(r['fee_sfz'] as num?, style: const TextStyle(color: soft, fontSize: 12)),
                                  ])
                                : const Text('Not paid yet', style: TextStyle(color: soft, fontSize: 12)),
                          ]),
                          const SizedBox(width: 10),
                          StatusChip('${r['status']}'),
                        ]),
                      ),
                  ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------
class FeesPage extends StatefulWidget {
  const FeesPage({super.key});

  @override
  State<FeesPage> createState() => _FeesPageState();
}

class _FeesPageState extends State<FeesPage> {
  final _c = {
    for (final k in ['fee_threshold_sfz', 'fee_below_sfz', 'fee_above_sfz', 'min_amount_sfz', 'max_amount_sfz', 'payment_ttl_minutes'])
      k: TextEditingController(),
  };
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    sb.from('schatzpay_settings').select().eq('id', 1).single().then((r) {
      for (final e in _c.entries) {
        final v = r[e.key];
        e.value.text = v is num ? (v % 1 == 0 ? v.toInt().toString() : '$v') : '${v ?? ''}';
      }
      if (mounted) setState(() {});
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await sb.rpc('sp_admin_update_settings', params: {
        'p': {for (final e in _c.entries) e.key: num.tryParse(e.value.text.trim())},
      });
      if (mounted) toast(context, 'Saved. New payments use these settings.');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _f(String k, String label, String? helper, {bool schatz = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: _c[k],
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: field(label, helper: helper).copyWith(
            prefixIcon: schatz ? const Icon(kSchatzIcon, size: 18, color: brand) : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const PageTitle('Fees and limits',
            sub: 'All amounts are in Schatz (SFZ). Changes apply to new payments. Main admins, Directors, Managers and Finance can save.'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: CardBox(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _f('fee_threshold_sfz', 'Fee threshold (Schatz)', 'Payments below this pay the lower fee'),
              _f('fee_below_sfz', 'Fee below the threshold (Schatz)', null),
              _f('fee_above_sfz', 'Fee at or above the threshold (Schatz)', null),
              _f('min_amount_sfz', 'Smallest payment (Schatz)', null),
              _f('max_amount_sfz', 'Largest payment (Schatz)', null),
              _f('payment_ttl_minutes', 'Payment link expires after (minutes)', null, schatz: false),
              Align(alignment: Alignment.centerRight, child: PrimaryButton('Save', _save, busy: _busy)),
            ]),
          ),
        ),
      ]);
}

// ---------------------------------------------------------------------
class AdminsPage extends StatefulWidget {
  const AdminsPage({super.key});

  @override
  State<AdminsPage> createState() => _AdminsPageState();
}

class _AdminsPageState extends State<AdminsPage> {
  List<Map<String, dynamic>>? _rows;
  bool _main = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([sb.rpc('sp_admin_list'), sb.rpc('sp_is_main_admin')]);
      if (!mounted) return;
      setState(() {
        _rows = [for (final e in r[0] as List) Map<String, dynamic>.from(e)];
        _main = r[1] == true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Future<void> _add() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => const _AddAdminDialog());
    if (ok == true) _load();
  }

  Future<void> _setRole(Map r, String role) async {
    try {
      await sb.rpc('sp_admin_add', params: {'p_account': r['account'], 'p_role': role});
      if (mounted) toast(context, 'Role updated');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _remove(Map r) async {
    final me = r['is_me'] == true;
    final yes = await confirm(
      context,
      me ? 'Remove yourself?' : 'Remove ${r['name']}?',
      me ? 'You will lose access to this admin dashboard.' : 'They will lose access to this admin dashboard.',
      ok: 'Remove',
      danger: true,
    );
    if (!yes) return;
    try {
      await sb.rpc('sp_admin_remove', params: {'p_user': r['user_id']});
      if (!mounted) return;
      toast(context, 'Admin removed');
      if (me) {
        web.window.location.reload();
        return;
      }
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PageTitle('Admins',
          sub: 'Director and Main: everything. Manager: everything except staff. Reviewer: merchants and KYC. Finance: payments and fees. Support and Customer support: support chats, merchant inbox and flags.',
          action: _main ? PrimaryButton('Add admin', _add, icon: Icons.person_add_alt_1_rounded) : null),
      CardBox(
        child: rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.admin_panel_settings_rounded, 'No admins', '')
                : Column(children: [
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          CircleAvatar(
                            backgroundColor: tint,
                            child: Text('${r['name'] ?? '?'}'.characters.first.toUpperCase(),
                                style: const TextStyle(color: brand, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['name']}${r['is_me'] == true ? '  (you)' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                              Text('${r['account'] ?? ''} · added ${when(r['added_at'])}',
                                  style: const TextStyle(color: soft, fontSize: 12.5)),
                            ]),
                          ),
                          StatusChip(_roleName('${r['role']}')),
                          if (_main)
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert_rounded, color: soft),
                              onSelected: (v) => v == 'remove' ? _remove(r) : _setRole(r, v),
                              itemBuilder: (_) => [
                                for (final (k, l) in _adminRoles)
                                  if (r['role'] != k) PopupMenuItem(value: k, child: Text('Make $l')),
                                const PopupMenuItem(value: 'remove', child: Text('Remove', style: TextStyle(color: red))),
                              ],
                            ),
                        ]),
                      ),
                  ]),
      ),
    ]);
  }
}

class _AddAdminDialog extends StatefulWidget {
  const _AddAdminDialog();

  @override
  State<_AddAdminDialog> createState() => _AddAdminDialogState();
}

class _AddAdminDialogState extends State<_AddAdminDialog> {
  final _acc = TextEditingController();
  String _role = 'reviewer';
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final a = _acc.text.trim().toUpperCase();
    if (!RegExp(r'^SFZ[0-9A-Z]{4,20}$').hasMatch(a)) {
      setState(() => _error = 'Enter a SchatzWallet account number (SFZ…)');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await sb.rpc('sp_admin_add', params: {'p_account': a, 'p_role': _role});
      if (mounted) {
        toast(context, 'Admin added');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add admin'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _acc,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: field('SchatzWallet account number', hint: 'SFZ…', icon: Icons.account_balance_wallet_rounded),
            ),
            const SizedBox(height: 12),
            RadioGroup<String>(
              groupValue: _role,
              onChanged: (v) => setState(() => _role = v ?? 'reviewer'),
              child: Column(children: [
                for (final (k, l) in _adminRoles)
                  RadioListTile(value: k, title: Text(l), subtitle: Text(_adminRoleInfo[k] ?? '')),
              ]),
            ),
            if (_error != null) Text(_error!, style: const TextStyle(color: red)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          PrimaryButton('Add', _save, busy: _busy),
        ],
      );
}

// ---------------------------------------------------------------------
// SUPPORT CHATS (read only): every business's customer support cases.
// ---------------------------------------------------------------------
class AdminSupportPage extends StatefulWidget {
  const AdminSupportPage({super.key});

  @override
  State<AdminSupportPage> createState() => _AdminSupportPageState();
}

class _AdminSupportPageState extends State<AdminSupportPage> {
  List<Map<String, dynamic>>? _rows;
  List<Map<String, dynamic>> _merchants = [];
  String _status = 'all';
  String? _merchant;
  String _q = '';
  Map<String, dynamic>? _open;
  List<Map<String, dynamic>>? _msgs;
  RealtimeChannel? _ch;
  Timer? _deb;

  static const _statuses = [
    ('all', 'All'),
    ('ai', 'AI'),
    ('waiting', 'Waiting'),
    ('answering', 'Answering'),
    ('pending', 'Pending'),
    ('resolved', 'Resolved'),
    ('closed', 'Closed'),
  ];

  @override
  void initState() {
    super.initState();
    sb.rpc('sp_admin_merchants').then((r) {
      if (mounted) setState(() => _merchants = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    }).catchError((_) {});
    _load();
    void changed(_) {
      _deb?.cancel();
      _deb = Timer(const Duration(milliseconds: 600), () {
        _load();
        if (_open != null) _openCase(_open!, keep: true);
      });
    }

    _ch = sb
        .channel('admin-support')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'support_cases', callback: changed)
        .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'support_messages', callback: changed)
        .subscribe();
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _deb?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sp_admin_support_cases',
          params: {'p_status': _status, 'p_merchant': _merchant, 'p_limit': 300});
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Future<void> _openCase(Map<String, dynamic> r, {bool keep = false}) async {
    if (!keep) setState(() {
      _open = r;
      _msgs = null;
    });
    try {
      final m = await sb
          .from('support_messages')
          .select('sender, agent_name, body, created_at')
          .eq('case_id', '${r['id']}')
          .order('created_at', ascending: true);
      if (mounted && _open?['id'] == r['id']) {
        setState(() => _msgs = [for (final e in m as List) Map<String, dynamic>.from(e)]);
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (!keep && MediaQuery.sizeOf(context).width < 980 && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(backgroundColor: Colors.white, title: Text('${r['case_no']}')),
          body: StatefulBuilder(builder: (c, set) => _thread()),
        ),
      ));
    }
  }

  Widget _bubble(Map<String, dynamic> m) {
    final s = '${m['sender']}';
    if (s == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
          child: Text('${m['body']}', textAlign: TextAlign.center, style: const TextStyle(color: soft, fontSize: 12.5)),
        ),
      );
    }
    final customer = s == 'customer';
    final who = customer
        ? '${_open?['customer_name'] ?? 'Customer'}'
        : s == 'ai'
            ? 'AI Assistant'
            : 'Agent: ${m['agent_name'] ?? ''}';
    return Align(
      alignment: customer ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: customer ? Colors.white : const Color(0xFFEDE4FC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(who, style: TextStyle(color: customer ? ink : brand, fontWeight: FontWeight.w800, fontSize: 12.5)),
          const SizedBox(height: 2),
          SelectableText('${m['body']}', style: const TextStyle(color: ink, height: 1.35)),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(when(m['created_at']), style: const TextStyle(color: soft, fontSize: 11)),
          ),
        ]),
      ),
    );
  }

  Widget _thread() {
    final o = _open;
    if (o == null) {
      return const Center(child: Empty(Icons.forum_outlined, 'Pick a chat', 'Conversations are read only.'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${o['merchant_name']}  ←  ${o['customer_name']}',
              style: const TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StatusChip('${o['status']}'),
            Text('${o['case_no']} · ${o['customer_account'] ?? ''}'
                '${o['agent_label'] != null ? ' · Agent: ${o['agent_label']}' : ''}',
                style: const TextStyle(color: soft, fontSize: 13)),
          ]),
        ]),
      ),
      const Divider(height: 1, color: line),
      Expanded(
        child: Container(
          color: pageBg,
          child: _msgs == null
              ? const Center(child: CircularProgressIndicator(color: brand))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [for (final m in _msgs!) _bubble(m)],
                ),
        ),
      ),
      Container(
        padding: const EdgeInsets.all(10),
        color: tint,
        child: const Text('Read only. Admins can monitor but not reply.',
            textAlign: TextAlign.center, style: TextStyle(color: soft, fontSize: 12.5)),
      ),
    ]);
  }

  Widget _list() {
    final q = _q.toLowerCase();
    final rows = (_rows ?? [])
        .where((r) => q.isEmpty ||
            '${r['merchant_name']} ${r['customer_name']} ${r['case_no']} ${r['last_body']} ${r['customer_account']}'
                .toLowerCase()
                .contains(q))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 260,
          child: DropdownButtonFormField<String?>(
            initialValue: _merchant,
            isExpanded: true,
            decoration: field('Business'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('All businesses')),
              for (final m in _merchants)
                DropdownMenuItem<String?>(value: '${m['id']}', child: Text('${m['business_name']}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              setState(() => _merchant = v);
              _load();
            },
          ),
        ),
        SizedBox(
          width: 260,
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: field('Search', hint: 'Customer, case ID, message…', icon: Icons.search_rounded),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, l) in _statuses)
          ChoiceChip(
            label: Text(l),
            selected: _status == k,
            selectedColor: tint,
            onSelected: (_) {
              setState(() => _status = k);
              _load();
            },
          ),
      ]),
      const SizedBox(height: 12),
      if (_rows == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
      else if (rows.isEmpty)
        const Empty(Icons.forum_outlined, 'No support chats', 'Nothing matches.')
      else
        for (final r in rows)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openCase(r),
            child: Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: _open?['id'] == r['id'] ? tint : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['merchant_name']}  ←  ${r['customer_name']}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                    Text('${r['case_no']} · ${r['messages']} messages · ${r['last_body'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: soft, fontSize: 12.5)),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  StatusChip('${r['status']}'),
                  const SizedBox(height: 3),
                  Text(when(r['last_at']), style: const TextStyle(color: soft, fontSize: 11.5)),
                ]),
              ]),
            ),
          ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Support chats', sub: 'Monitor every business\'s customer support (read only)'),
      if (!wide)
        CardBox(child: _list())
      else
        SizedBox(
          height: MediaQuery.sizeOf(context).height - 170,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 460, child: CardBox(child: SingleChildScrollView(child: _list()))),
            const SizedBox(width: 16),
            Expanded(child: CardBox(padding: EdgeInsets.zero, child: _thread())),
          ]),
        ),
    ]);
  }
}


const _adminRoles = [
  ('main', 'Main admin'),
  ('director', 'Director'),
  ('manager', 'Manager'),
  ('reviewer', 'Reviewer'),
  ('finance', 'Finance'),
  ('support', 'Support'),
  ('customer_support', 'Customer support'),
];

const _adminRoleInfo = {
  'main': 'Everything, including staff',
  'director': 'Everything, including staff',
  'manager': 'Everything except adding or removing staff',
  'reviewer': 'Merchants and KYC',
  'finance': 'Payments, fees and top merchants',
  'support': 'Support chats, merchant inbox and flags',
  'customer_support': 'Support chats, merchant inbox and flags',
};

String _roleName(String r) => _adminRoles.where((x) => x.$1 == r).map((x) => x.$2).firstOrNull ?? r;

// ---------------------------------------------------------------------
// MERCHANT INBOX: businesses writing to the SchatzPay team.
// ---------------------------------------------------------------------
class MerchantInboxPage extends StatefulWidget {
  const MerchantInboxPage({super.key, this.onRead});
  final VoidCallback? onRead; // refreshes the menu badge

  @override
  State<MerchantInboxPage> createState() => _MerchantInboxPageState();
}

class _MerchantInboxPageState extends State<MerchantInboxPage> {
  List<Map<String, dynamic>>? _rows;
  Map<String, dynamic>? _open;
  List<Map<String, dynamic>>? _msgs;
  final _text = TextEditingController();
  final _search = TextEditingController();
  final _scroll = ScrollController();
  RealtimeChannel? _ch;
  bool _busy = false;
  String _tab = 'waiting';

  static const _tabs = [
    ('waiting', 'Waiting'),
    ('answering', 'Answering'),
    ('ai', 'With AI'),
    ('resolved', 'Resolved'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
    _ch = sb
        .channel('admin-inbox')
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'merchant_admin_messages',
            callback: (_) {
              _load();
              if (_open != null) _openThread(_open!, keep: true);
            })
        .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'merchant_admin_threads',
            callback: (_) => _load())
        .subscribe();
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _text.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sp_admin_inbox');
      if (!mounted) return;
      setState(() {
        _rows = [for (final e in r as List) Map<String, dynamic>.from(e)];
        if (_open != null) {
          _open = _rows!.where((x) => x['merchant_id'] == _open!['merchant_id']).firstOrNull ?? _open;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Future<void> _openThread(Map<String, dynamic> r, {bool keep = false}) async {
    if (!keep) {
      setState(() {
        _open = r;
        _msgs = null;
      });
    }
    try {
      final m = await sb
          .from('merchant_admin_messages')
          .select('sender, sender_name, body, created_at, file_path, file_name, file_mime')
          .eq('merchant_id', '${r['merchant_id']}')
          .order('created_at', ascending: true);
      await sb.rpc('sp_inbox_mark_read', params: {'p_merchant': r['merchant_id'], 'p_as_admin': true});
      widget.onRead?.call();
      if (mounted && _open?['merchant_id'] == r['merchant_id']) {
        setState(() => _msgs = [for (final e in m as List) Map<String, dynamic>.from(e)]);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _do(String fn, [Map<String, dynamic>? extra]) async {
    if (_open == null || _busy) return;
    setState(() => _busy = true);
    try {
      await sb.rpc(fn, params: {'p_merchant': _open!['merchant_id'], ...?extra});
      await _load();
      await _openThread(_open!, keep: true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Admin starts a chat with any business (e.g. a follow-up on a request
  /// for more accounts). The reason is shown to the merchant as a topic.
  Future<void> _newChat() async {
    final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _NewChatDialog());
    if (r == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await sb.rpc('sp_admin_inbox_start',
          params: {'p_merchant': r['merchant_id'], 'p_reason': r['reason'], 'p_body': r['body']});
      await _load();
      final row = _rows?.where((x) => x['merchant_id'] == r['merchant_id']).firstOrNull;
      setState(() => _tab = 'answering');
      if (row != null) await _openThread(row);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reply() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    await _do('sp_admin_inbox_reply', {'p_body': t});
  }

  /// Send a photo or document to the merchant (joins the chat if needed).
  Future<void> _attach() async {
    final o = _open;
    if (o == null || _busy) return;
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final f = files.first;
    final bytes = await f.readAsBytes();
    if (bytes.length > 10 * 1024 * 1024) {
      if (mounted) toast(context, 'File is too large (max 10 MB)', error: true);
      return;
    }
    final mime = switch ((f.extension ?? '').toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'pdf' => 'application/pdf',
      'txt' => 'text/plain',
      _ => 'application/octet-stream',
    };
    final safe = f.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '${o['merchant_id']}/${DateTime.now().millisecondsSinceEpoch}_$safe';
    setState(() => _busy = true);
    try {
      await sb.storage.from('merchant-inbox-files').uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mime));
      await sb.rpc('sp_inbox_send_file', params: {
        'p_merchant': o['merchant_id'],
        'p_path': path,
        'p_name': f.name,
        'p_mime': mime,
        'p_size': bytes.length,
        'p_as_admin': true,
      });
      await _load();
      await _openThread(o, keep: true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openFile(Map<String, dynamic> m) async {
    try {
      final url = await sb.storage.from('merchant-inbox-files').createSignedUrl('${m['file_path']}', 600);
      web.window.open(url, '_blank');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _train() async {
    Map<String, dynamic> cur = {};
    try {
      cur = Map<String, dynamic>.from(await sb.rpc('sp_admin_ai_get') as Map);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
      return;
    }
    if (!mounted) return;
    final notes = TextEditingController(text: '${cur['notes'] ?? ''}');
    var on = cur['enabled'] != false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Train the SchatzPay assistant'),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: on,
                onChanged: (v) => set(() => on = v),
                title: const Text('Assistant answers merchants first'),
                subtitle: const Text('When off, every message goes straight to the team.'),
              ),
              const SizedBox(height: 8),
              const Text('What should it know? Fees, payout times, verification steps, common questions and answers.',
                  style: TextStyle(color: soft)),
              const SizedBox(height: 8),
              TextField(
                controller: notes,
                minLines: 8,
                maxLines: 14,
                maxLength: 8000,
                decoration: field('e.g. Payouts reach the Merchant Wallet at once. Fees are…'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              style: FilledButton.styleFrom(backgroundColor: brand),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await sb.rpc('sp_admin_ai_save', params: {'p_enabled': on, 'p_notes': notes.text});
      if (mounted) toast(context, 'Assistant updated');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Widget _bubble(Map<String, dynamic> m) {
    final s = '${m['sender']}';
    if (s == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: line)),
          child: Text('${m['body']}', textAlign: TextAlign.center, style: const TextStyle(color: soft, fontSize: 12.5)),
        ),
      );
    }
    final team = s == 'admin' || s == 'ai';
    return Align(
      alignment: team ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: team ? const Color(0xFFEDE4FC) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                s == 'ai'
                    ? Icons.smart_toy_outlined
                    : s == 'admin'
                        ? Icons.support_agent_rounded
                        : Icons.person_rounded,
                size: 15,
                color: team ? brand : ink),
            const SizedBox(width: 4),
            Text(s == 'ai' ? 'SchatzPay Assistant' : '${m['sender_name'] ?? ''}',
                style: TextStyle(color: team ? brand : ink, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
          if ('${m['file_path'] ?? ''}'.isNotEmpty)
            InkWell(
              onTap: () => _openFile(m),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon('${m['file_mime']}'.startsWith('image/') ? Icons.image_outlined : Icons.insert_drive_file_outlined,
                    color: brand, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('${m['file_name'] ?? 'File'}',
                      style: const TextStyle(color: ink, decoration: TextDecoration.underline)),
                ),
              ]),
            )
          else
            SelectableText('${m['body']}', style: const TextStyle(color: ink, height: 1.35)),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(when(m['created_at']), style: const TextStyle(color: soft, fontSize: 11)),
          ),
        ]),
      ),
    );
  }

  Widget _thread() {
    final o = _open;
    if (o == null) {
      return const Center(child: Empty(Icons.mark_unread_chat_alt_outlined, 'Pick a business', 'Merchants write here from their dashboard.'));
    }
    final status = '${o['status'] ?? 'waiting'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${o['merchant_name']}', style: const TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
              Text(
                switch (status) {
                  'ai' => 'The assistant is answering',
                  'answering' => 'Answering: ${o['assigned_name'] ?? ''}',
                  'resolved' => 'Resolved',
                  _ => 'Waiting for the team',
                },
                style: const TextStyle(color: soft, fontSize: 12.5),
              ),
            ]),
          ),
          if (status != 'answering')
            FilledButton.icon(
              onPressed: _busy ? null : () => _do('sp_admin_inbox_accept'),
              style: FilledButton.styleFrom(backgroundColor: brand),
              icon: const Icon(Icons.login_rounded, size: 18),
              label: const Text('Accept'),
            ),
          if (status == 'answering')
            FilledButton.icon(
              onPressed: _busy ? null : () => _do('sp_admin_inbox_resolve'),
              style: FilledButton.styleFrom(backgroundColor: brand),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: const Text('Finish / Resolve'),
            ),
        ]),
      ),
      const Divider(height: 1, color: line),
      Expanded(
        child: Container(
          color: pageBg,
          child: _msgs == null
              ? const Center(child: CircularProgressIndicator(color: brand))
              : ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [for (final m in _msgs!) _bubble(m)]),
        ),
      ),
      ReplyAssist(
        controller: _text,
        scope: 'schatzpay',
        chatId: '${o['merchant_id']}',
        brand: brand,
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          IconButton(
            tooltip: 'Send a photo or file',
            onPressed: _busy ? null : _attach,
            icon: const Icon(Icons.attach_file_rounded, color: brand),
          ),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              onSubmitted: (_) => _reply(),
              decoration: field('Reply to ${o['merchant_name']}'),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: _busy ? null : _reply,
            style: IconButton.styleFrom(backgroundColor: brand),
            icon: const Icon(Icons.send_rounded, color: Colors.white),
          ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final all = _rows;
    final q = _search.text.trim().toLowerCase();
    final rows = all
        ?.where((r) => '${r['status'] ?? 'waiting'}' == _tab)
        .where((r) => q.isEmpty || '${r['merchant_name']} ${r['last_body']}'.toLowerCase().contains(q))
        .toList();
    int count(String t) => all?.where((r) => '${r['status'] ?? 'waiting'}' == t).length ?? 0;
    final list = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: field('Search businesses or messages').copyWith(prefixIcon: const Icon(Icons.search_rounded)),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: _busy ? null : _newChat,
          style: FilledButton.styleFrom(backgroundColor: brand),
          icon: const Icon(Icons.edit_square, size: 18),
          label: const Text('New message'),
        ),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, l) in _tabs)
          ChoiceChip(
            label: Text(count(k) > 0 ? '$l (${count(k)})' : l),
            selected: _tab == k,
            onSelected: (_) => setState(() => _tab = k),
          ),
      ]),
      const SizedBox(height: 10),
      if (rows == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
      else if (rows.isEmpty)
        const Empty(Icons.inbox_outlined, 'Nothing here', 'Messages from businesses show here.')
      else
        for (final r in rows)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openThread(r),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _open?['merchant_id'] == r['merchant_id'] ? tint : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['merchant_name']}', style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                    Text(
                        '${r['last_sender'] == 'admin' ? 'You: ' : r['last_sender'] == 'ai' ? 'Assistant: ' : ''}${r['last_body'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: soft, fontSize: 12.5)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(when(r['last_at']), style: const TextStyle(color: soft, fontSize: 11.5)),
                  if (((r['unread'] as num?) ?? 0) > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(10)),
                      child: Text('${r['unread']}',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                ]),
              ]),
            ),
          ),
    ]);
    final wide = MediaQuery.sizeOf(context).width >= 980;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: PageTitle('Merchant inbox', sub: 'Businesses contacting the SchatzPay team')),
        OutlinedButton.icon(
          onPressed: _train,
          icon: const Icon(Icons.smart_toy_outlined, size: 18),
          label: const Text('Train AI'),
        ),
      ]),
      if (!wide)
        CardBox(child: _open == null ? list : SizedBox(height: 600, child: _thread()))
      else
        SizedBox(
          height: (MediaQuery.sizeOf(context).height - 150).clamp(480.0, double.infinity),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 380, child: CardBox(child: SingleChildScrollView(child: list))),
            const SizedBox(width: 16),
            Expanded(child: CardBox(padding: EdgeInsets.zero, child: _thread())),
          ]),
        ),
    ]);
  }
}

class _NewChatDialog extends StatefulWidget {
  const _NewChatDialog();
  @override
  State<_NewChatDialog> createState() => _NewChatDialogState();
}

class _NewChatDialogState extends State<_NewChatDialog> {
  static const _reasons = ['More accounts follow-up', 'Policy or compliance', 'Other'];
  List<Map<String, dynamic>> _all = [];
  Map<String, dynamic>? _pick;
  String _reason = _reasons.first;
  final _q = TextEditingController();
  final _body = TextEditingController();

  @override
  void initState() {
    super.initState();
    sb.rpc('sp_admin_merchants').then((r) {
      if (mounted) setState(() => _all = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    }).catchError((e) {
      if (mounted) toast(context, errText(e), error: true);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final hits = q.isEmpty
        ? const <Map<String, dynamic>>[]
        : _all.where((m) => '${m['business_name']} ${m['owner_account'] ?? ''}'.toLowerCase().contains(q)).take(6).toList();
    return AlertDialog(
      title: const Text('Message a business'),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_pick == null) ...[
            TextField(
              controller: _q,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: field('Search business name').copyWith(prefixIcon: const Icon(Icons.search_rounded)),
            ),
            for (final m in hits)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.storefront_rounded, color: brand),
                title: Text('${m['business_name']}'),
                subtitle: Text('${m['status']}'),
                onTap: () => setState(() => _pick = m),
              ),
          ] else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.storefront_rounded, color: brand),
              title: Text('${_pick!['business_name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
              trailing: TextButton(onPressed: () => setState(() => _pick = null), child: const Text('Change')),
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _reason,
            decoration: field('Reason'),
            items: [for (final r in _reasons) DropdownMenuItem(value: r, child: Text(r))],
            onChanged: (v) => setState(() => _reason = v ?? _reason),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _body,
            minLines: 3,
            maxLines: 6,
            maxLength: 4000,
            onChanged: (_) => setState(() {}),
            decoration: field('Message'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        PrimaryButton(
          'Send',
          _pick == null || _body.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, {
                    'merchant_id': _pick!['id'],
                    'reason': _reason,
                    'body': _body.text.trim(),
                  }),
        ),
      ],
    );
  }
}

class FlagsPage extends StatefulWidget {
  const FlagsPage({super.key});

  @override
  State<FlagsPage> createState() => _FlagsPageState();
}

class _FlagsPageState extends State<FlagsPage> {
  String _tab = 'open';
  List<Map<String, dynamic>>? _rows;
  RealtimeChannel? _ch;
  final _busy = <String>{};

  static const _sources = {
    'support_message': 'Support message',
    'inbox_message': 'Message to SchatzPay',
    'merchant_profile': 'Business profile',
    'merchant_kyc': 'Business document',
    'director_kyc': 'Director upload',
    'payment_description': 'Payment description',
    'payment_fraud': 'Payment pattern',
  };

  @override
  void initState() {
    super.initState();
    _load();
    _ch = sb
        .channel('admin-flags')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'safety_flags', callback: (_) => _load())
        .subscribe();
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sp_admin_flags', params: {'p_status': _tab});
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Future<void> _act(Map<String, dynamic> f, String action) async {
    final id = '${f['id']}';
    if (action == 'delete' &&
        !await confirm(context, 'Delete this content?', 'It is removed for good. This cannot be undone.',
            ok: 'Delete', danger: true)) {
      return;
    }
    if (action == 'suspend' &&
        !await confirm(context, 'Suspend ${f['merchant_name'] ?? 'this business'}?',
            'The business can no longer take payments until an admin approves it again.',
            ok: 'Suspend', danger: true)) {
      return;
    }
    setState(() => _busy.add(id));
    try {
      // A flagged file is removed from storage first, then the record.
      final path = '${f['file_path'] ?? ''}';
      if (action == 'delete' && path.isNotEmpty && !path.startsWith('http') && '${f['bucket'] ?? ''}'.isNotEmpty) {
        await sb.storage.from('${f['bucket']}').remove([path]);
      }
      await sb.rpc('sp_admin_flag_action', params: {'p_flag': id, 'p_action': action});
      if (mounted) {
        toast(context, switch (action) {
          'restore' => 'Restored',
          'dismiss' => 'Dismissed',
          'suspend' => 'Business suspended',
          _ => 'Deleted',
        });
      }
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _openFile(Map<String, dynamic> f) async {
    final path = '${f['file_path'] ?? ''}';
    if (path.isEmpty) return;
    try {
      final url = path.startsWith('http')
          ? path
          : await sb.storage.from('${f['bucket']}').createSignedUrl(path, 300);
      web.window.open(url, '_blank');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Widget _card(Map<String, dynamic> f) {
    final id = '${f['id']}';
    final fraud = f['source'] == 'payment_fraud';
    final status = '${f['status']}';
    final reasons = [for (final r in (f['reasons'] as List? ?? [])) '$r'];
    final busy = _busy.contains(id);
    // Flagged words and images can be deleted any time, also after review.
    final canDelete = !fraud && status != 'deleted';
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(fraud ? Icons.gpp_maybe_outlined : Icons.visibility_off_outlined, color: fraud ? red : brand, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${_sources[f['source']] ?? f['source']}'
              '${(f['field'] ?? '') != '' && !fraud ? ' · ${'${f['field']}'.replaceAll('_', ' ')}' : ''}',
              style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
            ),
          ),
          _Pill(
              status == 'hidden'
                  ? 'Hidden'
                  : status == 'flagged'
                      ? 'Flagged'
                      : status == 'restored'
                          ? 'Restored'
                          : 'Deleted',
              status == 'hidden' || status == 'flagged' ? red : soft),
        ]),
        const SizedBox(height: 6),
        Text(
          [
            if (f['merchant_name'] != null) 'Business: ${f['merchant_name']}${f['merchant_status'] == 'suspended' ? ' (suspended)' : ''}',
            if (f['user_name'] != null) 'By: ${f['user_name']}',
            when(f['created_at']),
            f['detector'] == 'ai' ? 'Found by AI' : 'Found by rules',
          ].join('  ·  '),
          style: const TextStyle(color: soft, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final r in reasons) _Pill(r, red)]),
        if ('${f['excerpt'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: pageBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: line)),
            child: SelectableText('${f['excerpt']}', style: const TextStyle(color: ink, height: 1.35)),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if ('${f['file_path'] ?? ''}'.isNotEmpty)
            OutlinedButton.icon(
                onPressed: () => _openFile(f),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open file')),
          if (canDelete)
            FilledButton.icon(
              onPressed: busy ? null : () => _act(f, 'delete'),
              style: FilledButton.styleFrom(backgroundColor: red),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: Text('${f['file_path'] ?? ''}'.isNotEmpty ? 'Delete file' : 'Delete'),
            ),
          if (_tab == 'open') ...[
            OutlinedButton.icon(
              onPressed: busy ? null : () => _act(f, fraud ? 'dismiss' : 'restore'),
              icon: Icon(fraud ? Icons.check_rounded : Icons.restore_rounded, size: 18),
              label: Text(fraud ? 'Not fraud' : 'Restore'),
            ),
            if (f['merchant_id'] != null && f['merchant_status'] != 'suspended')
              OutlinedButton.icon(
                onPressed: busy ? null : () => _act(f, 'suspend'),
                style: OutlinedButton.styleFrom(foregroundColor: red),
                icon: const Icon(Icons.block_rounded, size: 18),
                label: const Text('Suspend merchant'),
              ),
          ],
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Flags',
          sub: 'Content the safety monitor hid automatically, and suspicious payments. Merchants are not told.'),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'open', label: Text('Needs review')),
          ButtonSegment(value: 'done', label: Text('Reviewed')),
        ],
        selected: {_tab},
        onSelectionChanged: (v) {
          setState(() {
            _tab = v.first;
            _rows = null;
          });
          _load();
        },
      ),
      const SizedBox(height: 14),
      if (rows == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
      else if (rows.isEmpty)
        CardBox(
            child: Empty(Icons.verified_user_outlined, _tab == 'open' ? 'Nothing to review' : 'Nothing reviewed yet',
                'Flagged messages, uploads and payments show here.'))
      else
        for (final f in rows) Padding(padding: const EdgeInsets.only(bottom: 12), child: _card(f)),
    ]);
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}


// ---------------------------------------------------------------------
// TOP MERCHANTS: who earns SchatzPay the most fees.
// ---------------------------------------------------------------------
class TopMerchantsPage extends StatefulWidget {
  const TopMerchantsPage({super.key});

  @override
  State<TopMerchantsPage> createState() => _TopMerchantsPageState();
}

class _TopMerchantsPageState extends State<TopMerchantsPage> {
  String _period = 'month';
  List<Map<String, dynamic>>? _rows;

  static const _periods = [
    ('today', 'Today'),
    ('week', 'This week'),
    ('month', 'This month'),
    ('year', 'This year'),
    ('all', 'All time'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _rows = null);
    try {
      final r = await sb.rpc('sp_admin_top_merchants', params: {'p_period': _period});
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Top merchants',
          sub: 'Ranked by the fees they earn SchatzPay. Spot your best partners, and who has gone quiet.'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (k, l) in _periods)
          ChoiceChip(
            label: Text(l),
            selected: _period == k,
            onSelected: (_) {
              _period = k;
              _load();
            },
          ),
      ]),
      const SizedBox(height: 14),
      CardBox(
        child: rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.emoji_events_outlined, 'No merchants yet', 'Approved merchants show here.')
                : Column(children: [
                    for (final (i, r) in rows.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          SizedBox(
                            width: 34,
                            child: Text('${i + 1}',
                                style: TextStyle(
                                    color: i < 3 ? brand : soft, fontWeight: FontWeight.w900, fontSize: 16)),
                          ),
                          MerchantLogo(url: '${r['logo_url'] ?? ''}', name: '${r['merchant_name'] ?? ''}', size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Flexible(
                                  child: Text('${r['merchant_name']}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                                ),
                                if (r['verified'] == true)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: Icon(Icons.verified_rounded, size: 15, color: brand),
                                  ),
                                if (r['status'] == 'suspended')
                                  const Padding(
                                    padding: EdgeInsets.only(left: 6),
                                    child: Text('Suspended', style: TextStyle(color: red, fontSize: 12)),
                                  ),
                              ]),
                              Text(
                                r['last_paid_at'] == null
                                    ? 'No payments yet'
                                    : 'Last payment ${when(r['last_paid_at'])} · ${r['payments']} payments in this period',
                                style: const TextStyle(color: soft, fontSize: 12.5),
                              ),
                            ]),
                          ),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            SfzAmount(r['fees_sfz'] as num?,
                                style: const TextStyle(color: green, fontWeight: FontWeight.w800, fontSize: 15)),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              const Text('Volume ', style: TextStyle(color: soft, fontSize: 12)),
                              SfzAmount(r['volume_sfz'] as num?, style: const TextStyle(color: soft, fontSize: 12)),
                            ]),
                          ]),
                        ]),
                      ),
                  ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------
// ADMIN AUDIT LOG (Main admins, Directors and Managers)
// ---------------------------------------------------------------------
class AdminAuditPage extends StatefulWidget {
  const AdminAuditPage({super.key});

  @override
  State<AdminAuditPage> createState() => _AdminAuditPageState();
}

class _AdminAuditPageState extends State<AdminAuditPage> {
  List<Map<String, dynamic>>? _rows;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    sb.rpc('sp_admin_audit_list', params: {'p_limit': 500}).then((r) {
      if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    }).catchError((e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  IconData _icon(String a) {
    if (a.startsWith('staff')) return Icons.badge_outlined;
    if (a.startsWith('merchant')) return Icons.storefront_rounded;
    if (a.startsWith('fees')) return Icons.tune_rounded;
    if (a.startsWith('flag')) return Icons.flag_outlined;
    if (a.startsWith('inbox')) return Icons.mark_unread_chat_alt_outlined;
    if (a.startsWith('ai')) return Icons.smart_toy_outlined;
    return Icons.history_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final rows = _rows?.where((r) => q.isEmpty || '${r['actor_name']} ${r['details']} ${r['action']}'.toLowerCase().contains(q)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Audit log', sub: 'Who did what in SchatzPay Admin, with the time and date.'),
      TextField(
        controller: _q,
        onChanged: (_) => setState(() {}),
        decoration: field('Search by person or action').copyWith(prefixIcon: const Icon(Icons.search_rounded)),
      ),
      const SizedBox(height: 12),
      CardBox(
        child: rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.fact_check_outlined, 'Nothing yet', 'Staff changes, approvals, fee changes and more show here.')
                : Column(children: [
                    for (final r in rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(backgroundColor: tint, child: Icon(_icon('${r['action']}'), color: brand, size: 20)),
                        title: Text('${r['details'] ?? r['action']}', style: const TextStyle(color: ink)),
                        subtitle: Text('${r['actor_name'] ?? 'Admin'} · ${when(r['created_at'])}',
                            style: const TextStyle(color: soft, fontSize: 12.5)),
                      ),
                  ]),
      ),
    ]);
  }
}


// ---------------------------------------------------------------------
// HISTORY: money processed and fees earned, by day, week, month or year.
// ---------------------------------------------------------------------
class HistoryCard extends StatefulWidget {
  const HistoryCard({super.key});

  @override
  State<HistoryCard> createState() => _HistoryCardState();
}

class _HistoryCardState extends State<HistoryCard> {
  String _period = 'month';
  List<Map<String, dynamic>>? _rows;
  Map<String, dynamic>? _all;

  static const _periods = [
    ('day', 'Day'),
    ('week', 'Week'),
    ('month', 'Month'),
    ('year', 'Year'),
    ('all', 'All'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _all = null;
    });
    try {
      if (_period == 'all') {
        final r = await sb.rpc('sp_admin_all_time');
        if (mounted) setState(() {
          _all = Map<String, dynamic>.from(r as Map);
          _rows = [];
        });
      } else {
        final r = await sb.rpc('sp_admin_history', params: {'p_period': _period});
        if (mounted) setState(() => _rows = [for (final e in r as List) Map<String, dynamic>.from(e)]);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _rows = []);
        toast(context, errText(e), error: true);
      }
    }
  }

  Widget _tile(String label, num volume, num fees, int count, double share, {bool now = false}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: now ? tint : pageBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: now ? brand.withValues(alpha: 0.35) : line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(label, style: const TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 14.5)),
            ),
            if (now)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(20)),
                child: const Text('So far', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: share.clamp(0.02, 1.0),
              minHeight: 8,
              backgroundColor: line,
              valueColor: const AlwaysStoppedAnimation(brand),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 18, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Processed ', style: TextStyle(color: soft, fontSize: 12.5)),
              SfzAmount(volume, style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 14)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Fees earned ', style: TextStyle(color: soft, fontSize: 12.5)),
              SfzAmount(fees, style: const TextStyle(color: green, fontWeight: FontWeight.w800, fontSize: 14)),
            ]),
            Text('$count payment${count == 1 ? '' : 's'}', style: const TextStyle(color: soft, fontSize: 12.5)),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final maxV = (rows ?? []).fold<num>(0, (a, r) => ((r['volume_sfz'] as num?) ?? 0) > a ? (r['volume_sfz'] as num) : a);
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('History', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
              Text('Money processed and fees earned', style: TextStyle(color: soft, fontSize: 13)),
            ]),
          ),
          Wrap(spacing: 6, children: [
            for (final (k, l) in _periods)
              ChoiceChip(
                label: Text(l),
                selected: _period == k,
                onSelected: (_) {
                  _period = k;
                  _load();
                },
              ),
          ]),
        ]),
        const SizedBox(height: 14),
        if (rows == null)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
        else if (_period == 'all' && _all != null)
          _tile(
            _all!['first_at'] == null ? 'All time' : 'All time (since ${when(_all!['first_at']).split(',').first})',
            (_all!['volume_sfz'] as num?) ?? 0,
            (_all!['fees_sfz'] as num?) ?? 0,
            (_all!['payments'] as num?)?.toInt() ?? 0,
            1,
          )
        else if (rows.isEmpty)
          const Empty(Icons.history_rounded, 'No payments in this range', 'Paid payments show here by period.')
        else
          for (final r in rows)
            _tile(
              '${r['label']}',
              (r['volume_sfz'] as num?) ?? 0,
              (r['fees_sfz'] as num?) ?? 0,
              (r['payments'] as num?)?.toInt() ?? 0,
              maxV > 0 ? ((r['volume_sfz'] as num?) ?? 0) / maxV : 0,
              now: r['current_period'] == true,
            ),
      ]),
    );
  }
}

/// The merchant's own order reference, shown next to the SchatzPay one when it differs.
String _orderRef(Map r) {
  final o = '${r['reference'] ?? ''}';
  if (o.isEmpty || o == '${r['sp_reference'] ?? ''}' || o.startsWith('LINK-') || r['sp_reference'] == null) {
    return '';
  }
  return ' · Order $o';
}
