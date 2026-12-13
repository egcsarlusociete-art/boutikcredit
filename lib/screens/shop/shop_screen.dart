import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../services/providers.dart';
import '../../models/article_model.dart';
import '../../utils/theme.dart';
import '../../models/credit_category.dart' as cc;
import '../../utils/helpers.dart';
import '../../widgets/product_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

// Provider articles publiés


// Provider panier (local)
final cartProvider = StateNotifierProvider<CartNotifier, List<CartItem>>((ref) => CartNotifier());

class CartNotifier extends StateNotifier<List<CartItem>> {
  String? _uid;

  CartNotifier() : super([]) {
    _uid = FirebaseAuth.instance.currentUser?.uid;
    _load();
    // Le panier suit le compte connecte : rechargement a chaque changement
    // de compte (connexion, inscription, deconnexion).
    FirebaseAuth.instance.authStateChanges().listen((u) {
      if (!mounted) return;
      if (u?.uid != _uid) {
        _uid = u?.uid;
        reload();
      }
    });
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('egc_cart_${FirebaseAuth.instance.currentUser?.uid ?? "guest"}');
    if (raw != null) {
      final list = (jsonDecode(raw) as List).map((m) => CartItem.fromMap(Map<String,dynamic>.from(m))).toList();
      state = list;
    }
    _ecouterCompte();
  }

