import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../utils/theme.dart';
import '../../stubs/file_save_stub.dart' if (dart.library.html) '../../stubs/file_save_web.dart';

/// Nom de fichier sûr : CNI_NOM_PRENOM_recto.jpg
String _cniFileName(String name, String side) {
  final s = name.trim().replaceAll(RegExp(r'[^A-Za-z0-9À-ÿ]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return 'CNI_${s.isEmpty ? 'client' : s}_$side.jpg';
}

/// Onglet admin « CNI » : profils clients et vendeurs avec recto/verso.
/// Les photos sont lues dans Storage avec les droits de l'admin connecté.
/// Aucun lien public n'est créé ni enregistré.
class _Person {
  final String uid, name, email, phone, role, status;
  final bool recto, verso;
  const _Person({
    required this.uid, required this.name, required this.email, required this.phone,
    required this.role, required this.status, required this.recto, required this.verso,
  });
  bool get complete => recto && verso;
  bool get any => recto || verso;
}

_Person _person(QueryDocumentSnapshot d, String role) {
  final m = d.data() as Map<String, dynamic>;
  return _Person(
    uid: d.id,
    name: '${m['name'] ?? m['shopName'] ?? 'Sans nom'}',
    email: '${m['email'] ?? ''}',
    phone: '${m['phone'] ?? ''}',
    role: role,
    status: '${m['planStatus'] ?? 'pending'}',
    recto: m['cniRecto'] == true,
    verso: m['cniVerso'] == true,
  );
}

class CniAdminTab extends StatefulWidget {
  const CniAdminTab({super.key});
  @override
  State<CniAdminTab> createState() => _CniAdminTabState();
}

class _CniAdminTabState extends State<CniAdminTab> {
  final _search = TextEditingController();
  int _filter = 0; // 0 tous, 1 complète, 2 manquante

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, us) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('vendeurs').snapshots(),
          builder: (context, vs) {
            if (us.hasError || vs.hasError) {
              return const Center(child: Text('Erreur de chargement des profils.', style: TextStyle(color: EgcColors.err)));
            }
            if (!us.hasData || !vs.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            // Une personne présente dans les deux collections n'apparaît qu'une fois
            final usDocs = us.data!.docs.where((d) => (d.data() as Map)['planStatus'] != null).toList();
            final vsDocs = vs.data!.docs.where((d) => (d.data() as Map)['planStatus'] != null).toList();
            final vendeurIds = {for (final d in vsDocs) d.id};
            final userIds = {for (final d in usDocs) d.id};
            final vendeursParId = {for (final d in vsDocs) d.id: _person(d, 'Vendeur')};
            final all = <_Person>[
              ...usDocs.map((d) {
                final p = _person(d, vendeurIds.contains(d.id) ? 'Client + Vendeur' : 'Client');
                final v = vendeursParId[d.id];
                if (v == null) return p;
                return _Person(
                  uid: p.uid, name: p.name, email: p.email, phone: p.phone,
                  role: p.role, status: p.status,
                  recto: p.recto || v.recto, verso: p.verso || v.verso,
                );
              }),
              ...vsDocs.where((d) => !userIds.contains(d.id)).map((d) => _person(d, 'Vendeur')),
            ];
            final q = _search.text.trim().toLowerCase();
            var list = all.where((p) {
              if (_filter == 1 && !p.complete) return false;
              if (_filter == 2 && p.complete) return false;
              if (q.isEmpty) return true;
              return p.name.toLowerCase().contains(q) ||
                  p.email.toLowerCase().contains(q) ||
                  p.phone.contains(q);
            }).toList();
            list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            final done = all.where((p) => p.complete).length;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Rechercher un nom, un e-mail, un téléphone',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 8, children: [
                  ChoiceChip(label: Text('Tous (${all.length})'), selected: _filter == 0, onSelected: (_) => setState(() => _filter = 0)),
                  ChoiceChip(label: Text('CNI complète ($done)'), selected: _filter == 1, onSelected: (_) => setState(() => _filter = 1)),
                  ChoiceChip(label: Text('CNI manquante (${all.length - done})'), selected: _filter == 2, onSelected: (_) => setState(() => _filter = 2)),
                ]),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Aucun profil.', style: TextStyle(color: EgcColors.ink3)))
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _PersonCard(key: ValueKey('${list[i].role}-${list[i].uid}'), p: list[i]),
                      ),
              ),
            ]);
          },
        );
      },
    );
  }
}

class _PersonCard extends StatefulWidget {
  final _Person p;
  const _PersonCard({super.key, required this.p});
  @override
  State<_PersonCard> createState() => _PersonCardState();
}

