import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../services/firestore_service.dart';
import '../../services/auth_service.dart';
import '../../utils/theme.dart';
import '../../utils/helpers.dart';
import '../../widgets/egc_button.dart';
import '../../widgets/egc_text_field.dart';
import 'package:url_launcher/url_launcher.dart';

class VendorAddArticleScreen extends ConsumerStatefulWidget {
  const VendorAddArticleScreen({super.key});
  @override
  ConsumerState<VendorAddArticleScreen> createState() => _VendorAddArticleScreenState();
}

class _VendorAddArticleScreenState extends ConsumerState<VendorAddArticleScreen> {
  final _form    = GlobalKey<FormState>();
  final _rdvForm = GlobalKey<FormState>();
  final _nameC  = TextEditingController();
  final _descC  = TextEditingController();
  final _priceC = TextEditingController();
  final _qtyC   = TextEditingController(text: '1');
  final _communeC  = TextEditingController();
  final _quartierC = TextEditingController();
  final _repereC   = TextEditingController();
  final _mapsC     = TextEditingController();
  String? _category, _state, _rdvDate, _rdvSlot;
  bool _loading = false;

  // Liste d'articles préparés pour un même rendez-vous
  final List<Map<String, dynamic>> _items = [];
  static const int _maxLot = 20;