  Future<void> _saveLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('egc_cart_${FirebaseAuth.instance.currentUser?.uid ?? "guest"}', jsonEncode(state.map((i) => i.toMap()).toList()));
  }

  Future<void> _save() async {
    await _saveLocal();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance.collection('carts').doc(uid).set({
        'items': state.map((i) => i.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  // Le panier est enregistre dans le compte : on le retrouve sur tous les appareils.
  dynamic _cartSub;

  void _ecouterCompte() {
    _cartSub?.cancel();
    _cartSub = null;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    _cartSub = FirebaseFirestore.instance.collection('carts').doc(uid).snapshots().listen((snap) {
      if (!mounted || snap.metadata.hasPendingWrites) return;
      if (FirebaseAuth.instance.currentUser?.uid != uid) return;
      if (!snap.exists) {
        // Premier passage : on envoie le panier de cet appareil, s'il y en a un.
        if (state.isNotEmpty) _save();
        return;
      }
      final raw = snap.data()?['items'];
      if (raw is! List) return;
      state = raw.map((m) => CartItem.fromMap(Map<String, dynamic>.from(m as Map))).toList();
      _saveLocal();
    }, onError: (_) {});
  }

  void add(ArticleModel a) {
    final idx = state.indexWhere((i) => i.articleId == a.id);
    if (idx >= 0) {
      final s = List.of(state); s[idx].qty++; state = s;
    } else {
      state = [...state, CartItem(articleId: a.id, name: a.name, price: a.price, cashback: a.cashback, imageUrl: a.imageUrl, shopName: a.shopName, vendeurId: a.vendeurId)];
    }
    _save();
  }

  void remove(String id) { state = state.where((i) => i.articleId != id).toList(); _save(); }
  void increment(String id) { final i = state.indexWhere((x) => x.articleId == id); if (i >= 0) { final s2 = List.of(state); s2[i].qty++; state = s2; _save(); } }
  void decrement(String id) { final i = state.indexWhere((x) => x.articleId == id); if (i >= 0) { if (state[i].qty <= 1) remove(id); else { final s3 = List.of(state); s3[i].qty--; state = s3; _save(); } } }
  void clear() { state = []; _save(); }
  Future<void> reload() async { state = []; await _load(); }

  int get totalQty => state.fold(0, (s, i) => s + i.qty);
  double get total => state.fold(0.0, (s, i) => s + i.total);
  double get totalCashback => state.fold(0.0, (s, i) => s + i.cashbackTotal);
}

class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});
  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  String _cat = 'all';
  String _search = '';
  final _searchC = TextEditingController();

  List<ArticleModel> _filter(List<ArticleModel> list) {
    var r = list;
    if (_cat != 'all') r = r.where((a) => a.category == _cat).toList();
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      r = r.where((a) => a.name.toLowerCase().contains(q) || a.shopName.toLowerCase().contains(q) || a.description.toLowerCase().contains(q) || (kCategories[a.category] ?? '').toLowerCase().contains(q) || fmtPrice(a.price).contains(q)).toList();
    }
    return r;
  }

  @override
  Widget build(BuildContext context) {
    final articlesAsync = ref.watch(publishedArticlesProvider);
    final cart = ref.watch(cartProvider);
    final cartCount = cart.fold(0, (s, i) => s + i.qty);

    return Scaffold(
      backgroundColor: EgcColors.bg,
      body: CustomScrollView(slivers: [
        // AppBar
        SliverAppBar(
          pinned: true, floating: true,
          backgroundColor: EgcColors.bg2,
          title: Image.asset('assets/images/logo_boutikcredit.png', height: 36, fit: BoxFit.contain),
          actions: [
          IconButton(
            icon: const Icon(Icons.favorite_border),
            onPressed: () => context.push('/favorites'),
          ),
            // Cloche notifications commandes
            _NotificationBell(),
            // Panier
            Stack(children: [
              IconButton(icon: const Icon(Icons.shopping_cart_outlined), onPressed: () => context.go('/cart')),
              if (cartCount > 0) Positioned(top: 6, right: 6,
                child: Container(width: 16, height: 16,
                  decoration: const BoxDecoration(color: EgcColors.primary, shape: BoxShape.circle),
                  child: Center(child: Text('$cartCount', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700))))),
            ]),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _searchC,
                onChanged: (v) => setState(() => _search = v),
                decoration: InputDecoration(
                  hintText: 'Rechercher un article, un vendeur...',
                  prefixIcon: const Icon(Icons.search, size: 18, color: EgcColors.ink3),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                  fillColor: EgcColors.bg3,
                  filled: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ),
          ),
        ),

        // Hero
        // Bannière modification commande
        SliverToBoxAdapter(child: FutureBuilder<SharedPreferences>(
          future: SharedPreferences.getInstance(),
          builder: (ctx, snap) {
            if (!snap.hasData) return const SizedBox.shrink();
            final orderId = snap.data!.getString('modifyOrderId');
            final orderRef = snap.data!.getString('modifyOrderRef');
            if (orderId == null) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.primary, width: 1.5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.swap_horiz, color: EgcColors.primary, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Mode modification — Commande #${(orderRef ?? '').substring(0, (orderRef?.length ?? 0) > 10 ? 10 : (orderRef?.length ?? 0))}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.primary))),
                  GestureDetector(
                    onTap: () async {
                      await snap.data!.remove('modifyOrderId');
                      await snap.data!.remove('modifyOrderRef');
                      setState(() {});
                    },
                    child: const Icon(Icons.close, size: 18, color: EgcColors.ink3),
                  ),
                ]),
                const SizedBox(height: 4),
                const Text('Sélectionnez un article pour remplacer celui de votre commande.', style: TextStyle(fontSize: 11, color: EgcColors.ink3)),
              ]),
            );
          },
        )),
        SliverToBoxAdapter(child: _hero(articlesAsync)),
        // Plafond credit
        SliverToBoxAdapter(child: _PlafondWidget()),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),

        // Catégories
        SliverToBoxAdapter(
          child: SizedBox(height: 42, child: ListView(
            scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: kCategories.entries.map((e) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() => _cat = e.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: _cat == e.key ? EgcColors.primary : EgcColors.bg2,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _cat == e.key ? EgcColors.primary : EgcColors.line, width: 1.5),
                  ),
                  child: Text(e.value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _cat == e.key ? Colors.white : EgcColors.ink2)),
                ),
              ),
            )).toList(),
          )),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),

        // Grille produits
        articlesAsync.when(
          loading: () => const SliverToBoxAdapter(child: Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: EgcColors.primary)))),
          error: (e, _) => SliverToBoxAdapter(child: Center(child: Padding(padding: const EdgeInsets.all(40), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Text('📦', style: TextStyle(fontSize: 48)), const SizedBox(height: 12), const Text('Chargement en cours...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: EgcColors.ink)), const SizedBox(height: 8), const Text('Vérifiez votre connexion internet', style: TextStyle(fontSize: 13, color: EgcColors.ink3))])))),
          data: (articles) {
            final filtered = _filter(articles);
            if (filtered.isEmpty) return SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(children: [
                const Text('🔍', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 12),
                const Text('Aucun article trouvé', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                Text('Essayez d\'autres filtres', style: const TextStyle(fontSize: 13, color: EgcColors.ink3)),
              ]),
            ));
            return SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 0.62),
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => ProductCard(article: filtered[i], onAddToCart: () {
                    // Vérifier plafond avant ajout
                    final user = ref.read(userDataProvider).value;
                    if (user != null) {
                      final cat = cc.kCategories.firstWhere((c) => c.id == user.creditCat, orElse: () => cc.kCategories.first);
                      final cartT = ref.read(cartProvider).fold(0.0, (s, i) => s + i.total);
                      final ordT = ref.read(userOrdersProvider).value
                          ?.where((o) => !['cancelled','delivered'].contains(o.status))
                          .fold(0.0, (s, o) => s + o.subtotal) ?? 0.0;
                      if (cartT + ordT + filtered[i].price > cat.plafond) {
                        showSnack(context, '⚠️ Plafond atteint — article dépasse votre limite de ${fmtPrice(cat.plafond)}', isError: true);
                        return;
                      }
                    }
                    ref.read(cartProvider.notifier).add(filtered[i]);
                    showSnack(context, '${filtered[i].name} ajouté au panier ✓');
                  }),
                  childCount: filtered.length,
                ),
              ),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ]),
    );
  }

  Widget _hero(AsyncValue<List<ArticleModel>> async) {
    final count = async.valueOrNull?.length ?? 0;
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: EgcColors.primary, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Marketplace EGC-SARLU', style: TextStyle(fontSize: 11, color: Colors.white70, fontWeight: FontWeight.w600, letterSpacing: 0.4)),
        const SizedBox(height: 6),
        const Text('Des milliers d\'articles,\nlivrés en 48h.', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white, height: 1.25, letterSpacing: -0.4)),
        const SizedBox(height: 4),
        const Text('Cashback garanti · Paiement étalé · Sans apport', style: TextStyle(fontSize: 11, color: Colors.white70, height: 1.4)),
        const SizedBox(height: 14),
        Row(children: [
          _stat('$count', 'Articles'),
          const SizedBox(width: 24),
          StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('vendeurs').snapshots(),
              builder: (ctx, snap) {
                final count = snap.data?.docs.length ?? 0;
                return _stat(count.toString(), 'Vendeurs');
              },
            ),
          const SizedBox(width: 24),
          _stat('48h', 'Livraison'),
        ]),
      ]),
    );
  }

  Widget _stat(String v, String l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(v, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
    Text(l, style: const TextStyle(fontSize: 11, color: Colors.white60)),
  ]);
}

