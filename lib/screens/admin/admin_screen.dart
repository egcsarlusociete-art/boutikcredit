import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/firestore_service.dart';
import '../../utils/theme.dart';
import '../../utils/helpers.dart';
import 'cni_admin_tab.dart';
import 'rdv_admin_tab.dart';
import '../../widgets/egc_text_field.dart';
import '../../widgets/status_pill.dart';
import '../../models/order_model.dart';
import '../../models/user_model.dart';
import '../../models/article_model.dart';

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});
  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  final _fs = FirestoreService();

  @override
  void initState() { super.initState(); _tabs = TabController(length: 10, vsync: this); }
  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EgcColors.bg,
      appBar: AppBar(
        title: const Text('Administration'),
        bottom: TabBar(
          controller: _tabs, isScrollable: true,
          labelColor: EgcColors.primary, unselectedLabelColor: EgcColors.ink3,
          indicatorColor: EgcColors.primary,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          tabs: [
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('articles').snapshots(),
              builder: (ctx, s) => Tab(text: 'Articles (${s.data?.docs.length ?? 0})')),
            const Tab(text: 'Images'),
            const Tab(text: 'CNI'),
            const Tab(text: 'RDV'),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('vendeurs').snapshots(),
              builder: (ctx, s) {
                final total = s.data?.docs.where((d) => (d.data() as Map)['planStatus'] != null).length ?? 0;
                final actifs = s.data?.docs.where((d) => (d.data() as Map)['planStatus'] == 'active').length ?? 0;
                return Tab(text: 'Vendeurs ($actifs/$total)');
              }),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('users').snapshots(),
              builder: (ctx, s) {
                final total = s.data?.docs.where((d) => (d.data() as Map)['planStatus'] != null).length ?? 0;
                final actifs = s.data?.docs.where((d) => (d.data() as Map)['planStatus'] == 'active').length ?? 0;
                return Tab(text: 'Clients ($actifs/$total)');
              }),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('orders').snapshots(),
              builder: (ctx, s) {
                final total = s.data?.docs.length ?? 0;
                final actifs = s.data?.docs.where((d) => ['confirmed','processing','shipped'].contains((d.data() as Map)['status'])).length ?? 0;
                return Tab(text: 'Commandes ($actifs/$total)');
              }),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('withdrawals').snapshots(),
              builder: (ctx, s) {
                final total = s.data?.docs.length ?? 0;
                final actifs = s.data?.docs.where((d) => (d.data() as Map)['status'] == 'pending').length ?? 0;
                return Tab(text: 'Retraits ($actifs/$total)');
              }),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('orders').where('status', isEqualTo: 'delivered').snapshots(),
              builder: (ctx, s) => Tab(text: 'Remboursements (${s.data?.docs.length ?? 0})')),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('cat_change_requests').snapshots(),
              builder: (ctx, s) {
                final total = s.data?.docs.length ?? 0;
                final pending = s.data?.docs.where((d) => (d.data() as Map)['status'] == 'pending').length ?? 0;
                return Tab(text: 'Changement Statut ($pending/$total)');
              }),
          ]),
      ),
      body: TabBarView(controller: _tabs, children: [
        _articlesTab(), _imagesTab(), const CniAdminTab(), const RdvAdminTab(), _vendeursTab(), _clientsTab(), _ordersTab(), _withdrawalsTab(), _remboursementsTab(), _catRequestsTab()
      ]),
    );
  }

  // ── ARTICLES ──────────────────────────────────────────────────────
  Widget _articlesTab() => StreamBuilder<List<ArticleModel>>(
    stream: _fs.allArticles(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final articles = snap.data!;
      if (articles.isEmpty) return _emptyWidget('Aucun article');
      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: articles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final a = articles[i];
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(a.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink))),
                StatusPill(a.status, labels: kArticleStatus),
              ]),
              const SizedBox(height: 4),
              Text('${a.shopName} · ${kCategories[a.category] ?? a.category} · ${fmtPrice(a.price)}',
                style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
              if (a.rdvDate != null) Text('RDV : ${a.rdvDate} ${a.rdvSlot ?? ''}',
                style: const TextStyle(fontSize: 11, color: EgcColors.blue)),
              const SizedBox(height: 8),
              Row(children: [
                if (a.status != 'published') _aBtn('Publier', EgcColors.ok, () async {
                  await _fs.adminUpdateArticle(a.id, {'status': 'published'});
                  await FirebaseFirestore.instance.collection('notifications').add({
                    'userId': a.vendeurId, 'type': 'article', 'read': false,
                    'title': 'Article publié ✅',
                    'message': 'Votre article "${a.name}" a été approuvé et publié sur BoutikCredit !',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }),
                const SizedBox(width: 6),
                if (a.status != 'rejected') _aBtn('Refuser', EgcColors.err, () async {
                  await _fs.adminUpdateArticle(a.id, {'status': 'rejected'});
                  await FirebaseFirestore.instance.collection('notifications').add({
                    'userId': a.vendeurId, 'type': 'article', 'read': false,
                    'title': 'Article refusé ❌',
                    'message': 'Votre article "${a.name}" a été refusé. Contactez l\'admin pour plus d\'infos.',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }),
                const Spacer(),
                _deleteBtn(() async {
                  final ok = await _confirmDelete(context, a.name);
                  if (ok == true) {
                    await FirebaseFirestore.instance.collection('articles').doc(a.id).delete();
                    if (context.mounted) showSnack(context, 'Article supprime');
                  }
                }),
              ]),
            ]),
          );
        });
    });

  // ── IMAGES ──────────────────────────────────────────────────────
  Widget _imagesTab() => StreamBuilder<List<ArticleModel>>(
    stream: _fs.allArticles(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final articles = snap.data!.where((a) => a.imageUrl == null || a.imageUrl!.isEmpty).toList();
      if (articles.isEmpty) return _emptyWidget('Tous les articles ont une image ✅');
      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: articles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final a = articles[i];
          final ctrl = TextEditingController();
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              Text('${a.shopName} · ${fmtPrice(a.price)}', style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
              const SizedBox(height: 8),
              EgcTextField(label: 'URL image', hint: 'https://...', controller: ctrl),
              const SizedBox(height: 8),
              _aBtn('Enregistrer image', EgcColors.primary, () async {
                if (ctrl.text.trim().isNotEmpty) {
                  await _fs.adminUpdateArticle(a.id, {'imageUrl': ctrl.text.trim(), 'status': 'published'});
                  if (context.mounted) showSnack(context, '✅ Image ajoutée');
                }
              }),
            ]),
          );
        });
    });

  // ── VENDEURS ──────────────────────────────────────────────────────
  Widget _vendeursTab() => StreamBuilder<List<UserModel>>(
    stream: _fs.allVendeurs(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final vendeurs = snap.data!;
      if (vendeurs.isEmpty) return _emptyWidget('Aucun vendeur');
      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: vendeurs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final v = vendeurs[i];
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Row(children: [
              CircleAvatar(radius: 20, backgroundColor: EgcColors.primaryMid,
                child: Text(v.name.isNotEmpty ? v.name[0].toUpperCase() : 'V',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: EgcColors.primary))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                Text('${v.email} · ${v.city}', style: const TextStyle(fontSize: 11, color: EgcColors.ink3), overflow: TextOverflow.ellipsis),
                StatusPill(v.planStatus, labels: {'pending': 'En attente', 'active': 'Actif', 'suspended': 'Suspendu'}),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: v.cgvAccepted ? EgcColors.okBg : const Color(0xFFFEE2E2),
                    borderRadius: EgcRadius.pill,
                    border: Border.all(color: v.cgvAccepted ? EgcColors.ok : EgcColors.err),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(v.cgvAccepted ? Icons.check_circle_outline : Icons.warning_amber_outlined,
                      size: 12, color: v.cgvAccepted ? EgcColors.ok : EgcColors.err),
                    const SizedBox(width: 4),
                    Text(v.cgvAccepted ? 'CGV signées ✓' : 'CGV non signées ⚠️',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: v.cgvAccepted ? EgcColors.ok : EgcColors.err)),
                  ]),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: v.cniComplete ? EgcColors.okBg : const Color(0xFFFEE2E2),
                    borderRadius: EgcRadius.pill,
                    border: Border.all(color: v.cniComplete ? EgcColors.ok : EgcColors.err),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(v.cniComplete ? Icons.credit_card : Icons.credit_card_off_outlined,
                      size: 12, color: v.cniComplete ? EgcColors.ok : EgcColors.err),
                    const SizedBox(width: 4),
                    Text(v.cniComplete ? 'CNI vérifiée ✓' : 'CNI manquante ⚠️',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: v.cniComplete ? EgcColors.ok : EgcColors.err)),
                  ]),
                ),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (v.planStatus != 'active')
                  _aBtn('Activer', EgcColors.ok, () async {
                    await FirebaseFirestore.instance.collection('vendeurs').doc(v.uid).update({
                      'planStatus': 'active', 'activatedAt': FieldValue.serverTimestamp()
                    });
                    await FirestoreService().markReferralActivated(v.uid);
                    if (context.mounted) showSnack(context, 'Vendeur active');
                  }),
                const SizedBox(height: 6),
                _deleteBtn(() async {
                  final ok = await _confirmDelete(context, v.name);
                  if (ok == true) {
                    await FirebaseFirestore.instance.collection('vendeurs').doc(v.uid).delete();
                    if (context.mounted) showSnack(context, 'Vendeur supprime');
                  }
                }),
              ]),
            ]),
          );
        });
    });

  // ── CLIENTS ──────────────────────────────────────────────────────
  Widget _clientsTab() => StreamBuilder<QuerySnapshot>(
    stream: FirebaseFirestore.instance.collection('users')
        .orderBy('createdAt', descending: true).snapshots(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final docs = snap.data!.docs
          .where((d) => (d.data() as Map)['planStatus'] != null).toList();
      if (docs.isEmpty) return _emptyWidget('Aucun client');
      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: docs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final d = docs[i].data() as Map<String, dynamic>;
          final uid = docs[i].id;
          final name = d['name'] ?? '';
          final email = d['email'] ?? '';
          final phone = d['phone'] ?? '';
          final city = d['city'] ?? '';
          final status = d['planStatus'] ?? 'pending';
          final creditCat = d['creditCat'] ?? 'A1';
          final bonus = (d['bonus'] ?? 0).toDouble();
          final referredBy = d['referredBy'] ?? '';
          final createdAt = (d['createdAt'] as Timestamp?)?.toDate();
          final cgvAccepted = d['cgvAccepted'] ?? false;
          final cniRecto = d['cniRecto'] ?? false;
          final cniVerso = d['cniVerso'] ?? false;
          final cniComplete = cniRecto && cniVerso;
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink))),
                StatusPill(status, labels: {'pending': 'En attente', 'active': 'Actif', 'suspended': 'Suspendu'}),
              ]),
              const SizedBox(height: 4),
              Text(email, style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
              if (phone.isNotEmpty) Text(phone + ' · ' + city, style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
              Text('Cat. $creditCat · Bonus: ${fmtPrice(bonus)}' + (referredBy.isNotEmpty ? ' · Parrain: $referredBy' : ''),
                style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
              if (createdAt != null) Text(fmtDate(createdAt), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
              const SizedBox(height: 4),
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: cgvAccepted ? EgcColors.okBg : const Color(0xFFFEE2E2),
                    borderRadius: EgcRadius.pill,
                    border: Border.all(color: cgvAccepted ? EgcColors.ok : EgcColors.err),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(cgvAccepted ? Icons.check_circle_outline : Icons.warning_amber_outlined,
                      size: 12, color: cgvAccepted ? EgcColors.ok : EgcColors.err),
                    const SizedBox(width: 4),
                    Text(cgvAccepted ? 'CGV signées ✓' : 'CGV non signées ⚠️',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: cgvAccepted ? EgcColors.ok : EgcColors.err)),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: cniComplete ? EgcColors.okBg : const Color(0xFFFEE2E2),
                    borderRadius: EgcRadius.pill,
                    border: Border.all(color: cniComplete ? EgcColors.ok : EgcColors.err),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(cniComplete ? Icons.credit_card : Icons.credit_card_off_outlined,
                      size: 12, color: cniComplete ? EgcColors.ok : EgcColors.err),
                    const SizedBox(width: 4),
                    Text(cniComplete ? 'CNI vérifiée ✓' : 'CNI manquante ⚠️',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: cniComplete ? EgcColors.ok : EgcColors.err)),
                  ]),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                if (status != 'active') _aBtn('Activer', EgcColors.ok, () async {
                  await FirebaseFirestore.instance.collection('users').doc(uid).update({
                    'planStatus': 'active', 'activatedAt': FieldValue.serverTimestamp()
                  });
                  await FirestoreService().markReferralActivated(uid);
                  await FirebaseFirestore.instance.collection('notifications').add({
                    'userId': uid, 'type': 'welcome', 'read': false,
                    'title': 'Compte activé ✅',
                    'message': 'Votre compte BoutikCredit a été activé ! Bienvenue.',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                  // Notifier le parrain si existe
                  if (referredBy.isNotEmpty) {
                    final parrainSnap = await FirebaseFirestore.instance.collection('users')
                        .where('referralCode', isEqualTo: referredBy).limit(1).get();
                    final parrainSnapV = await FirebaseFirestore.instance.collection('vendeurs')
                        .where('referralCode', isEqualTo: referredBy).limit(1).get();
                    String? parrainId;
                    if (parrainSnap.docs.isNotEmpty) parrainId = parrainSnap.docs.first.id;
                    else if (parrainSnapV.docs.isNotEmpty) parrainId = parrainSnapV.docs.first.id;
                    if (parrainId != null) {
                      await FirebaseFirestore.instance.collection('notifications').add({
                        'userId': parrainId, 'type': 'referral', 'read': false,
                        'title': 'Filleul activé 🎉',
                        'message': 'Le compte de votre filleul $name a été validé par l\'admin !',
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                    }
                  }
                  if (context.mounted) showSnack(context, 'Client activé');
                }),
                const SizedBox(width: 6),
                if (status == 'active') _aBtn('Suspendre', EgcColors.err, () async {
                  await FirebaseFirestore.instance.collection('users').doc(uid).update({'planStatus': 'suspended'});
                  await FirebaseFirestore.instance.collection('notifications').add({
                    'userId': uid, 'type': 'welcome', 'read': false,
                    'title': 'Compte suspendu ❌',
                    'message': 'Votre compte BoutikCredit a été suspendu. Contactez l\'admin pour plus d\'infos.',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                  // Notifier le parrain si existe
                  if (referredBy.isNotEmpty) {
                    final parrainSnap = await FirebaseFirestore.instance.collection('users')
                        .where('referralCode', isEqualTo: referredBy).limit(1).get();
                    final parrainSnapV = await FirebaseFirestore.instance.collection('vendeurs')
                        .where('referralCode', isEqualTo: referredBy).limit(1).get();
                    String? parrainId;
                    if (parrainSnap.docs.isNotEmpty) parrainId = parrainSnap.docs.first.id;
                    else if (parrainSnapV.docs.isNotEmpty) parrainId = parrainSnapV.docs.first.id;
                    if (parrainId != null) {
                      await FirebaseFirestore.instance.collection('notifications').add({
                        'userId': parrainId, 'type': 'referral', 'read': false,
                        'title': 'Filleul refusé ❌',
                        'message': 'Le compte de votre filleul $name a été refusé par l\'admin.',
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                    }
                  }
                  if (context.mounted) showSnack(context, 'Client suspendu');
                }),
                const Spacer(),
                _deleteBtn(() async {
                  if (uid == '9D76f2HLPrNODPN8HtPDbzwG4wA3') {
                    if (context.mounted) showSnack(context, '⚠️ Impossible de supprimer le compte Admin', isError: true);
                    return;
                  }
                  final ok = await _confirmDelete(context, name);
                  if (ok == true) {
                    // Trouver si ce client est un filleul
                    // Chercher referral par referredId OU referredId different
                    final refSnap = await FirebaseFirestore.instance.collection('referrals')
                        .where('referredId', isEqualTo: uid).get();
                    // Filleul deja active : son abonnement est regle, le parrain garde ses 500 F
                    final parrainsGardes = refSnap.docs
                        .where((r) => r.data()['activatedAt'] != null)
                        .map((r) => (r.data()['referrerId'] ?? '').toString())
                        .toSet();
                    // Chercher aussi par nom dans tous les referrals
                    final allRefs = await FirebaseFirestore.instance.collection('referrals').get();
                    for (final ref in allRefs.docs) {
                      if (ref.data()['activatedAt'] == null &&
                          ((ref.data()['name'] ?? '').toString() == name ||
                          (ref.data()['referredId'] ?? '') == uid)) {
                        await ref.reference.delete();
                      }
                    }
                    for (final ref in refSnap.docs) {
                      final referrerId = ref.data()['referrerId'] ?? '';
                      if (ref.data()['activatedAt'] != null) {
                        // Compte supprime mais abonnement deja regle : le parrain garde son bonus et son compteur.
                        // On garde la fiche (droit de retrait), marquee et masquee de la liste.
                        await ref.reference.update({'compteSupprime': true});
                        continue;
                      }
                      await ref.reference.delete();
                      // Supprimer bonusHistory parrain lie par nom
                      final bonusParrainSnap = await FirebaseFirestore.instance
                          .collection('bonusHistory')
                          .where('userId', isEqualTo: referrerId).get();
                      for (final b in bonusParrainSnap.docs) {
                        if ((b.data()['label'] ?? '').toString().contains(name)) {
                          await b.reference.delete();
                        }
                      }
                      // Supprimer bonusHistory du filleul
                      final bonusFilleulSnap = await FirebaseFirestore.instance
                          .collection('bonusHistory')
                          .where('userId', isEqualTo: uid).get();
                      for (final b in bonusFilleulSnap.docs) await b.reference.delete();
                      // Decrementer solde parrain
                      final parrainSnap = await FirebaseFirestore.instance.collection('users').doc(referrerId).get();
                      final parrainColl = parrainSnap.exists ? 'users' : 'vendeurs';
                      await FirebaseFirestore.instance.collection(parrainColl).doc(referrerId).update({
                        'totalReferrals': FieldValue.increment(-1),
                        'bonus': FieldValue.increment(-500),
                        'bonusReferral': FieldValue.increment(-500),
                        'totalEarnings': FieldValue.increment(-500),
                      });
                    }
                    // Nettoyage final — supprimer tout bonusHistory restant du client
                    final remainingBonus = await FirebaseFirestore.instance
                        .collection('bonusHistory').where('userId', isEqualTo: uid).get();
                    for (final b in remainingBonus.docs) await b.reference.delete();
                    // Supprimer bonusHistory parrain si referral non trouve (securite)
                    final allParrainBonus = await FirebaseFirestore.instance
                        .collection('bonusHistory').get();
                    for (final b in allParrainBonus.docs) {
                      if ((b.data()['label'] ?? '').toString().contains(name)) {
                        final parrainId = b.data()['userId'] ?? '';
                        if (parrainsGardes.contains(parrainId)) {
                          continue; // bonus conserve (filleul active)
                        }
                        await b.reference.delete();
                        // Decrementer solde parrain
                        if (parrainId.isNotEmpty) {
                          final pSnap = await FirebaseFirestore.instance.collection('users').doc(parrainId).get();
                          final pColl = pSnap.exists ? 'users' : 'vendeurs';
                          await FirebaseFirestore.instance.collection(pColl).doc(parrainId).update({
                            'totalReferrals': FieldValue.increment(-1),
                            'bonus': FieldValue.increment(-500),
                            'bonusReferral': FieldValue.increment(-500),
                            'totalEarnings': FieldValue.increment(-500),
                          });
                        }
                      }
                    }
                    await FirebaseFirestore.instance.collection('users').doc(uid).delete();
                    if (context.mounted) showSnack(context, 'Client supprime');
                  }
                }),
              ]),
            ]),
          );
        });
    });

  // ── COMMANDES ──────────────────────────────────────────────────────
  Widget _ordersTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('orders').snapshots(),
      builder: (ctx, snap) {
        if (snap.hasError) return _errWidget(snap.error);
        if (!snap.hasData) return _loadingWidget();
        final docs = snap.data!.docs;
        if (docs.isEmpty) return _emptyWidget('Aucune commande');
        final orders = docs.map((d) => OrderModel.fromFirestore(d)).toList();
        orders.sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
        return ListView.separated(
          padding: const EdgeInsets.all(12), itemCount: orders.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (ctx, i) {
            final o = orders[i];
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('#${o.orderId.length > 14 ? o.orderId.substring(0, 14) : o.orderId}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                  const Spacer(),
                  StatusPill(o.status, labels: kOrderStatus),
                ]),
                const SizedBox(height: 4),
                Text('${o.delivery.name} · ${o.delivery.city} · ${fmtPrice(o.subtotal)}',
                  style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
                Text(fmtDate(o.createdAt), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
                const SizedBox(height: 6),
                _clientInfoBtn(context, o.userId, o.orderId, o.subtotal, o.status),
                const SizedBox(height: 6),
                // Badge encaissement vendeur
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('vendor_receipts')
                      .where('orderId', isEqualTo: o.id)
                      .snapshots(),
                  builder: (ctx2, rSnap) {
                    if (!rSnap.hasData || rSnap.data!.docs.isEmpty) return const SizedBox.shrink();
                    final receipts = rSnap.data!.docs;
                    final confirmed = receipts.where((r) => (r.data() as Map)['status'] == 'confirmed').length;
                    final total = receipts.length;
                    if (total == 0) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: confirmed == total ? EgcColors.okBg : EgcColors.goldBg,
                        borderRadius: EgcRadius.pill,
                        border: Border.all(color: confirmed == total ? EgcColors.ok : EgcColors.gold),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(confirmed == total ? Icons.check_circle : Icons.pending,
                          size: 14, color: confirmed == total ? EgcColors.ok : EgcColors.gold),
                        const SizedBox(width: 4),
                        Text(confirmed == total ? '✅ Encaissé par le vendeur' : '⏳ En attente confirmation vendeur',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                            color: confirmed == total ? EgcColors.ok : EgcColors.gold)),
                      ]),
                    );
                  },
                ),
                const SizedBox(height: 8),
                _buildOrderActions(o),
                // Demande de modification
                if (o.modified == true && o.modificationRequest != null && o.modificationValidated == null) Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: EgcColors.goldBg, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.gold)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Icon(Icons.swap_horiz, size: 16, color: EgcColors.gold),
                      SizedBox(width: 6),
                      Text('Demande de modification', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: EgcColors.gold)),
                    ]),
                    const SizedBox(height: 6),
                    Text('Nouvel article : ' + (o.modificationRequest?['newItemName'] ?? ''), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                    Text('Prix : ' + fmtPrice((o.modificationRequest?['newItemPrice'] ?? 0).toDouble()), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: _aBtn('Valider', EgcColors.ok, () async {
                        // Mettre à jour les articles de la commande
                        final orderDoc = await FirebaseFirestore.instance.collection('orders').doc(o.id).get();
                        final items = ((orderDoc.data() as Map?)!['items'] as List?) ?? [];
                        if (items.isNotEmpty) {
                          final newPrice = (o.modificationRequest?['newItemPrice'] ?? 0).toDouble();
                          items[0] = {
                            ...Map<String, dynamic>.from(items[0]),
                            'name': o.modificationRequest?['newItemName'] ?? '',
                            'price': newPrice,
                            'articleId': o.modificationRequest?['newItemId'] ?? '',
                            'id': o.modificationRequest?['newItemId'] ?? '',
                          };
                          // Recalcul direct a partir des articles a jour (au lieu d'un differentiel
                          // fragile) pour eviter tout desync entre le prix affiche et le Total/cashback.
                          final newSubtotal = items.fold<double>(
                            0.0, (s, it) => s + ((it['price'] ?? 0).toDouble() * (it['qty'] ?? 1).toInt()));
                          final newCashback = items.fold<double>(
                            0.0, (s, it) => s + ((it['price'] ?? 0).toDouble() * (it['qty'] ?? 1).toInt() * (it['cb'] ?? 3).toDouble() / 100));
                          await FirebaseFirestore.instance.collection('orders').doc(o.id).update({
                            'items': items,
                            'subtotal': newSubtotal,
                            'cashbackEarned': newCashback,
                            'modificationValidated': true,
                            'modificationRequest': FieldValue.delete(),
                          });
                          await FirebaseFirestore.instance.collection('notifications').add({
                            'userId': o.userId, 'type': 'order', 'read': false,
                            'title': 'Modification acceptée ✅',
                            'message': 'Votre demande de remplacement a été acceptée !',
                            'createdAt': FieldValue.serverTimestamp(),
                          });
                          if (context.mounted) showSnack(context, 'Modification validée');
                        }
                      })),
                      const SizedBox(width: 8),
                      Expanded(child: _aBtn('Refuser', EgcColors.err, () async {
                        await FirebaseFirestore.instance.collection('orders').doc(o.id).update({
                          'modificationValidated': false,
                          'modificationRequest': FieldValue.delete(),
                        });
                        await FirebaseFirestore.instance.collection('notifications').add({
                          'userId': o.userId, 'type': 'order', 'read': false,
                          'title': 'Modification refusée ❌',
                          'message': 'Votre demande de remplacement a été refusée.',
                          'createdAt': FieldValue.serverTimestamp(),
                        });
                        if (context.mounted) showSnack(context, 'Modification refusée');
                      })),
                    ]),
                  ]),
                ),
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight,
                child: _deleteBtn(() async {
                  final ok = await _confirmDelete(context, '#' + o.orderId);
                  if (ok == true) {
                    // Déduire le cashback seulement si commande livrée
                    final cashback = o.cashbackEarned;
                    final uSnap = await FirebaseFirestore.instance.collection('users').doc(o.userId).get();
                    final coll = uSnap.exists ? 'users' : 'vendeurs';
                    if (o.status == 'delivered' && cashback > 0) {
                      await FirebaseFirestore.instance.collection(coll).doc(o.userId).update({
                        'bonus': FieldValue.increment(-cashback),
                        'totalEarnings': FieldValue.increment(-cashback),
                        'cashbacks': FieldValue.increment(-cashback),
                        'bonusCashback': FieldValue.increment(-cashback),
                      });
                    }
                    await FirebaseFirestore.instance.collection(coll).doc(o.userId).update({
                      'totalOrders': FieldValue.increment(-1),
                    });
                    // Supprimer bonusHistory lié
                    final bonusSnap = await FirebaseFirestore.instance.collection('bonusHistory')
                        .where('userId', isEqualTo: o.userId).get();
                    final targetLabel = 'Cashback commande ' + o.orderId.substring(0, 12);
                    for (final b in bonusSnap.docs) {
                      if ((b.data() as Map)['label'] == targetLabel) await b.reference.delete();
                    }
                    // Réajouter le stock des articles annulés
                    for (final item in o.items) {
                      await FirebaseFirestore.instance.collection('articles').doc(item.id).update({
                        'stock': FieldValue.increment(item.qty),
                      });
                    }
                    // Supprimer la commande
                    await FirebaseFirestore.instance.collection('orders').doc(o.id).delete();
                    // Notifier l'utilisateur
                    await FirebaseFirestore.instance.collection('notifications').add({
                      'userId': o.userId,
                      'type': 'order',
                      'title': 'Commande annulée ❌',
                      'message': 'Votre commande #' + o.orderId + ' a été annulée.' + (o.status == 'delivered' && cashback > 0 ? ' Le cashback de ' + fmtPrice(cashback) + ' a été retiré de votre bonus.' : ''),
                      'read': false,
                      'createdAt': FieldValue.serverTimestamp(),
                    });
                    if (context.mounted) showSnack(context, 'Commande supprimee');
                  }
                })),
              ]),
            );
          });
      });
  }

  // ── RETRAITS ──────────────────────────────────────────────────────
  Widget _withdrawalsTab() => StreamBuilder<List<WithdrawalModel>>(
    stream: _fs.allWithdrawals(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final withdrawals = snap.data!;
      if (withdrawals.isEmpty) return _emptyWidget('Aucun retrait');
      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: withdrawals.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final w = withdrawals[i];
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(w.userName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink))),
                StatusPill(w.status, labels: {'pending': 'En attente', 'approved': 'Approuvé', 'rejected': 'Refusé'}),
              ]),
              Text('${w.method.toUpperCase()} — ${w.account}  ·  ${fmtPrice(w.amount)}',
                style: const TextStyle(fontSize: 12, color: EgcColors.ink3)),
              const SizedBox(height: 6),
              // Bouton voir filleuls
              GestureDetector(
                onTap: () async {
                  final snap = await FirebaseFirestore.instance
                      .collection('referrals')
                      .where('referrerId', isEqualTo: w.userId)
                      .get();
                  if (!context.mounted) return;
                  showDialog(context: context, builder: (_) => AlertDialog(
                    shape: RoundedRectangleBorder(borderRadius: EgcRadius.mdBorder),
                    title: Row(children: [
                      const Icon(Icons.people_outline, color: EgcColors.primary),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Filleuls de ' + w.userName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
                    ]),
                    content: snap.docs.isEmpty
                      ? const Text('Aucun filleul pour ce compte.', style: TextStyle(color: EgcColors.ink3))
                      : SizedBox(width: double.maxFinite, child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: snap.docs.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = snap.docs[i].data();
                            final name = r['name'] ?? 'Inconnu';
                            final date = (r['createdAt'] as Timestamp?)?.toDate();
                            return FutureBuilder<String>(
                              future: FirebaseFirestore.instance.collection('users').doc(r['referredId'] ?? '').get().then((s) async {
                                if (s.exists) return (s.data() as Map?)?['planStatus'] ?? 'pending';
                                final v = await FirebaseFirestore.instance.collection('vendeurs').doc(r['referredId'] ?? '').get();
                                return (v.data() as Map?)?['planStatus'] ?? 'pending';
                              }),
                              builder: (_, userSnap) {
                                final ps = userSnap.data ?? 'pending';
                                String statut = ps == 'active' ? 'Actif' : 'En attente';
                                return ListTile(
                                  dense: true,
                                  leading: CircleAvatar(radius: 16, backgroundColor: EgcColors.primaryBg,
                                    child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'U',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: EgcColors.primary))),
                                  title: Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                  subtitle: date != null ? Text(fmtDate(date), style: const TextStyle(fontSize: 11)) : null,
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: statut == 'Actif' ? EgcColors.okBg : EgcColors.primaryBg,
                                      borderRadius: EgcRadius.pill),
                                    child: Text(statut, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                                      color: statut == 'Actif' ? EgcColors.ok : EgcColors.primary))),
                                );
                              },
                            );
                          },
                        )),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(_), child: const Text('Fermer')),
                    ],
                  ));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.pill, border: Border.all(color: EgcColors.primaryMid)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.people_outline, size: 14, color: EgcColors.primary),
                    const SizedBox(width: 4),
                    Text('Filleuls (' + w.userName + ')', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EgcColors.primary)),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                if (w.status == 'pending') ...[
                  _aBtn('Approuver', EgcColors.ok, () async {
                    await _fs.adminApproveWithdrawal(w.id, w.userId, w.amount);
                    await FirebaseFirestore.instance.collection('notifications').add({
                      'userId': w.userId, 'type': 'withdrawal', 'read': false,
                      'title': 'Retrait approuvé ✅',
                      'message': 'Votre retrait de ${w.amount.toInt()} F CFA via ${w.method.toUpperCase()} a été approuvé !',
                      'createdAt': FieldValue.serverTimestamp(),
                    });
                    if (context.mounted) showSnack(context, 'Retrait approuve');
                  }),
                  const SizedBox(width: 6),
                  _aBtn('Refuser', EgcColors.err, () async {
                    await _fs.adminRejectWithdrawal(w.id, w.userId, w.amount);
                    await FirebaseFirestore.instance.collection('notifications').add({
                      'userId': w.userId, 'type': 'withdrawal', 'read': false,
                      'title': 'Retrait refusé ❌',
                      'message': 'Votre retrait de ${w.amount.toInt()} F CFA via ${w.method.toUpperCase()} a été refusé. Contactez l\'admin pour plus d\'informations.',
                      'createdAt': FieldValue.serverTimestamp(),
                    });
                    if (context.mounted) showSnack(context, 'Retrait refuse');
                  }),
                ],
                const Spacer(),
                _deleteBtn(() async {
                  final ok = await _confirmDelete(context, 'retrait de ' + w.userName);
                  if (ok == true) {
                    await FirebaseFirestore.instance.collection('withdrawals').doc(w.id).delete();
                    if (context.mounted) showSnack(context, 'Retrait supprime');
                  }
                }),
              ]),
            ]),
          );
        });
    });

  // ── HELPERS ──────────────────────────────────────────────────────
  Widget _buildOrderActions(OrderModel o) {
    if (o.status == 'delivered') return Container(
      margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: EgcColors.okBg, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.okLine)),
      child: const Row(children: [Text('Livree et receptionnee'), ]));
    if (o.status == 'cancelled') return Container(
      margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Color(0xFFFEE2E2), borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.err)),
      child: const Row(children: [Text('Commande annulee')]));
    final steps = ['confirmed','processing','shipped','delivered'];
    final labels = {'confirmed':'Confirmee','processing':'En preparation','shipped':'En livraison','delivered':'Livree'};
    final curIdx = steps.indexOf(o.status);
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
      ...steps.map((s) {
        final sIdx = steps.indexOf(s);
        if (sIdx <= curIdx) return Padding(padding: const EdgeInsets.only(right: 6),
          child: ElevatedButton(onPressed: null,
            style: ElevatedButton.styleFrom(backgroundColor: EgcColors.bg3, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap, shape: RoundedRectangleBorder(borderRadius: EgcRadius.smBorder)),
            child: Text(labels[s] ?? s, style: const TextStyle(fontSize: 11, color: EgcColors.ink3))));
        return Padding(padding: const EdgeInsets.only(right: 6), child: _aBtn(labels[s] ?? s, statusColor(s), () async {
          await _fs.adminUpdateOrderStatus(o.id, s);
          final msgs = {
            'processing': 'Votre commande #${o.orderId.substring(0,8)} est en cours de préparation 📦',
            'shipped': 'Votre commande #${o.orderId.substring(0,8)} est en cours de livraison 🚚',
            'delivered': 'Votre commande #${o.orderId.substring(0,8)} a été livrée avec succès 🎉',
            'cancelled': 'Votre commande #${o.orderId.substring(0,8)} a été annulée ❌',
          };
          if (msgs.containsKey(s)) {
            await FirebaseFirestore.instance.collection('notifications').add({
              'userId': o.userId, 'type': 'order', 'read': false,
              'title': 'Commande mise à jour',
              'message': msgs[s],
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
          // Notification au vendeur pour confirmation paiement
          if (s == 'processing') {
            // Récupérer vendeurIds depuis les articles
            final shopNames = o.items.map((i) => i.shop).toSet();
            for (final shopName in shopNames) {
              final vendeurItems = o.items.where((i) => i.shop == shopName).toList();
              // Trouver vendeurId via l'article
              final articleSnap = await FirebaseFirestore.instance.collection('articles')
                  .where('shopName', isEqualTo: shopName).limit(1).get();
              if (articleSnap.docs.isEmpty) continue;
              final vendeurId = articleSnap.docs.first.data()['vendeurId'] ?? '';
              if (vendeurId.isEmpty) continue;
              final montant = vendeurItems.fold(0.0, (s, i) => s + i.total);
              final itemNames = vendeurItems.map((i) => i.name).take(2).join(', ');
              // Créer demande de confirmation dans vendor_receipts
              await FirebaseFirestore.instance.collection('vendor_receipts').add({
                'orderId': o.id,
                'orderRef': o.orderId,
                'vendeurId': vendeurId,
                'montant': montant,
                'items': itemNames,
                'status': 'pending',
                'createdAt': FieldValue.serverTimestamp(),
              });
              // Notifier le vendeur
              await FirebaseFirestore.instance.collection('notifications').add({
                'userId': vendeurId, 'type': 'payment', 'read': false,
                'title': 'Confirmation de paiement requise ✍️',
                'message': 'EGC-SARLU vous a payé ${fmtPrice(montant)} pour la commande #${o.orderId.substring(0,8)}. Veuillez confirmer la réception dans votre espace vendeur.',
                'createdAt': FieldValue.serverTimestamp(),
              });
            }
          }
          // Cashback crédité à la livraison
          if (s == 'delivered' && o.cashbackEarned > 0) {
            final userSnap = await FirebaseFirestore.instance.collection('users').doc(o.userId).get();
            final userColl = userSnap.exists ? 'users' : 'vendeurs';
            await FirebaseFirestore.instance.collection(userColl).doc(o.userId).update({
              'bonus': FieldValue.increment(o.cashbackEarned),
              'totalEarnings': FieldValue.increment(o.cashbackEarned),
              'cashbacks': FieldValue.increment(o.cashbackEarned),
              'bonusCashback': FieldValue.increment(o.cashbackEarned),
            });
            await FirebaseFirestore.instance.collection('bonusHistory').add({
              'userId': o.userId, 'type': 'cashback', 'amount': o.cashbackEarned,
              'label': 'Cashback commande ${o.orderId.substring(0, 12)}',
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
          // Notification cashback à la livraison
          if (s == 'delivered' && o.cashbackEarned > 0) {
            await FirebaseFirestore.instance.collection('notifications').add({
              'userId': o.userId, 'type': 'cashback', 'read': false,
              'title': 'Votre Cashback est disponible ! 💰',
              'message': 'Dès la réception de votre article à votre lieu de livraison, '
                  'rendez-vous dans votre espace pour effectuer une demande de retrait '
                  'de votre Cashback de ${fmtPrice(o.cashbackEarned)} F CFA. '
                  'Le livreur vous remettra la somme en main propre.',
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
        }));
      }),
      _aBtn('Annuler', EgcColors.err, () => _fs.adminUpdateOrderStatus(o.id, 'cancelled')),
    ]));
  }

  Widget _clientInfoBtn(BuildContext ctx, String userId, String orderId, double subtotal, String status) {
    return GestureDetector(
      onTap: () async {
        try {
          var snap = await FirebaseFirestore.instance.collection('users').doc(userId).get();
          if (!snap.exists) snap = await FirebaseFirestore.instance.collection('vendeurs').doc(userId).get();
          if (!snap.exists || !ctx.mounted) return;
          final d = snap.data() as Map<String, dynamic>;
          final nom = d['name'] ?? '';
          final email = d['email'] ?? '';
          final tel = d['phone'] ?? '';
          final ville = d['city'] ?? '';
          final plan = d['plan'] == 'seller' ? 'Vendeur' : 'Client';
          final statut = d['planStatus'] == 'active' ? 'Actif' : 'En attente';
          final cat = d['creditCat'] ?? 'A1';
          final refCode = d['referralCode'] ?? '';
          final plafonds = {'A':'100 000','B':'200 000','C':'300 000','D':'400 000','E':'500 000','F':'600 000','G':'700 000','H':'800 000','I':'900 000','J':'1 000 000'};
          final montant = fmtPrice(subtotal);
          final statusLabel = kOrderStatus[status] ?? status;
          if (!ctx.mounted) return;
          showDialog(context: ctx, builder: (_) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: EgcRadius.mdBorder),
            title: const Row(children: [Icon(Icons.person_outline, color: EgcColors.primary), SizedBox(width: 8), Text('Infos Client', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))]),
            content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              _infoRow('👤 Nom', nom),
              _infoRow('📧 Email', email),
              _infoRow('📞 Téléphone', tel),
              _infoRow('🏙️ Ville', ville),
              const Divider(height: 20),
              _infoRow('💳 Plan', plan),
              _infoRow('Categorie', 'Cat. ' + cat + ' - ' + (plafonds[cat] ?? '?') + ' F CFA'),
              _infoRow('✅ Statut', statut),
              _infoRow('🔗 Code parrain', refCode),
              const Divider(height: 20),
              _infoRow('Commande', '#' + orderId),
              _infoRow('💰 Montant', montant),
              _infoRow('🚚 Statut', statusLabel),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(_), child: const Text('Fermer')),
            ],
          ));
        } catch (e) {
          if (ctx.mounted) showSnack(ctx, 'Erreur: $e', isError: true);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.pill, border: Border.all(color: EgcColors.primaryMid)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.person_outline, size: 14, color: EgcColors.primary),
          SizedBox(width: 4),
          Text('Infos client', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EgcColors.primary)),
        ]),
      ),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 130, child: Text(label, style: const TextStyle(fontSize: 12, color: EgcColors.ink3))),
      Expanded(child: Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EgcColors.ink))),
    ]),
  );

  Widget _deleteBtn(VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: EgcRadius.pill, border: Border.all(color: EgcColors.err)),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.delete_outline, size: 14, color: EgcColors.err),
        SizedBox(width: 4),
        Text('Supprimer', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: EgcColors.err)),
      ]),
    ),
  );

  Future<bool?> _confirmDelete(BuildContext ctx, String name) => showDialog<bool>(
    context: ctx,
    builder: (_) => AlertDialog(
      title: const Text('Confirmer la suppression'),
      content: Text('Supprimer "$name" ? Cette action est irreversible.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(_, false), child: const Text('Annuler')),
        TextButton(onPressed: () => Navigator.pop(_, true),
          child: const Text('Supprimer', style: TextStyle(color: EgcColors.err))),
      ],
    ),
  );

  Widget _loadingWidget() => const Center(child: CircularProgressIndicator(color: EgcColors.primary));
  
  Widget _errWidget(Object? error) => Center(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Text('❌', style: TextStyle(fontSize: 48)),
      const SizedBox(height: 12),
      Text('Erreur : $error', style: const TextStyle(color: EgcColors.err), textAlign: TextAlign.center),
    ]),
  ));

  Widget _emptyWidget(String msg) => Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    const Text('📭', style: TextStyle(fontSize: 48)),
    const SizedBox(height: 12),
    Text(msg, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: EgcColors.ink)),
  ]));

  Widget _aBtn(String label, Color color, VoidCallback onTap) => ElevatedButton(
    onPressed: () async {
      try { await Future.microtask(onTap); }
      catch (e) { if (context.mounted) showSnack(context, 'Erreur: ' + e.toString(), isError: true); }
    },
    style: ElevatedButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: EgcRadius.smBorder)),
    child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
  );

  // ── DEMANDES CHANGEMENT CATEGORIE ────────────────────────────────
  Widget _remboursementsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('orders')
          .where('status', isEqualTo: 'delivered').snapshots(),
      builder: (ctx, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: EgcColors.primary));
        final docs = snap.data!.docs;
        final daily = docs.where((d) => (d.data() as Map)['paymentPlan'] == 'daily').toList();
        final weekly = docs.where((d) => (d.data() as Map)['paymentPlan'] == 'weekly').toList();
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Colonne Journalier
          Expanded(child: Column(children: [
            Container(padding: const EdgeInsets.all(12), color: EgcColors.primaryBg,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.calendar_today, size: 16, color: EgcColors.primary),
                const SizedBox(width: 6),
                Text('Journalier (${daily.length})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.primary)),
              ])),
            Expanded(child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: daily.length,
              itemBuilder: (ctx, i) => _remboursementCard(daily[i]),
            )),
          ])),
          const VerticalDivider(width: 1),
          // Colonne Hebdomadaire
          Expanded(child: Column(children: [
            Container(padding: const EdgeInsets.all(12), color: EgcColors.goldBg,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.date_range, size: 16, color: EgcColors.gold),
                const SizedBox(width: 6),
                Text('Hebdomadaire (${weekly.length})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.gold)),
              ])),
            Expanded(child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: weekly.length,
              itemBuilder: (ctx, i) => _remboursementCard(weekly[i]),
            )),
          ])),
        ]);
      },
    );
  }

  Widget _remboursementCard(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final subtotal = (d['subtotal'] ?? 0).toDouble();
    final total = subtotal * 1.15;
    final userId = d['userId'] ?? '';
    // ignore: unused_local_variable
    final orderId = d['orderId'] ?? '';
    // ignore: unused_local_variable
    final plan = d['paymentPlan'] ?? 'daily';
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('payments')
          .where('orderId', isEqualTo: doc.id).snapshots(),
      builder: (ctx, pSnap) {
        final payments = pSnap.data?.docs ?? [];
        final totalPaid = payments.fold(0.0, (s, p) => s + ((p.data() as Map)['amount'] ?? 0).toDouble());
        final remaining = (total - totalPaid).clamp(0.0, double.infinity);
        final progress = totalPaid / total;
        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance.collection('users').doc(userId).get(),
          builder: (ctx, uSnap) {
            final userName = uSnap.hasData && uSnap.data!.exists ? (uSnap.data!.data() as Map)['name'] ?? 'Client' : 'Client';
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(userName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                Text('#${orderId.length > 12 ? orderId.substring(0,12) : orderId}', style: const TextStyle(fontSize: 10, color: EgcColors.ink3)),
                const SizedBox(height: 6),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Total: ${fmtPrice(total)}', style: const TextStyle(fontSize: 11, color: EgcColors.ink2)),
                  const SizedBox(height: 2),
                  Text('Restant: ${fmtPrice(remaining)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: remaining > 0 ? EgcColors.err : EgcColors.ok)),
                ]),
                ClipRRect(
                  borderRadius: EgcRadius.pill,
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: EgcColors.bg3,
                    valueColor: AlwaysStoppedAnimation<Color>(progress >= 1.0 ? EgcColors.ok : EgcColors.primary),
                  ),
                ),
                const SizedBox(height: 2),
                Text('${(progress * 100).toStringAsFixed(0)}% remboursé', style: const TextStyle(fontSize: 9, color: EgcColors.ink3)),
              ]),
            );
          },
        );
      },
    );
  }

  Widget _catRequestsTab() => StreamBuilder<QuerySnapshot>(
    stream: FirebaseFirestore.instance.collection('cat_change_requests')
        .orderBy('createdAt', descending: true).snapshots(),
    builder: (ctx, snap) {
      if (snap.hasError) return _errWidget(snap.error);
      if (!snap.hasData) return _loadingWidget();
      final docs = snap.data!.docs;
      if (docs.isEmpty) return _emptyWidget('Aucune demande de changement');

      return ListView.separated(
        padding: const EdgeInsets.all(12), itemCount: docs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final d = docs[i].data() as Map<String, dynamic>;
          final docId = docs[i].id;
          final status = d['status'] ?? 'pending';
          final userId = d['userId'] ?? '';
          final userName = d['userName'] ?? '';
          final currentCat = d['currentCat'] ?? '';
          final requestedCat = d['requestedCat'] ?? '';
          final isPending = status == 'pending';

          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: EgcColors.bg2,
              borderRadius: EgcRadius.mdBorder,
              border: Border.all(color: isPending ? EgcColors.primaryMid : EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(radius: 18, backgroundColor: EgcColors.primaryBg,
                  child: Text(userName.isNotEmpty ? userName[0].toUpperCase() : 'U',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: EgcColors.primary))),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(userName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                  Text('Cat. $currentCat → Cat. $requestedCat',
                    style: const TextStyle(fontSize: 12, color: EgcColors.primary, fontWeight: FontWeight.w700)),
                  Text(fmtDate((d['createdAt'] as Timestamp?)?.toDate()), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
                ])),
                Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isPending ? EgcColors.primaryBg : status == 'approved' ? EgcColors.okBg : const Color(0xFFFEE2E2),
                    borderRadius: EgcRadius.pill),
                  child: Text(isPending ? 'En attente' : status == 'approved' ? 'Approuvée' : 'Refusée',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                      color: isPending ? EgcColors.primary : status == 'approved' ? EgcColors.ok : EgcColors.err))),
              ]),
              if (!isPending)
                Align(alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: const Text('Confirmer'),
                          content: Text('Supprimer la demande de ' + userName + ' (Cat. ' + currentCat + ' → Cat. ' + requestedCat + ') ?'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(_, false), child: const Text('Annuler')),
                            TextButton(onPressed: () => Navigator.pop(_, true), child: const Text('Supprimer', style: TextStyle(color: EgcColors.err))),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await FirebaseFirestore.instance.collection('cat_change_requests').doc(docId).delete();
                        if (context.mounted) showSnack(context, 'Demande supprimee');
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 16, color: EgcColors.err),
                    label: const Text('Supprimer', style: TextStyle(fontSize: 12, color: EgcColors.err)),
                  )),
              if (isPending)
                Row(children: [
                  Expanded(child: ElevatedButton(
                    onPressed: () async {
                      final userSnap = await FirebaseFirestore.instance.collection('users').doc(userId).get();
                      final coll = userSnap.exists ? 'users' : 'vendeurs';
                      await FirebaseFirestore.instance.collection(coll).doc(userId).update({
                        'creditCat': requestedCat, 'updatedAt': FieldValue.serverTimestamp()
                      });
                      await FirebaseFirestore.instance.collection('cat_change_requests').doc(docId).update({
                        'status': 'approved', 'approvedAt': FieldValue.serverTimestamp()
                      });
                      await FirebaseFirestore.instance.collection('notifications').add({
                        'userId': userId,
                        'type': 'cat_change',
                        'title': 'Categorie mise a jour',
                        'message': 'Votre demande de passage a Cat. ' + requestedCat + ' a ete approuvee !',
                        'read': false,
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                      if (context.mounted) showSnack(context, 'Categorie mise a jour pour ' + userName);
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: EgcColors.ok),
                    child: const Text('Valider'),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: ElevatedButton(
                    onPressed: () async {
                      await FirebaseFirestore.instance.collection('cat_change_requests').doc(docId).update({'status': 'rejected', 'rejectedAt': FieldValue.serverTimestamp()});
                      await FirebaseFirestore.instance.collection('notifications').add({
                        'userId': userId,
                        'type': 'cat_change',
                        'title': 'Demande refusée ❌',
                        'message': 'Votre demande de passage à Cat. ' + requestedCat + ' a été refusée.',
                        'read': false,
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                      if (context.mounted) showSnack(context, 'Demande refusee');
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: EgcColors.err),
                    child: const Text('Refuser'),
                  )),
                ]),
            ]),
          );
        });
    });
}
