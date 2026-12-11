import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../utils/theme.dart';
import '../../utils/helpers.dart';

/// Onglet admin « RDV » : rendez-vous experts regroupés par boutique, date et créneau.
/// Lecture seule : aucune donnée n'est modifiée ici.
class _Art {
  final String id, name, status;
  final double price;
  final int qty;
  final bool hasImg;
  const _Art({required this.id, required this.name, required this.status, required this.price, required this.qty, required this.hasImg});
}

class _Rdv {
  final String key, vendeurId, dateStr, slot;
  String shop, vendorName, phone, city, address;
  final DateTime? date;
  final List<_Art> arts = [];
  _Rdv({required this.key, required this.vendeurId, required this.dateStr, required this.slot, required this.date,
    required this.shop, required this.vendorName, required this.phone, required this.city, required this.address});

  double get total => arts.fold(0.0, (s, a) => s + a.price * a.qty);

  /// 0 = à photographier, 1 = en cours, 2 = terminé
  int get state {
    final r = arts.where((a) => a.status != 'rejected').toList();
    if (r.isEmpty) return 2;
    if (r.every((a) => a.status == 'published')) return 2;
    if (r.any((a) => a.hasImg || a.status == 'published')) return 1;
    return 0;
  }

  int? get diff {
    final d = date;
    if (d == null) return null;
    final n = DateTime.now();
    return d.difference(DateTime(n.year, n.month, n.day)).inDays;
  }
}

DateTime? _parseDate(String s) {
  final p = s.split('/');
  if (p.length != 3) return null;
  final d = int.tryParse(p[0]), m = int.tryParse(p[1]), y = int.tryParse(p[2]);
  if (d == null || m == null || y == null) return null;
  return DateTime(y, m, d);
}

const _jours = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

class RdvAdminTab extends StatefulWidget {
  const RdvAdminTab({super.key});
  @override
  State<RdvAdminTab> createState() => _RdvAdminTabState();
}

class _RdvAdminTabState extends State<RdvAdminTab> {
  final _search = TextEditingController();
  int _filter = 0; // 0 à traiter, 1 aujourd'hui, 2 en retard, 3 terminés, 4 tous

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Rdv> _build(QuerySnapshot arts, QuerySnapshot vends) {
    final vmap = <String, Map<String, dynamic>>{};
    for (final v in vends.docs) {
      vmap[v.id] = v.data() as Map<String, dynamic>;
    }
    final groups = <String, _Rdv>{};
    for (final d in arts.docs) {
      final m = d.data() as Map<String, dynamic>;
      final dateStr = '${m['rdvDate'] ?? ''}';
      if (dateStr.isEmpty) continue;
      final vid = '${m['vendeurId'] ?? ''}';
      final slot = '${m['rdvSlot'] ?? ''}';
      final key = '$vid|$dateStr|$slot';
      final v = vmap[vid] ?? const <String, dynamic>{};
      final shopV = '${v['shopName'] ?? ''}'.trim();
      final g = groups.putIfAbsent(key, () => _Rdv(
        key: key, vendeurId: vid, dateStr: dateStr, slot: slot, date: _parseDate(dateStr),
        shop: shopV.isNotEmpty ? shopV : '${m['shopName'] ?? 'Boutique inconnue'}',
        vendorName: '${v['name'] ?? m['vendeurName'] ?? ''}',
        phone: '${v['phone'] ?? ''}',
        city: '${v['city'] ?? m['vendeurCity'] ?? ''}',
        address: '${m['address'] ?? ''}',
      ));
      final img = '${m['imageUrl'] ?? ''}';
      g.arts.add(_Art(
        id: d.id,
        name: '${m['name'] ?? ''}',
        status: '${m['status'] ?? 'pending'}',
        price: (m['price'] is num) ? (m['price'] as num).toDouble() : 0.0,
        qty: (m['qty'] is num) ? (m['qty'] as num).toInt() : 1,
        hasImg: img.isNotEmpty,
      ));
    }
    return groups.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('articles').snapshots(),
      builder: (context, as) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('vendeurs').snapshots(),
          builder: (context, vs) {
            if (as.hasError || vs.hasError) {
              return const Center(child: Text('Erreur de chargement des rendez-vous.', style: TextStyle(color: EgcColors.err)));
            }
            if (!as.hasData || !vs.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = _build(as.data!, vs.data!);
            final q = _search.text.trim().toLowerCase();
            final todo = all.where((r) => r.state != 2).length;
            final today = all.where((r) => r.state != 2 && r.diff == 0).length;
            final late = all.where((r) => r.state != 2 && (r.diff ?? 0) < 0).length;
            final done = all.where((r) => r.state == 2).length;
            var list = all.where((r) {
              if (_filter == 0 && r.state == 2) return false;
              if (_filter == 1 && !(r.state != 2 && r.diff == 0)) return false;
              if (_filter == 2 && !(r.state != 2 && (r.diff ?? 0) < 0)) return false;
              if (_filter == 3 && r.state != 2) return false;
              if (q.isEmpty) return true;
              return r.shop.toLowerCase().contains(q) || r.vendorName.toLowerCase().contains(q) ||
                  r.phone.contains(q) || r.city.toLowerCase().contains(q);
            }).toList();
            list.sort((a, b) {
              final da = a.date ?? DateTime(2100), db = b.date ?? DateTime(2100);
              final c = _filter == 3 ? db.compareTo(da) : da.compareTo(db);
              return c != 0 ? c : a.slot.compareTo(b.slot);
            });
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Rechercher une boutique, un vendeur, une ville',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 8, children: [
                  ChoiceChip(label: Text('À traiter ($todo)'), selected: _filter == 0, onSelected: (_) => setState(() => _filter = 0)),
                  ChoiceChip(label: Text('Aujourd\'hui ($today)'), selected: _filter == 1, onSelected: (_) => setState(() => _filter = 1)),
                  ChoiceChip(label: Text('En retard ($late)'), selected: _filter == 2, onSelected: (_) => setState(() => _filter = 2)),
                  ChoiceChip(label: Text('Terminés ($done)'), selected: _filter == 3, onSelected: (_) => setState(() => _filter = 3)),
                  ChoiceChip(label: Text('Tous (${all.length})'), selected: _filter == 4, onSelected: (_) => setState(() => _filter = 4)),
                ]),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Aucun rendez-vous.', style: TextStyle(color: EgcColors.ink3)))
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _RdvCard(key: ValueKey(list[i].key), r: list[i]),
                      ),
              ),
            ]);
          },
        );
      },
    );
  }
}