  final _slots = ['08h-10h', '10h-12h', '14h-16h', '16h-18h'];
  final _rdvDays = List.generate(14, (i) {
    final d = DateTime.now().add(Duration(days: i + 1));
    return '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
  });

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  /// Préremplit la commune avec la ville du vendeur
  Future<void> _prefill() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final u = await AuthService().userStream(uid).first;
      final c = (u?.city ?? '').trim();
      if (mounted && c.isNotEmpty && _communeC.text.isEmpty) setState(() => _communeC.text = c);
    } catch (_) {}
  }

  @override
  void dispose() { _nameC.dispose(); _descC.dispose(); _priceC.dispose(); _qtyC.dispose(); _communeC.dispose(); _quartierC.dispose(); _repereC.dispose(); _mapsC.dispose(); super.dispose(); }

  /// Texte d'adresse enregistré dans le champ « address » de l'article
  String _addressText() {
    final l = <String>[
      'Commune : ${_communeC.text.trim()}',
      'Quartier / rue : ${_quartierC.text.trim()}',
      'Repère : ${_repereC.text.trim()}',
    ];
    final m = _mapsC.text.trim();
    if (m.isNotEmpty) l.add('Position : $m');
    return l.join('\n');
  }

  String? _validPosition(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final lien = RegExp(r'^https?://\S+$').hasMatch(t);
    final coord = RegExp(r'^-?\d{1,3}\.\d+\s*,\s*-?\d{1,3}\.\d+$').hasMatch(t);
    if (lien || coord) return null;
    return 'Collez le lien complet (https://…) ou les coordonnées (ex : 5.3600, -4.0083)';
  }

  void _clearProduct() {
    _nameC.clear(); _descC.clear(); _priceC.clear(); _qtyC.text = '1';
  }

  /// Ajoute l'article du formulaire à la liste. Retourne true si ajouté.
  bool _addToList() {
    if (!_form.currentState!.validate()) return false;
    if (_category == null) { showSnack(context, 'Choisissez une catégorie', isError: true); return false; }
    if (_state == null) { showSnack(context, 'Indiquez l\'état', isError: true); return false; }
    if (_items.length >= _maxLot) { showSnack(context, 'Maximum $_maxLot articles par rendez-vous. Soumettez cette liste puis recommencez.', isError: true); return false; }
    final price = double.tryParse(_priceC.text.replaceAll(' ', ''));
    final qty = int.tryParse(_qtyC.text);
    if (price == null || price <= 0) { showSnack(context, 'Prix invalide', isError: true); return false; }
    if (qty == null || qty < 1) { showSnack(context, 'Quantité invalide', isError: true); return false; }
    setState(() {
      _items.add({
        'name': _nameC.text.trim(),
        'category': _category,
        'description': _descC.text.trim(),
        'state': _state,
        'price': price,
        'qty': qty,
      });
      _clearProduct();
    });
    return true;
  }

  void _editItem(int i) {
    final it = _items[i];
    setState(() {
      _nameC.text = it['name'] as String;
      _descC.text = it['description'] as String;
      _priceC.text = (it['price'] as double).round().toString();
      _qtyC.text = (it['qty'] as int).toString();
      _category = it['category'] as String?;
      _state = it['state'] as String?;
      _items.removeAt(i);
    });
  }

  Future<void> _submit() async {
    // Un article rempli mais pas encore ajouté : on l'ajoute d'abord
    if (_nameC.text.trim().isNotEmpty) {
      if (!_addToList()) return;
    }
    if (_items.isEmpty) { showSnack(context, 'Ajoutez au moins un article', isError: true); return; }
    if (_rdvDate == null || _rdvSlot == null) { showSnack(context, 'Réservez un créneau expert', isError: true); return; }
    if (!_rdvForm.currentState!.validate()) return;
    setState(() => _loading = true);
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final userData = await AuthService().userStream(uid).first;
    // Nom de la boutique : fiche vendeur en priorité
    String shop = userData?.name ?? '';
    try {
      final v = await FirebaseFirestore.instance.collection('vendeurs').doc(uid).get();
      final s = (v.data()?['shopName'] ?? '').toString().trim();
      if (s.isNotEmpty) shop = s;
    } catch (_) {}
    final envoyes = <Map<String, dynamic>>[];
    String? erreur;
    for (final it in List<Map<String, dynamic>>.from(_items)) {
      try {
        await FirestoreService().submitArticle({
          'vendeurId': uid,
          'vendeurName': userData?.name ?? '',
          'shopName': shop,
          'vendeurCity': userData?.city ?? '',
          'name': it['name'],
          'category': it['category'],
          'description': it['description'],
          'state': it['state'],
          'price': it['price'],
          'qty': it['qty'],
          'rdvDate': _rdvDate,
          'rdvSlot': _rdvSlot,
          'address': _addressText(),
          'cashback': 3,
        });
        envoyes.add(it);
      } catch (e) {
        erreur = '$e';
        break;
      }
    }
    if (!mounted) return;
    setState(() { _items.removeWhere((x) => envoyes.contains(x)); _loading = false; });
    if (erreur == null) {
      final n = envoyes.length;
      showSnack(context, n > 1 ? '$n articles soumis ! L\'expert vous contactera pour la prise de vue.' : 'Article soumis ! L\'expert vous contactera pour la prise de vue.');
      Navigator.pop(context);
    } else {
      showSnack(context, '${envoyes.length} article(s) envoyé(s), ${_items.length} restant(s) : $erreur', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _items.length + (_nameC.text.trim().isNotEmpty ? 1 : 0);
    return Scaffold(
      backgroundColor: EgcColors.bg,
      appBar: AppBar(title: const Text('Soumettre des articles'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new, size: 18), onPressed: () => Navigator.pop(context))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Form(key: _form, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle(_items.isEmpty ? 'Informations produit' : 'Article suivant'),
          EgcTextField(label: 'Nom du produit *', controller: _nameC, validator: (v) => validateRequired(v, 'Le nom'), textInputAction: TextInputAction.next, onChanged: (_) => setState(() {})),
          const SizedBox(height: 14),
          EgcDropdown<String>(label: 'Catégorie *', value: _category,
            items: kCategories.entries.where((e) => e.key != 'all').map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: (v) => setState(() => _category = v),
            validator: (v) => v == null ? 'Choisissez une catégorie' : null),
          const SizedBox(height: 14),
          EgcDropdown<String>(label: 'État *', value: _state,
            items: kStates.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: (v) => setState(() => _state = v),
            validator: (v) => v == null ? 'Indiquez l\'état' : null),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: EgcTextField(label: 'Prix (F CFA) *', controller: _priceC, keyboardType: TextInputType.number, validator: (v) => v == null || v.isEmpty ? 'Prix requis' : null, textInputAction: TextInputAction.next)),
            const SizedBox(width: 10),
            Expanded(child: EgcTextField(label: 'Quantité *', controller: _qtyC, keyboardType: TextInputType.number, textInputAction: TextInputAction.next)),
          ]),
          const SizedBox(height: 14),
          EgcTextField(label: 'Description *', controller: _descC, maxLines: 4, validator: (v) => validateRequired(v, 'La description')),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: _loading ? null : _addToList,
            icon: const Icon(Icons.add_circle_outline),
            label: const Text('Ajouter à la liste'),
          )),
        ])),
        if (_items.isNotEmpty) ...[
          const SizedBox(height: 20),
          _sectionTitle('Articles de ce rendez-vous (${_items.length})'),
          ...List.generate(_items.length, (i) {
            final it = _items[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.smBorder, border: Border.all(color: EgcColors.line)),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${i + 1}. ${it['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                  Text('${fmtPrice(it['price'] as double)} · Qté ${it['qty']}', style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
                ])),
                IconButton(tooltip: 'Modifier', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: _loading ? null : () => _editItem(i)),
                IconButton(tooltip: 'Retirer', icon: const Icon(Icons.delete_outline, size: 20), onPressed: _loading ? null : () => setState(() => _items.removeAt(i))),
              ]),
            );
          }),
        ],
        const SizedBox(height: 20),
        _sectionTitle('Rendez-vous Expert EGC (un seul pour tous vos articles)'),
        Form(key: _rdvForm, child: Column(children: [
          Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.smBorder, border: Border.all(color: EgcColors.primaryMid)),
            child: const Text('📸 Un expert EGC viendra prendre les photos de tous vos articles dans votre boutique. Les photos seront publiées sous 48h.', style: TextStyle(fontSize: 12, color: Color(0xFF92400E)))),
          EgcDropdown<String>(label: 'Date du RDV *', value: _rdvDate,
            items: _rdvDays.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
            onChanged: (v) => setState(() => _rdvDate = v)),
          const SizedBox(height: 14),
          EgcDropdown<String>(label: 'Créneau *', value: _rdvSlot,
            items: _slots.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
            onChanged: (v) => setState(() => _rdvSlot = v)),
          const SizedBox(height: 14),
            _sectionTitle('Où se trouve votre boutique ?'),
          Container(padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.smBorder, border: Border.all(color: EgcColors.line)),
            child: const Text('Plus votre localisation est précise, plus vite l\'expert vous trouve. Indiquez la commune, le quartier, un point de repère connu, et si possible votre position Google Maps.', style: TextStyle(fontSize: 12, color: EgcColors.ink2))),
          EgcTextField(label: 'Commune / ville *', controller: _communeC, validator: (v) => validateRequired(v, 'La commune'), textInputAction: TextInputAction.next),
          const SizedBox(height: 14),
          EgcTextField(label: 'Quartier et rue *', controller: _quartierC, hint: 'Ex : Riviera Palmeraie, rue des Jardins', validator: (v) => validateRequired(v, 'Le quartier'), textInputAction: TextInputAction.next),
          const SizedBox(height: 14),
          EgcTextField(label: 'Point de repère *', controller: _repereC, maxLines: 2, hint: 'Ex : face à la pharmacie X, derrière le marché, portail bleu au 2e étage', validator: (v) => validateRequired(v, 'Le point de repère'), textInputAction: TextInputAction.next),
          const SizedBox(height: 14),
          EgcTextField(label: 'Position Google Maps (recommandé)', controller: _mapsC, hint: 'Collez le lien ou les coordonnées', validator: _validPosition, keyboardType: TextInputType.url),
          const SizedBox(height: 6),
          const Text('Comment faire : ouvrez Google Maps sur votre téléphone, depuis votre boutique, appuyez sur le point bleu (votre position), touchez « Partager », copiez le lien, puis collez-le ici.', style: TextStyle(fontSize: 11, color: EgcColors.ink3)),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () async {
              try { await launchUrl(Uri.parse('https://www.google.com/maps'), mode: LaunchMode.externalApplication); } catch (_) {}
            },
            icon: const Icon(Icons.map_outlined, size: 16), label: const Text('Ouvrir Google Maps'),
          )),
        ])),
        const SizedBox(height: 24),
        EgcButton(label: n > 1 ? 'Soumettre $n articles' : 'Soumettre l\'article', onTap: _submit, loading: _loading, icon: Icons.send_outlined),
        const SizedBox(height: 32),
      ]),
    );
  }
  Widget _sectionTitle(String t) => Padding(padding: const EdgeInsets.only(bottom: 12),
    child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: EgcColors.ink)));
}
