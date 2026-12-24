import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/article_model.dart';
import '../models/order_model.dart';
import '../models/user_model.dart';

class FirestoreService {
  final _db = FirebaseFirestore.instance;

  // ARTICLES
  Stream<List<ArticleModel>> publishedArticles() => _db
      .collection('articles')
      .where('status', isEqualTo: 'published')
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) {
        final all = s.docs.map(ArticleModel.fromFirestore).toList();
        // Masquer les articles sans stock
        return all.where((a) => a.stock > 0).toList();
      });

  Stream<List<ArticleModel>> vendeurArticles(String uid) => _db
      .collection('articles')
      .where('vendeurId', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(ArticleModel.fromFirestore).toList());

  static const int maxArticlesVendeur = 1000;

  Future<void> submitArticle(Map<String, dynamic> data) async {
    // Limite : 1 000 articles par vendeur (publiés + en attente)
    final deja = await _db.collection('articles')
        .where('vendeurId', isEqualTo: data['vendeurId'])
        .where('status', whereIn: ['published', 'pending'])
        .count().get();
    if ((deja.count ?? 0) >= maxArticlesVendeur) {
      throw Exception('Limite atteinte : $maxArticlesVendeur articles maximum par vendeur');
    }
    await _db.collection('articles').add({
      ...data,
      'status': 'pending',
      'imageUrl': null,
      'views': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateArticle(String id, Map<String, dynamic> data) =>
      _db.collection('articles').doc(id).update({...data, 'updatedAt': FieldValue.serverTimestamp()});

  // COMMANDES
  Stream<List<OrderModel>> userOrders(String uid) => _db
      .collection('orders')
      .where('userId', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(OrderModel.fromFirestore).toList());

  Future<String> placeOrder({
    required String userId,
    required List<CartItem> items,
    required DeliveryInfo delivery,
    required String paymentPlan,
    required String paymentMethod,
    required String paymentPhone,
  }) async {
    final orderId = 'EGC-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
    final subtotal = items.fold(0.0, (s, i) => s + i.total);
    final cashback = items.fold(0.0, (s, i) => s + i.cashbackTotal);
    final perPayment = paymentPlan == 'daily'
        ? (subtotal / 100).ceil().toDouble()
        : (subtotal / 15).ceil().toDouble();
    final coll = await _getUserColl(userId);
    final oRef = _db.collection('orders').doc();
    // Quantite totale demandee par article (un meme article peut etre repete)
    final qte = <String, int>{};
    for (final i in items) {
      qte[i.articleId] = (qte[i.articleId] ?? 0) + i.qty;
    }
    await _db.runTransaction((tx) async {
      final refs = {for (final id in qte.keys) id: _db.collection('articles').doc(id)};
      final snaps = <String, Map<String, dynamic>?>{};
      for (final e in refs.entries) {
        snaps[e.key] = (await tx.get(e.value)).data();
      }
      for (final e in qte.entries) {
        final a = snaps[e.key];
        if (a == null || a['status'] != 'published') throw Exception('Un article du panier est indisponible');
        final stock = a['stock'];
        if (stock is num && stock < e.value) {
          throw Exception('Stock insuffisant pour "${a['name']}" : ${stock.toInt()} restant(s)');
        }
      }
      tx.set(oRef, {
        'orderId': orderId,
        'userId': userId,
        'items': items.map((i) => i.toMap()).toList(),
        'subtotal': subtotal,
        'cashbackEarned': cashback,
        'paymentPlan': paymentPlan,
        'paymentAmount': perPayment,
        'paymentMethod': paymentMethod,
        'paymentPhone': paymentPhone,
        'delivery': delivery.toMap(),
        'status': 'confirmed',
        'estimatedDelivery': DateTime.now().add(const Duration(hours: 48)).toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.update(_db.collection(coll).doc(userId), {'totalOrders': FieldValue.increment(1)});
      for (final e in qte.entries) {
        tx.update(refs[e.key]!, {'stock': FieldValue.increment(-e.value)});
      }
    });
    // Notifier chaque vendeur (apres la commande, hors transaction)
    final vendeurIds = items.map((i) => i.vendeurId).toSet();
    for (final vendeurId in vendeurIds) {
      if (vendeurId.isEmpty) continue;
      final vendeurItems = items.where((i) => i.vendeurId == vendeurId).toList();
      final itemNames = vendeurItems.map((i) => i.name).take(2).join(', ');
      try {
        await _db.collection('notifications').add({
          'userId': vendeurId,
          'type': 'order',
          'title': '\u{1F6CD}\uFE0F Nouvelle commande !',
          'message': vendeurItems.length.toString() + ' article(s) : ' + itemNames,
          'read': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
    return orderId;
  }

  // BONUS
  Stream<List<BonusEntry>> bonusHistory(String uid) => _db
      .collection('bonusHistory')
      .where('userId', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .limit(30)
      .snapshots()
      .map((s) => s.docs.map(BonusEntry.fromFirestore).toList());

  // RETRAITS
  Stream<List<WithdrawalModel>> userWithdrawals(String uid) => _db
      .collection('withdrawals')
      .where('userId', isEqualTo: uid)
      .snapshots()
      .map((s) => s.docs
        .map(WithdrawalModel.fromFirestore)
        .where((w) => w.deletedByUser != true)
        .toList());

  Future<void> requestWithdrawal({
    required String userId, required String userName,
    required double amount, required String method,
    required String account, required String holderName,
    String type = 'referral',
  }) async {
    await _db.collection('withdrawals').add({
      'userId': userId, 'userName': userName, 'amount': amount,
      'method': method, 'account': account, 'name': holderName,
      'type': type,
      'status': 'pending', 'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // PARRAINAGE
  Stream<List<ReferralModel>> userReferrals(String uid) => _db
      .collection('referrals')
      .where('referrerId', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(ReferralModel.fromFirestore).toList());

  Future<void> registerReferral({
    required String referrerId, required String refereeId, required String refereeName,
  }) async {
    await _db.collection('referrals').add({
      'referrerId': referrerId, 'refereeId': refereeId,
      'name': refereeName, 'createdAt': FieldValue.serverTimestamp(),
    });
    final coll = await _getUserColl(referrerId);
    await _db.collection(coll).doc(referrerId).update({
      'bonus': FieldValue.increment(500),
      'totalEarnings': FieldValue.increment(500),
      'bonusReferral': FieldValue.increment(500),
      'totalReferrals': FieldValue.increment(1),
    });
    await _db.collection('bonusHistory').add({
      'userId': referrerId, 'type': 'referral', 'amount': 500,
      'label': 'Parrainage de $refereeName',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  // ADMIN
  Stream<List<ArticleModel>> allArticles() => _db
      .collection('articles')
      .snapshots().map((s) => s.docs.map(ArticleModel.fromFirestore).toList());

  Stream<List<UserModel>> allUsers() => _db
      .collection('users')
      .snapshots().map((s) => s.docs.map(UserModel.fromFirestore).toList());

  Stream<List<UserModel>> allVendeurs() => _db
      .collection('vendeurs')
      .snapshots().map((s) => s.docs.map(UserModel.fromFirestore).toList());

  Stream<List<OrderModel>> allOrders() {
    return _db
      .collection('orders')
      .where('status', whereIn: ['confirmed', 'processing', 'shipped', 'delivered', 'cancelled'])
      .snapshots()
      .map((s) => s.docs.map(OrderModel.fromFirestore).toList());
  }

  Stream<List<WithdrawalModel>> allWithdrawals() => _db
      .collection('withdrawals')
      .snapshots()
      .map((s) => s.docs
        .map(WithdrawalModel.fromFirestore)
        .where((w) => w.deletedByAdmin != true)
        .toList());

  Future<void> adminUpdateArticle(String id, Map<String, dynamic> data) async {
    final maj = <String, dynamic>{...data, 'updatedAt': FieldValue.serverTimestamp()};
    final ref = _db.collection('articles').doc(id);
    if (data['status'] == 'published') {
      // Un article vendeur n'a que "qty" : on l'initialise en "stock" pour qu'il apparaisse en boutique
      final a = (await ref.get()).data();
      if (a != null && a['stock'] == null) maj['stock'] = ((a['qty'] ?? 1) as num).toInt();
    }
    await ref.update(maj);
  }

  /// Plafond de cashback par article (en %), identique au formulaire vendeur.
  static const double _cashbackMax = 3;

  double _cashbackFrom(dynamic items) {
    var total = 0.0;
    for (final it in (items as List? ?? const [])) {
      final m = Map<String, dynamic>.from(it as Map);
      final cb = ((m['cb'] ?? 3) as num).toDouble().clamp(0.0, _cashbackMax).toDouble();
      final prix = ((m['price'] ?? 0) as num).toDouble();
      total += (prix * ((m['qty'] ?? 1) as num).toInt() * cb / 100).roundToDouble();
    }
    return total;
  }

  Future<void> _verifierPrix(dynamic items) async {
    for (final it in (items as List? ?? const [])) {
      final m = Map<String, dynamic>.from(it as Map);
      final aid = (m['id'] ?? '').toString();
      if (aid.isEmpty) continue;
      final a = (await _db.collection('articles').doc(aid).get()).data();
      if (a == null) continue;
      final reel = ((a['price'] ?? 0) as num).toDouble();
      final cmd = ((m['price'] ?? 0) as num).toDouble();
      if ((reel - cmd).abs() > 0.5) throw Exception('Prix suspect pour "${m['name']}" : commande ${cmd.toInt()} F, catalogue ${reel.toInt()} F. Verifiez avant de continuer.');
    }
  }

  Future<void> adminUpdateOrderStatus(String id, String status) async {
    final dateField = {
      'processing': 'processingAt',
      'shipped': 'shippedAt',
      'delivered': 'deliveredAt',
      'cancelled': 'cancelledAt',
    }[status];
    final oRef = _db.collection('orders').doc(id);
    final pre = (await oRef.get()).data();
    if (pre == null) throw Exception('Commande introuvable');
    final uid = (pre['userId'] ?? '').toString();
    if (status != 'cancelled') await _verifierPrix(pre['items']);
    final uRef = _db.collection(await _getUserColl(uid)).doc(uid);
    final retour = <DocumentReference, int>{};
    for (final it in (pre['items'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(it as Map);
      final aid = (m['id'] ?? '').toString();
      if (aid.isEmpty) continue;
      final ref = _db.collection('articles').doc(aid);
      retour[ref] = (retour[ref] ?? 0) + ((m['qty'] ?? 1) as num).toInt();
    }
    await _db.runTransaction((tx) async {
      final os = await tx.get(oRef);
      final o = os.data();
      if (o == null) throw Exception('Commande introuvable');
      final cur = (o['status'] ?? 'pending').toString();
      if (cur == status) throw Exception('Commande deja au statut demande');
      if (cur == 'delivered' || cur == 'cancelled') throw Exception('Commande deja cloturee');
      final existants = <DocumentReference>[];
      if (status == 'cancelled') {
        for (final r in retour.keys) {
          if ((await tx.get(r)).exists) existants.add(r);
        }
      }
      final maj = <String, dynamic>{'status': status, 'updatedAt': FieldValue.serverTimestamp()};
      if (dateField != null) maj[dateField] = FieldValue.serverTimestamp();
      if (status == 'delivered') {
        final cb = _cashbackFrom(o['items']);
        final oid = (o['orderId'] ?? '').toString();
        maj['cashbackEarned'] = cb;
        if (cb > 0) {
          tx.update(uRef, {
            'bonus': FieldValue.increment(cb),
            'totalEarnings': FieldValue.increment(cb),
            'cashbacks': FieldValue.increment(cb),
            'bonusCashback': FieldValue.increment(cb),
          });
          tx.set(_db.collection('bonusHistory').doc(), {
            'userId': uid, 'type': 'cashback', 'amount': cb,
            'label': 'Cashback commande ${oid.length >= 12 ? oid.substring(0, 12) : oid}',
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }
      for (final r in existants) {
        tx.update(r, {'stock': FieldValue.increment(retour[r] ?? 0)});
      }
      tx.update(oRef, maj);
    });
  }

  /// Supprime une commande : reprend le cashback (si livree), restitue le stock, retire la commande.
  /// Tout se fait en une transaction. Retourne le cashback repris.
  Future<double> adminDeleteOrder(String id) async {
    final oRef = _db.collection('orders').doc(id);
    final pre = (await oRef.get()).data();
    if (pre == null) throw Exception('Commande introuvable');
    final uid = (pre['userId'] ?? '').toString();
    final uRef = _db.collection(await _getUserColl(uid)).doc(uid);
    final oid = (pre['orderId'] ?? '').toString();
    final label = 'Cashback commande ${oid.length >= 12 ? oid.substring(0, 12) : oid}';
    final hist = await _db.collection('bonusHistory').where('userId', isEqualTo: uid).get();
    final lignes = hist.docs.where((d) => d.data()['label'] == label).map((d) => d.reference).toList();
    final retour = <DocumentReference, int>{};
    for (final it in (pre['items'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(it as Map);
      final aid = (m['id'] ?? '').toString();
      if (aid.isEmpty) continue;
      final ref = _db.collection('articles').doc(aid);
      retour[ref] = (retour[ref] ?? 0) + ((m['qty'] ?? 1) as num).toInt();
    }
    var repris = 0.0;
    await _db.runTransaction((tx) async {
      final o = (await tx.get(oRef)).data();
      if (o == null) throw Exception('Commande deja supprimee');
      final st = (o['status'] ?? 'pending').toString();
      final existants = <DocumentReference>[];
      if (st != 'cancelled') {
        for (final r in retour.keys) {
          if ((await tx.get(r)).exists) existants.add(r);
        }
      }
      final cb = st == 'delivered' ? ((o['cashbackEarned'] ?? 0) as num).toDouble() : 0.0;
      final majUser = <String, dynamic>{'totalOrders': FieldValue.increment(-1)};
      if (cb > 0) {
        majUser['bonus'] = FieldValue.increment(-cb);
        majUser['totalEarnings'] = FieldValue.increment(-cb);
        majUser['cashbacks'] = FieldValue.increment(-cb);
        majUser['bonusCashback'] = FieldValue.increment(-cb);
      }
      tx.update(uRef, majUser);
      for (final l in lignes) { tx.delete(l); }
      for (final r in existants) { tx.update(r, {'stock': FieldValue.increment(retour[r] ?? 0)}); }
      tx.delete(oRef);
      repris = cb;
    });
    return repris;
  }

  /// Valide un remplacement d'article : prix, boutique et cashback sont relus dans l'article reel.
  Future<void> adminValidateModification(String orderId) async {
    final oRef = _db.collection('orders').doc(orderId);
    final pre = (await oRef.get()).data();
    final req = pre?['modificationRequest'];
    if (pre == null || req is! Map) throw Exception('Aucune demande de modification');
    final newId = (req['newItemId'] ?? '').toString();
    if (newId.isEmpty) throw Exception('Article de remplacement invalide');
    final nRef = _db.collection('articles').doc(newId);
    final liste = (pre['items'] as List? ?? const []);
    if (liste.isEmpty) throw Exception('Commande sans article');
    final oldId = ((liste[0] as Map)['id'] ?? '').toString();
    final oldRef = oldId.isEmpty ? null : _db.collection('articles').doc(oldId);
    await _db.runTransaction((tx) async {
      final o = (await tx.get(oRef)).data();
      if (o == null || o['modificationRequest'] == null) throw Exception('Demande deja traitee');
      if ((o['status'] ?? 'confirmed').toString() != 'confirmed') {
        throw Exception('Commande deja en preparation : modification impossible');
      }
      final n = (await tx.get(nRef)).data();
      if (n == null || n['status'] != 'published') throw Exception('Article de remplacement indisponible');
      final ancien = oldRef == null ? null : await tx.get(oldRef);
      final items = (o['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final qty = ((items[0]['qty'] ?? 1) as num).toInt();
      final stock = n['stock'];
      if (stock is num && stock < qty) throw Exception('Stock insuffisant pour le nouvel article');
      final cb = ((n['cashback'] ?? 3) as num).toDouble().clamp(0.0, _cashbackMax).toDouble();
      items[0] = {
        ...items[0],
        'id': newId, 'articleId': newId, 'name': n['name'] ?? '',
        'price': ((n['price'] ?? 0) as num).toDouble(),
        'shop': n['shopName'] ?? '', 'cb': cb,
        'vendeurId': n['vendeurId'] ?? '', 'img': n['imageUrl'],
      };
      final sousTotal = items.fold<double>(
          0.0, (s, it) => s + ((it['price'] ?? 0) as num).toDouble() * ((it['qty'] ?? 1) as num).toInt());
      tx.update(oRef, {
        'items': items, 'subtotal': sousTotal, 'cashbackEarned': _cashbackFrom(items),
        'modificationValidated': true, 'modificationRequest': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (stock is num) tx.update(nRef, {'stock': FieldValue.increment(-qty)});
      if (ancien != null && ancien.exists) tx.update(oldRef!, {'stock': FieldValue.increment(qty)});
    });
  }

  Future<void> adminApproveWithdrawal(String id, String userId, double amount) async {
    final wRef = _db.collection('withdrawals').doc(id);
    final w = (await wRef.get()).data();
    if (w == null) throw Exception('Retrait introuvable');
    if ((w['status'] ?? 'pending') != 'pending') throw Exception('Retrait deja traite');
    final montant = ((w['amount'] ?? amount) as num).toDouble();
    final coll = await _getUserColl(userId);
    final uRef = _db.collection(coll).doc(userId);
    final approuve = <String, dynamic>{'status': 'approved', 'approvedAt': FieldValue.serverTimestamp()};
    if ((w['type'] ?? 'referral').toString() == 'cashback') {
      await _db.runTransaction((tx) async {
        final ws = await tx.get(wRef);
        final us = await tx.get(uRef);
        if ((ws.data()?['status'] ?? 'pending') != 'pending') throw Exception('Retrait deja traite');
        final dispo = ((us.data()?['bonusCashback'] ?? 0) as num).toDouble();
        if (montant > dispo) {
          throw Exception('Cashback insuffisant (${dispo.toStringAsFixed(0)} F disponibles)');
        }
        tx.update(wRef, approuve);
        tx.update(uRef, {
          'bonus': FieldValue.increment(-montant),
          'bonusCashback': FieldValue.increment(-montant),
        });
      });
      return;
    }
    final nb = (montant / 500).floor();
    if (nb <= 0) throw Exception('Montant invalide');
    if (nb > 240) throw Exception('Retrait trop important : a traiter en plusieurs fois');
    final all = await _db.collection('referrals')
        .where('referrerId', isEqualTo: userId)
        .orderBy('createdAt', descending: false).get();
    final actifs = <DocumentReference>[];
    for (final r in all.docs) {
      final fid = (r.data()['referredId'] ?? '') as String;
      if (fid.isEmpty) continue;
      final u = await _db.collection('users').doc(fid).get();
      final v = await _db.collection('vendeurs').doc(fid).get();
      final st = u.exists ? (u.data()?['planStatus'] ?? '') : (v.data()?['planStatus'] ?? '');
      if (st == 'active') actifs.add(r.reference);
      if (actifs.length >= nb) break;
    }
    if (actifs.length < nb) {
      throw Exception('Pas assez de filleuls actifs (${actifs.length}/$nb requis)');
    }
    final hist = await _db.collection('bonusHistory')
        .where('userId', isEqualTo: userId)
        .where('type', isEqualTo: 'referral').get();
    final lignes = hist.docs.take(nb).map((d) => d.reference).toList();
    final somme = (nb * 500).toDouble();
    await _db.runTransaction((tx) async {
      final ws = await tx.get(wRef);
      final us = await tx.get(uRef);
      if ((ws.data()?['status'] ?? 'pending') != 'pending') throw Exception('Retrait deja traite');
      final dispo = ((us.data()?['bonusReferral'] ?? 0) as num).toDouble() - 500;
      if (somme > dispo) {
        throw Exception('Solde parrainage insuffisant (${dispo.toStringAsFixed(0)} F disponibles)');
      }
      tx.update(wRef, approuve);
      for (final r in actifs) { tx.delete(r); }
      for (final l in lignes) { tx.delete(l); }
      tx.update(uRef, {
        'totalReferrals': FieldValue.increment(-nb),
        'bonus': FieldValue.increment(-somme),
        'totalEarnings': FieldValue.increment(-somme),
        'bonusReferral': FieldValue.increment(-somme),
      });
    });
  }

  Future<void> adminRejectWithdrawal(String id, String userId, double amount) async {
    final wRef = _db.collection('withdrawals').doc(id);
    await _db.runTransaction((tx) async {
      final ws = await tx.get(wRef);
      if ((ws.data()?['status'] ?? 'pending') != 'pending') throw Exception('Retrait deja traite');
      tx.update(wRef, {'status': 'rejected', 'rejectedAt': FieldValue.serverTimestamp()});
    });
  }

  /// Parrainage validé : à l'activation du compte du filleul, on marque sa fiche de parrainage
  /// et on ajoute 1 au compteur du parrain, une seule fois par filleul.
  Future<void> markReferralActivated(String filleulUid) async {
    final snap = await _db.collection('referrals').where('referredId', isEqualTo: filleulUid).get();
    for (final r in snap.docs) {
      if (r.data()['activatedAt'] != null) continue;
      final referrerId = (r.data()['referrerId'] ?? '').toString();
      if (referrerId.isEmpty) continue;
      final coll = await _getUserColl(referrerId);
      final batch = _db.batch();
      batch.update(r.reference, {'activatedAt': FieldValue.serverTimestamp()});
      batch.update(_db.collection(coll).doc(referrerId), {'parrainagesCumules': FieldValue.increment(1)});
      await batch.commit();
    }
  }

  Future<void> adminActivateUser(String id, String coll) async {
    final expiry = DateTime.now().add(const Duration(days: 365)).toIso8601String();
    await _db.collection(coll).doc(id).update({
      'planStatus': 'active', 'planExpiry': expiry,
      'activatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<String> _getUserColl(String uid) async {
    final snap = await _db.collection('users').doc(uid).get();
    return snap.exists ? 'users' : 'vendeurs';
  }
}
