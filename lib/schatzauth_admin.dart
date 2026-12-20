import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'data.dart';
import 'ui.dart';

/// SchatzAuth plans and the extra-credit pack (Finance and Main admins).
class SchatzAuthAdminPage extends StatefulWidget {
  const SchatzAuthAdminPage({super.key});

  @override
  State<SchatzAuthAdminPage> createState() => _SchatzAuthAdminPageState();
}

class _SchatzAuthAdminPageState extends State<SchatzAuthAdminPage> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sa_admin_get');
      if (mounted) setState(() => _d = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  Future<void> _editPlan([Map<String, dynamic>? p]) async {
    final name = TextEditingController(text: '${p?['name'] ?? ''}');
    final price = TextEditingController(text: p == null ? '' : '${p['price_ngn']}');
    final credits = TextEditingController(text: p == null ? '' : '${p['credits']}');
    final sort = TextEditingController(text: '${p?['sort'] ?? 0}');
    var active = p?['active'] != false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(p == null ? 'New plan' : 'Edit plan'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: field('Name', hint: 'Starter')),
              const SizedBox(height: 10),
              TextField(controller: price, keyboardType: TextInputType.number, decoration: field('Price (NGN) per month')),
              const SizedBox(height: 10),
              TextField(controller: credits, keyboardType: TextInputType.number, decoration: field('Credits (codes) per month')),
              const SizedBox(height: 10),
              TextField(controller: sort, keyboardType: TextInputType.number, decoration: field('Order on the page')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                onChanged: (v) => set(() => active = v),
                title: const Text('Offered to businesses'),
              ),
              if (err != null) Text(err!, style: const TextStyle(color: red)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await sb.rpc('sa_admin_plan_save', params: {
                    'p_id': p?['id'],
                    'p_name': name.text.trim(),
                    'p_price_ngn': num.tryParse(price.text.replaceAll(',', '')),
                    'p_credits': int.tryParse(credits.text.replaceAll(',', '')),
                    'p_active': active,
                    'p_sort': int.tryParse(sort.text) ?? 0,
                  });
                  if (c.mounted) Navigator.pop(c);
                } catch (e) {
                  set(() => err = errText(e));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    _load();
  }

  Future<void> _editExtra() async {
    final s = Map<String, dynamic>.from(_d!['settings'] as Map? ?? {});
    final price = TextEditingController(text: '${s['extra_price_ngn'] ?? 2000}');
    final credits = TextEditingController(text: '${s['extra_credits'] ?? 250}');
    final minLeft = TextEditingController(text: '${s['extra_min_left'] ?? 20}');
    String? err;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Extra credit pack'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: price, keyboardType: TextInputType.number, decoration: field('Price (NGN)')),
              const SizedBox(height: 10),
              TextField(controller: credits, keyboardType: TextInputType.number, decoration: field('Credits in the pack')),
              const SizedBox(height: 10),
              TextField(
                controller: minLeft,
                keyboardType: TextInputType.number,
                decoration: field('Can buy when extra credits are below'),
              ),
              if (err != null) Text(err!, style: const TextStyle(color: red)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await sb.rpc('sa_admin_extra_save', params: {
                    'p_price_ngn': num.tryParse(price.text.replaceAll(',', '')),
                    'p_credits': int.tryParse(credits.text.replaceAll(',', '')),
                    'p_min_left': int.tryParse(minLeft.text),
                  });
                  if (c.mounted) Navigator.pop(c);
                } catch (e) {
                  set(() => err = errText(e));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final f = NumberFormat('#,##0');
    // The admin shell already scrolls each page, so use a plain Column.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageTitle('SchatzAuth',
          sub: 'Plans businesses buy to send verification codes in SchatzApp.',
          action: _d == null ? null : PrimaryButton('New plan', () => _editPlan(), icon: Icons.add_rounded)),
      if (_d == null && _error == null)
        const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: brand)))
      else if (_d == null)
        Text(_error!, style: const TextStyle(color: red))
      else ...[
        Text('${f.format(_d!['businesses'] ?? 0)} businesses on a plan this month · '
            '${f.format(_d!['codes_this_month'] ?? 0)} codes sent',
            style: const TextStyle(color: soft)),
        const SizedBox(height: 14),
        for (final x in (_d!['plans'] as List? ?? []))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CardBox(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['name']}', style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('${naira(x['price_ngn'] as num?)} · ${f.format(x['credits'])} credits a month'
                        '${x['active'] == true ? '' : ' · hidden'}',
                        style: const TextStyle(color: soft)),
                  ]),
                ),
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined, color: brand),
                  onPressed: () => _editPlan(Map<String, dynamic>.from(x as Map)),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 10),
        CardBox(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Extra credit pack', style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
                Text(
                  '${naira((_d!['settings']?['extra_price_ngn']) as num?)} for '
                  '${_d!['settings']?['extra_credits']} credits · never expire · '
                  'buyable below ${_d!['settings']?['extra_min_left']} left',
                  style: const TextStyle(color: soft),
                ),
              ]),
            ),
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined, color: brand),
              onPressed: _editExtra,
            ),
          ]),
        ),
      ],
    ]);
  }
}
