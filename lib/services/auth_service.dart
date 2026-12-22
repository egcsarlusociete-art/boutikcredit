import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import '../utils/helpers.dart';

class AuthService {
  final _auth = FirebaseAuth.instance;
  final _db   = FirebaseFirestore.instance;

  Stream<User?> get authStream => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;
  String? get uid => _auth.currentUser?.uid;

  Future<void> signIn(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
  }

  Future<void> register({
    required String email,
    required String password,
    required String name,
    required String phone,
    required String city,
    required String plan,
    String creditCat = 'A1',
    String referralCode = '',
    String shopName = '',
    String location = '',
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(), password: password);
    final uid = cred.user!.uid;
    final collection = plan == 'seller' ? 'vendeurs' : 'users';
    final expiry = DateTime.now().add(const Duration(days: 365));
    try {
      final data = {
        'uid': uid, 'name': name.trim(), 'email': email.trim(),
        'phone': phone.trim(), 'city': city, 'plan': plan,
        'planStatus': 'pending', 'planExpiry': expiry.toIso8601String(),
        'bonus': 500.0, 'totalEarnings': 500.0, 'cashbacks': 0.0,
        'bonusReferral': 500.0, 'bonusCashback': 0.0,
        'totalOrders': 0, 'totalReferrals': 0, 'parrainagesCumules': 0,
        'referralCode': await _codeUnique(),
        'creditCat': creditCat,
        'referredBy': referralCode.isNotEmpty ? referralCode : null,
        'cgvAccepted': false,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (plan == 'seller') {
        data['shopName'] = shopName.isNotEmpty ? shopName : name;
        data['location'] = location;
        data['articlesCount'] = 0;
      }
      await _db.collection(collection).doc(uid).set(data);
    } catch (e) {
      // Aucun compte Auth orphelin si le profil n'a pas pu etre cree
      try { await cred.user!.delete(); } catch (_) {}
      rethrow;
    }
    try {
      await _db.collection('bonusHistory').add({
        'userId': uid, 'type': 'welcome', 'amount': 500,
        'label': 'Bonus de bienvenue BoutikCredit',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
    if (referralCode.isNotEmpty) {
      await _crediterParrain(uid, name.trim(), referralCode);
    }
  }

  /// Genere un code de parrainage qui n'existe pas encore (5 essais).
  Future<String> _codeUnique() async {
    var code = generateReferralCode();
    for (var i = 0; i < 5; i++) {
      try {
        final u = await _db.collection('users')
            .where('referralCode', isEqualTo: code).limit(1).get();
        final v = await _db.collection('vendeurs')
            .where('referralCode', isEqualTo: code).limit(1).get();
        if (u.docs.isEmpty && v.docs.isEmpty) return code;
      } catch (_) {
        return code;
      }
      code = generateReferralCode();
    }
    return code;
  }

  /// Credite le parrain en UN lot : tout passe ou rien ne passe.
  Future<void> _crediterParrain(String uid, String nom, String code) async {
    try {
      var coll = 'users';
      var snap = await _db.collection('users')
          .where('referralCode', isEqualTo: code).limit(1).get();
      if (snap.docs.isEmpty) {
        coll = 'vendeurs';
        snap = await _db.collection('vendeurs')
            .where('referralCode', isEqualTo: code).limit(1).get();
      }
      if (snap.docs.isEmpty) return;
      final parrainId = snap.docs.first.id;
      if (parrainId == uid) return;
      final batch = _db.batch();
      batch.update(_db.collection(coll).doc(parrainId), {
        'bonus': FieldValue.increment(500),
        'totalEarnings': FieldValue.increment(500),
        'bonusReferral': FieldValue.increment(500),
        'totalReferrals': FieldValue.increment(1),
      });
      batch.set(_db.collection('bonusHistory').doc(), {
        'userId': parrainId, 'type': 'referral', 'amount': 500,
        'label': 'Parrainage de $nom',
        'createdAt': FieldValue.serverTimestamp(),
      });
      batch.set(_db.collection('referrals').doc(), {
        'referrerId': parrainId, 'referredId': uid, 'name': nom,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    } catch (_) {
      // Le compte est cree : un echec de parrainage n'annule pas l'inscription.
    }
  }

  Future<void> signOut() => _auth.signOut();

  Stream<UserModel?> userStream(String uid) async* {
    yield* _db.collection('users').doc(uid).snapshots().asyncMap((snap) async {
      if (snap.exists) return UserModel.fromFirestore(snap);
      final vSnap = await _db.collection('vendeurs').doc(uid).get();
      if (vSnap.exists) return UserModel.fromFirestore(vSnap);
      return null;
    });
  }

  Future<String> getUserCollection(String uid) async {
    final snap = await _db.collection('users').doc(uid).get();
    return snap.exists ? 'users' : 'vendeurs';
  }

  Future<void> resetPassword(String email) =>
    _auth.sendPasswordResetEmail(email: email.trim());
}