/// Lien Maps : lien exact s'il existe, sinon coordonnées, sinon recherche par adresse
Uri _mapsUri(_Rdv r) {
  final a = r.address;
  final link = RegExp(r'https?://[^\s]+').firstMatch(a);
  if (link != null) return Uri.parse(link.group(0)!);
  final c = RegExp(r'(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)').firstMatch(a);
  if (c != null) return Uri.https('www.google.com', '/maps', {'q': '${c.group(1)},${c.group(2)}'});
  final q = a.split('\n').map((l) => l.contains(' : ') ? l.substring(l.indexOf(' : ') + 3) : l).where((s) => s.trim().isNotEmpty).join(', ');
  return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '$q ${r.city}'.trim()});
}

class _RdvCard extends StatelessWidget {
  final _Rdv r;
  const _RdvCard({super.key, required this.r});

  Future<void> _open(BuildContext c, Uri u) async {
    try {
      final ok = await launchUrl(u, mode: LaunchMode.externalApplication);
      if (!ok && c.mounted) showSnack(c, 'Impossible d\'ouvrir ce lien', isError: true);
    } catch (_) {
      if (c.mounted) showSnack(c, 'Impossible d\'ouvrir ce lien', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = r.date;
    final diff = r.diff;
    final st = r.state;
    String badge;
    Color badgeColor;
    if (st == 2) {
      badge = 'Terminé'; badgeColor = EgcColors.ok;
    } else if (diff == null) {
      badge = 'Date à vérifier'; badgeColor = EgcColors.gold;
    } else if (diff < 0) {
      badge = 'En retard de ${-diff} j'; badgeColor = EgcColors.err;
    } else if (diff == 0) {
      badge = 'Aujourd\'hui'; badgeColor = EgcColors.gold;
    } else if (diff == 1) {
      badge = 'Demain'; badgeColor = EgcColors.primary;
    } else {
      badge = 'Dans $diff jours'; badgeColor = EgcColors.ink3;
    }
    final stateLabel = st == 0 ? '📸 À photographier' : st == 1 ? '🖼️ Images en cours' : '✅ Tout publié';
    final dateLabel = d == null ? r.dateStr : '${_jours[d.weekday - 1]} ${r.dateStr}';
    final digits = r.phone.replaceAll(RegExp(r'[^0-9]'), '');
    final n = r.arts.length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: EgcColors.bg2,
        borderRadius: EgcRadius.mdBorder,
        border: Border.all(color: badgeColor.withOpacity(0.55), width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.event, size: 16, color: EgcColors.ink3),
          const SizedBox(width: 6),
          Expanded(child: Text('$dateLabel · ${r.slot}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EgcColors.ink2))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: badgeColor.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
            child: Text(badge, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: badgeColor)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(r.shop, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: EgcColors.ink)),
        if (r.vendorName.isNotEmpty || r.city.isNotEmpty)
          Text([r.vendorName, r.city].where((s) => s.isNotEmpty).join(' · '), style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
        if (r.phone.isNotEmpty) Text('📞 ${r.phone}', style: const TextStyle(fontSize: 12, color: EgcColors.ink2)),
        if (r.address.isNotEmpty) Text('📍 ${r.address}', style: const TextStyle(fontSize: 12, color: EgcColors.ink2)),
        const SizedBox(height: 8),
        Text('$n article${n > 1 ? 's' : ''} · ${fmtPrice(r.total)} · $stateLabel', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EgcColors.ink)),
        const SizedBox(height: 6),
        ...List.generate(n, (i) {
          final a = r.arts[i];
          final IconData ic = a.status == 'published' ? Icons.check_circle : a.status == 'rejected' ? Icons.cancel : a.hasImg ? Icons.image_outlined : Icons.photo_camera_outlined;
          final Color col = a.status == 'published' ? EgcColors.ok : a.status == 'rejected' ? EgcColors.err : a.hasImg ? EgcColors.primary : EgcColors.gold;
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(children: [
              Icon(ic, size: 15, color: col),
              const SizedBox(width: 6),
              Expanded(child: Text('${i + 1}. ${a.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: EgcColors.ink))),
              Text('${fmtPrice(a.price)} · ×${a.qty}', style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
            ]),
          );
        }),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (r.phone.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _open(context, Uri(scheme: 'tel', path: r.phone.replaceAll(' ', ''))),
              icon: const Icon(Icons.call, size: 16), label: const Text('Appeler'),
            ),
          if (digits.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _open(context, Uri.parse('https://wa.me/$digits')),
              icon: const Icon(Icons.chat, size: 16), label: const Text('WhatsApp'),
            ),
          if (r.address.isNotEmpty || r.city.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _open(context, _mapsUri(r)),
              icon: const Icon(Icons.map_outlined, size: 16), label: const Text('Maps'),
            ),
        ]),
      ]),
    );
  }
}
