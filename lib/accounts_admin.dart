// Merchant accounts (MP numbers): requests for more accounts, and
// suspending or reactivating an account. History is never deleted.
import 'package:flutter/material.dart';

import 'data.dart';
import 'ui.dart';

class AccountsAdminPage extends StatefulWidget {
  const AccountsAdminPage({super.key});
  @override
  State<AccountsAdminPage> createState() => _AccountsAdminPageState();
}

class _AccountsAdminPageState extends State<AccountsAdminPage> {
  String _tab = 'pending';
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _accounts = [];
  final _q = TextEditingController();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await Future.wait([
        sb.rpc('sp_admin_account_requests', params: {'p_status': _tab}),
        sb.rpc('sp_admin_accounts', params: {'p_q': _q.text.trim()}),
      ]);
      if (!mounted) return;
      setState(() {
        _requests = [for (final x in r[0] as List) Map<String, dynamic>.from(x as Map)];
        _accounts = [for (final x in r[1] as List) Map<String, dynamic>.from(x as Map)];
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _decide(Map r, bool approve) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(approve ? 'Approve ${r['requested']} more accounts?' : 'Decline request?'),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: note,
              maxLines: 3,
              decoration: field('Note to keep on record (optional)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          PrimaryButton(approve ? 'Approve' : 'Decline', () => Navigator.pop(c, true), danger: !approve),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await sb.rpc('sp_admin_decide_account_request',
          params: {'p_id': r['id'], 'p_approve': approve, 'p_note': note.text.trim()});
      if (mounted) toast(context, approve ? 'Approved' : 'Declined');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _setStatus(Map a, String status) async {
    try {
      await sb.rpc('sp_admin_set_account_status', params: {'p_account': a['id'], 'p_status': status});
      if (mounted) toast(context, status == 'active' ? 'Account reactivated' : 'Account suspended');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Merchant accounts',
          sub: 'Requests for more than the default 8 accounts, and suspending accounts.'),
      if (_error != null) Text(_error!, style: const TextStyle(color: red)),
      const Text('Requests for more accounts',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final t in ['pending', 'approved', 'declined', 'all'])
          ChoiceChip(
            label: Text(t[0].toUpperCase() + t.substring(1)),
            selected: _tab == t,
            onSelected: (_) {
              setState(() => _tab = t);
              _load();
            },
          ),
      ]),
      const SizedBox(height: 10),
      if (_loading) const LinearProgressIndicator(),
      if (!_loading && _requests.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('No requests here.', style: TextStyle(color: soft)),
        ),
      for (final r in _requests)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CardBox(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text('${r['merchant_name']}',
                      style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                StatusChip('${r['status']}'),
              ]),
              const SizedBox(height: 6),
              Text('Asks for ${r['requested']} more · has ${r['accounts']} of ${r['account_limit']} · ${when(r['created_at'])}',
                  style: const TextStyle(color: soft)),
              const SizedBox(height: 6),
              Row(children: [
                Icon(r['eligible'] == true ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                    color: r['eligible'] == true ? green : red, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      r['eligible'] == true
                          ? 'Meets the €1,000 rule: all accounts active and each received at least €1,000.'
                          : 'Does not meet the €1,000 rule yet. Ask for more details before approving.',
                      style: TextStyle(color: r['eligible'] == true ? green : red, fontSize: 13)),
                ),
              ]),
              const SizedBox(height: 8),
              Text('Reason: ${r['reason']}', style: const TextStyle(color: ink)),
              if ('${r['admin_note'] ?? ''}'.isNotEmpty)
                Text('Note: ${r['admin_note']}', style: const TextStyle(color: soft)),
              if (r['status'] == 'pending') ...[
                const SizedBox(height: 10),
                Wrap(spacing: 8, children: [
                  PrimaryButton('Approve', () => _decide(r, true), icon: Icons.check_rounded),
                  OutlinedButton(onPressed: () => _decide(r, false), child: const Text('Decline')),
                ]),
              ],
            ]),
          ),
        ),
      const SizedBox(height: 18),
      const Text('All accounts',
          style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 8),
      SizedBox(
        width: 420,
        child: TextField(
          controller: _q,
          onSubmitted: (_) => _load(),
          decoration: field('Search number, business or alias', icon: Icons.search_rounded),
        ),
      ),
      const SizedBox(height: 10),
      for (final a in _accounts)
        CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${a['merchant_name']}${'${a['alias'] ?? ''}'.trim().isEmpty ? '' : ' ${a['alias']}'}',
                    style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                SelectableText('${a['account_number']} · ${when(a['created_at'])}',
                    style: const TextStyle(color: soft)),
                Text(
                    'Received €${_eur(a['received_eur'])} this period · resets ${when(a['period_end'])}'
                    ' · all time €${_eur(a['received_total_eur'])}',
                    style: const TextStyle(color: soft, fontSize: 12.5)),
              ]),
            ),
            StatusChip(a['status'] == 'active'
                ? 'active'
                : a['suspended_by_admin'] == true
                    ? 'suspended'
                    : 'inactive'),
            const SizedBox(width: 8),
            a['status'] == 'active'
                ? OutlinedButton(
                    onPressed: () => _setStatus(a, 'suspended'),
                    child: const Text('Suspend', style: TextStyle(color: red)))
                : OutlinedButton(
                    onPressed: () => _setStatus(a, 'active'), child: const Text('Reactivate')),
          ]),
        ),
    ]);
  }
}

/// 1234.5 -> 1,234.50
String _eur(dynamic v) {
  final n = (v is num ? v : num.tryParse('$v') ?? 0).toDouble();
  final parts = n.toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '$whole.${parts[1]}';
}