class _PlafondWidget extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userDataProvider);
    final cartAsync = ref.watch(cartProvider);
    return userAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (user) {
        if (user == null) return const SizedBox.shrink();
        final cat = cc.kCategories.firstWhere((c) => c.id == user.creditCat, orElse: () => cc.kCategories.first);
        final cartTotal = cartAsync.fold(0.0, (s, i) => s + i.total);
        // Inclure les commandes déjà validées
        final ordersAsync = ref.watch(userOrdersProvider);
        final ordersTotal = ordersAsync.when(
          data: (orders) => orders
              .where((o) => !['cancelled', 'delivered'].contains(o.status))
              .fold(0.0, (s, o) => s + o.subtotal),
          loading: () => 0.0,
          error: (_, __) => 0.0,
        );
        final spent = cartTotal + ordersTotal;
        final restant = (cat.plafond - spent).clamp(0.0, cat.plafond);
        final pct = ((cat.plafond - restant) / cat.plafond).clamp(0.0, 1.0);
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: EgcColors.bg2,
            borderRadius: EgcRadius.mdBorder,
            border: Border.all(color: EgcColors.line, width: 1.5),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('💳', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Text('Plafond Catégorie ${cat.id}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
              const Spacer(),
              Text(fmtPrice(restant), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.primary)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: EgcRadius.pill,
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 6,
                backgroundColor: EgcColors.bg3,
                valueColor: AlwaysStoppedAnimation<Color>(pct > 0.8 ? EgcColors.err : EgcColors.primary),
              ),
            ),
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Panier : ${fmtPrice(cartTotal)}', style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
              Text('Plafond max : ${fmtPrice(cat.plafond)}', style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
            ]),
            if (restant == 0) ...[
              const SizedBox(height: 6),
              const Text('⚠️ Plafond atteint — vous ne pouvez plus ajouter d\'articles', style: TextStyle(fontSize: 11, color: EgcColors.err, fontWeight: FontWeight.w600)),
            ] else if (pct > 0.8) ...[
              const SizedBox(height: 6),
              Text('⚠️ Il vous reste ${fmtPrice(restant)} de disponible', style: const TextStyle(fontSize: 11, color: EgcColors.gold, fontWeight: FontWeight.w600)),
            ],
          ]),
        );
      },
    );
  }
}

// ── WIDGET CLOCHE NOTIFICATIONS ──────────────────────────────────────
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userDataProvider);
    final user = userAsync.asData?.value;
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('notifications')
          .where('userId', isEqualTo: user.uid)
          .where('read', isEqualTo: false)
          .snapshots(),
      builder: (ctx, snap) {
        final unread = snap.data?.docs ?? [];
        final badge = unread.length;
        return Stack(children: [
          IconButton(
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => showModalBottomSheet(
              context: context,
              backgroundColor: EgcColors.bg,
              isScrollControlled: true,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              builder: (_) => _NotificationsSheet(userId: user.uid),
            ),
          ),
          if (badge > 0) Positioned(top: 6, right: 6,
            child: Container(width: 16, height: 16,
              decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
              child: Center(child: Text('$badge',
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700))))),
        ]);
      },
    );
  }
}