class _PersonCardState extends State<_PersonCard> {
  bool _open = false;
  bool _saving = false;

  /// Télécharge le recto puis le verso (fichiers JPEG) depuis Storage
  Future<void> _downloadBoth(BuildContext context, _Person p) async {
    if (_saving) return;
    setState(() => _saving = true);
    var n = 0;
    try {
      for (final side in const ['recto', 'verso']) {
        try {
          final data = await FirebaseStorage.instance.ref('cni/${p.uid}/$side.jpg').getData(5 * 1024 * 1024);
          if (data != null && await saveBytes(data, _cniFileName(p.name, side), 'image/jpeg')) n++;
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!context.mounted) return;
    final msg = n == 2 ? 'Recto et verso téléchargés.' : n == 1 ? 'Un seul fichier téléchargé : l\'autre photo est absente.' : 'Téléchargement impossible (disponible sur la version web).';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final statusLabel = {'pending': 'En attente', 'active': 'Actif', 'suspended': 'Suspendu'}[p.status] ?? p.status;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: EgcColors.bg2,
        borderRadius: EgcRadius.mdBorder,
        border: Border.all(color: EgcColors.line, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink))),
          Text('${p.role} · $statusLabel', style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
        ]),
        if (p.email.isNotEmpty) Text(p.email, style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
        if (p.phone.isNotEmpty) Text(p.phone, style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
        const SizedBox(height: 6),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: p.complete ? EgcColors.okBg : const Color(0xFFFEE2E2),
              borderRadius: EgcRadius.pill,
              border: Border.all(color: p.complete ? EgcColors.ok : EgcColors.err),
            ),
            child: Text(
              p.complete ? 'CNI vérifiée ✓' : (p.any ? 'CNI incomplète ⚠️' : 'CNI manquante ⚠️'),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.complete ? EgcColors.ok : EgcColors.err),
            ),
          ),
          const Spacer(),
          if (p.any)
            TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(_open ? Icons.expand_less : Icons.credit_card, size: 16),
              label: Text(_open ? 'Masquer' : 'Voir la CNI'),
            ),
        ]),
        if (_open && p.any) ...[
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _Thumb(uid: p.uid, label: 'Recto', file: 'recto.jpg', name: p.name)),
            const SizedBox(width: 8),
            Expanded(child: _Thumb(uid: p.uid, label: 'Verso', file: 'verso.jpg', name: p.name)),
          ]),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: _saving ? null : () => _downloadBoth(context, p),
            icon: const Icon(Icons.download, size: 16),
            label: Text(_saving ? 'Téléchargement…' : 'Télécharger recto + verso'),
          )),
        ],
      ]),
    );
  }
}

class _Thumb extends StatefulWidget {
  final String uid, label, file, name;
  const _Thumb({required this.uid, required this.label, required this.file, required this.name});
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final Future<Uint8List> _future = _load();

  Future<Uint8List> _load() async {
    final data = await FirebaseStorage.instance.ref('cni/${widget.uid}/${widget.file}').getData(5 * 1024 * 1024);
    if (data == null) throw Exception('vide');
    return data;
  }

  Future<void> _save(BuildContext context, Uint8List bytes) async {
    final side = widget.file.replaceAll('.jpg', '');
    final ok = await saveBytes(bytes, _cniFileName(widget.name, side), 'image/jpeg');
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Fichier téléchargé.' : 'Le téléchargement est disponible sur la version web.')));
  }

  String _message(Object? e) {
    if (e is FirebaseException) {
      if (e.code == 'object-not-found') return 'Aucune photo enregistrée.';
      if (e.code == 'unauthorized' || e.code == 'permission-denied') {
        return 'Accès refusé : seul le compte direction peut voir les CNI.';
      }
    }
    return 'Photo impossible à charger.';
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: EgcColors.ink)),
      const SizedBox(height: 4),
      FutureBuilder<Uint8List>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(height: 90, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
          }
          if (snap.hasError || snap.data == null) {
            return Text(_message(snap.error), style: const TextStyle(fontSize: 11, color: EgcColors.err));
          }
          final bytes = snap.data!;
          return GestureDetector(
            onTap: () => showDialog(
              context: context,
              builder: (_) => Dialog(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('${widget.name} — ${widget.label}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  Flexible(child: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain))),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    TextButton.icon(onPressed: () => _save(context, bytes), icon: const Icon(Icons.download, size: 16), label: const Text('Télécharger')),
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fermer')),
                  ]),
                ]),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes, width: double.infinity, height: 110, fit: BoxFit.cover),
            ),
          );
        },
      ),
    ]);
  }
}