class _NotificationsSheet extends StatelessWidget {
  final String userId;
  const _NotificationsSheet({required this.userId});

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      expand: false,
      builder: (_, ctrl) => Column(children: [
        // Handle
        Container(margin: const EdgeInsets.symmetric(vertical: 10),
          width: 40, height: 4,
          decoration: BoxDecoration(color: EgcColors.line, borderRadius: EgcRadius.pill)),
        // Header
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(children: [
            const Icon(Icons.notifications_outlined, color: EgcColors.primary),
            const SizedBox(width: 8),
            const Expanded(child: Text('Notifications', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            // Marquer tout comme lu
            TextButton.icon(
              onPressed: () async {
                final snaps = await FirebaseFirestore.instance
                    .collection('notifications')
                    .where('userId', isEqualTo: userId)
                    .where('read', isEqualTo: false)
                    .get();
                for (final d in snaps.docs) {
                  await d.reference.update({'read': true});
                }
              },
              icon: const Icon(Icons.done_all, size: 16),
              label: const Text('Tout lire', style: TextStyle(fontSize: 12)),
            ),
          ]),
        ),
        const Divider(height: 1),
        // Liste notifications
        Expanded(child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('notifications')
              .where('userId', isEqualTo: userId)
              .orderBy('createdAt', descending: true)
              .snapshots(),
          builder: (ctx, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: EgcColors.primary));
            final docs = snap.data!.docs;
            // Aussi ajouter les commandes actives
            if (docs.isEmpty) return const Center(child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('🔔', style: TextStyle(fontSize: 48)),
                SizedBox(height: 12),
                Text('Aucune notification', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: EgcColors.ink)),
                SizedBox(height: 4),
                Text('Vous serez notifié des mises à jour importantes', style: TextStyle(fontSize: 12, color: EgcColors.ink3), textAlign: TextAlign.center),
              ],
            ));

            return ListView.separated(
              controller: ctrl,
              padding: const EdgeInsets.all(12),
              itemCount: docs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx2, i) {
                final d = docs[i].data() as Map<String, dynamic>;
                final docId = docs[i].id;
                final type = d['type'] ?? '';
                final title = d['title'] ?? '';
                final message = d['message'] ?? '';
                final isRead = d['read'] ?? false;
                final date = (d['createdAt'] as Timestamp?)?.toDate();

                // Icône selon type
                final icon = type == 'cat_change' ? '📊'
                    : type == 'order' ? '📦'
                    : type == 'welcome' ? '🎉'
                    : '🔔';

                final bgColor = isRead ? EgcColors.bg2 : EgcColors.primaryBg;
                final borderColor = isRead ? EgcColors.line : EgcColors.primaryMid;

                return Dismissible(
                  key: Key(docId),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    decoration: BoxDecoration(color: EgcColors.err, borderRadius: EgcRadius.mdBorder),
                    child: const Icon(Icons.delete_outline, color: Colors.white),
                  ),
                  onDismissed: (_) async {
                    await FirebaseFirestore.instance.collection('notifications').doc(docId).delete();
                  },
                  child: GestureDetector(
                    onTap: () async {
                      if (!isRead) {
                        await FirebaseFirestore.instance.collection('notifications').doc(docId).update({'read': true});
                      }
                      if (type == 'order' && context.mounted) {
                        Navigator.pop(context);
                        context.go('/orders');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: EgcRadius.mdBorder,
                        border: Border.all(color: borderColor, width: 1.5)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(icon, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700,
                              color: isRead ? EgcColors.ink3 : EgcColors.ink))),
                            if (!isRead) Container(width: 8, height: 8,
                              decoration: const BoxDecoration(color: EgcColors.primary, shape: BoxShape.circle)),
                          ]),
                          const SizedBox(height: 4),
                          Text(message, style: const TextStyle(fontSize: 12, color: EgcColors.ink2, height: 1.4)),
                          if (date != null) ...[
                            const SizedBox(height: 4),
                            Text(fmtDate(date), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
                          ],
                        ])),
                      ]),
                    ),
                  ),
                );
              },
            );
          },
        )),
        // Footer info swipe
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('← Glissez une notification pour la supprimer', style: TextStyle(fontSize: 11, color: EgcColors.ink3), textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}
