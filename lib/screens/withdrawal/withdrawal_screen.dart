
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../services/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../services/firestore_service.dart';
import '../../utils/theme.dart';
import '../../utils/helpers.dart';
import '../../models/user_model.dart';
import '../../widgets/egc_button.dart';
import '../../widgets/egc_text_field.dart';
import '../../widgets/status_pill.dart';


class WithdrawalScreen extends ConsumerStatefulWidget {
  const WithdrawalScreen({super.key});
  @override
  ConsumerState<WithdrawalScreen> createState() => _WithdrawalScreenState();
}

class _WithdrawalScreenState extends ConsumerState<WithdrawalScreen> {
  final _amtC  = TextEditingController();
  final _accC  = TextEditingController();
  final _nameC = TextEditingController();
  String? _operator;
  String _type = 'referral'; // 'referral' ou 'cashback'
  bool _loading = false;
  int _filleulsActifs = 0; // filleuls dont le compte est activé et dont le bonus n'est pas encore retiré

  @override
  void initState() {
    super.initState();
    _chargerFilleulsActifs();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = ref.read(userDataProvider).valueOrNull;
      if (user != null) {
        _nameC.text = user.name;
        _accC.text = user.phone;
      }
    });
  }

  Future<void> _chargerFilleulsActifs() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final snap = await FirebaseFirestore.instance.collection('referrals').where('referrerId', isEqualTo: uid).get();
      final n = snap.docs.where((d) => d.data()['activatedAt'] != null).length;
      if (mounted) setState(() => _filleulsActifs = n);
    } catch (_) {}
  }

  @override
  void dispose() { _amtC.dispose(); _accC.dispose(); _nameC.dispose(); super.dispose(); }

  // Le bonus de bienvenue (500 F) n'est jamais retirable : on le retire du montant retirable
  double _retirableParrainage(UserModel? u) {
    final v = (u?.bonusReferral ?? 0) - 500;
    final plafond = v > 0 ? v : 0.0;
    final parFilleuls = _filleulsActifs * 500.0;
    return plafond < parFilleuls ? plafond : parFilleuls;
  }

  Future<void> _submit(UserModel? user) async {
    final amt = double.tryParse(_amtC.text.replaceAll(' ', '')) ?? 0;
    if (_type == 'referral') {
      if (amt < 1000) { showSnack(context, 'Montant minimum : 1 000 F CFA (2 filleuls actifs)', isError: true); return; }
      if (amt % 500 != 0) { showSnack(context, 'Le montant doit être un multiple de 500 F CFA', isError: true); return; }
      if (amt > _retirableParrainage(user)) { showSnack(context, 'Montant retirable insuffisant : seuls les filleuls dont le compte est activé comptent', isError: true); return; }
    } else {
      if (amt < 500) { showSnack(context, 'Montant minimum : 500 F CFA', isError: true); return; }
      if (amt > (user?.bonusCashback ?? 0)) { showSnack(context, 'Cashback insuffisant', isError: true); return; }
    }
    if (_operator == null) { showSnack(context, 'Choisissez un opérateur', isError: true); return; }
    if (_accC.text.isEmpty) { showSnack(context, 'Entrez votre numéro', isError: true); return; }
    if (_nameC.text.isEmpty) { showSnack(context, 'Entrez le nom du titulaire', isError: true); return; }
    setState(() => _loading = true);
    try {
      await FirestoreService().requestWithdrawal(
        userId: FirebaseAuth.instance.currentUser!.uid,
        userName: user?.name ?? '',
        amount: amt, method: _operator!,
        account: _accC.text, holderName: _nameC.text,
        type: _type,
      );
      _amtC.clear(); _accC.clear(); _nameC.clear();
      setState(() => _operator = null);
      if (mounted) showSnack(context, 'Demande envoyée ✓ Traitement 24-48h');
    } catch (e) {
      if (mounted) showSnack(context, 'Erreur : $e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userDataProvider);
    final wdAsync   = ref.watch(withdrawalsProvider);
    return Scaffold(
      backgroundColor: EgcColors.bg,
      appBar: AppBar(title: const Text('Retrait'), leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new, size: 18), onPressed: () => Navigator.pop(context))),
      body: userAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: EgcColors.primary)),
        error: (_,__) => const Center(child: Text('Erreur')),
        data: (user) => ListView(padding: const EdgeInsets.all(16), children: [
          // Balance
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(border: Border.all(color: EgcColors.line, width: 1.5), borderRadius: EgcRadius.mdBorder),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Solde disponible', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: EgcColors.ink3, letterSpacing: 0.4)),
              const SizedBox(height: 6),
              Text(fmtPrice(user?.bonus ?? 0), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: EgcColors.ink, letterSpacing: -0.5)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.smBorder),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('👥 Bonus parrainage', style: TextStyle(fontSize: 10, color: EgcColors.primary, fontWeight: FontWeight.w600)),
                    Text(fmtPrice(user?.bonusReferral ?? 0), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.primary)),
                  ]))),
                const SizedBox(width: 8),
                Expanded(child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: EgcColors.okBg, borderRadius: EgcRadius.smBorder),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('🎁 Cashback', style: TextStyle(fontSize: 10, color: EgcColors.ok, fontWeight: FontWeight.w600)),
                    Text(fmtPrice(user?.bonusCashback ?? 0), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: EgcColors.ok)),
                  ]))),
              ]),
              const SizedBox(height: 8),
              Text('Retirable (parrainage) : ${fmtPrice(_retirableParrainage(user))}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: EgcColors.primary)),
              const Text("Le bonus d'un filleul devient retirable quand son compte est activé. Les 500 F de bienvenue ne sont pas retirables.", style: TextStyle(fontSize: 12, color: EgcColors.ink3)),
              const Text('Retrait minimum : 1 000 F CFA (1 filleul = 500 F)', style: TextStyle(fontSize: 12, color: EgcColors.ink3)),
            ])),
          const SizedBox(height: 16),
          // Type de retrait
          Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Type de retrait', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: EgcColors.ink)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: GestureDetector(
                  onTap: () => setState(() => _type = 'referral'),
                  child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
                    color: _type == 'referral' ? EgcColors.primaryBg : EgcColors.bg,
                    borderRadius: EgcRadius.mdBorder,
                    border: Border.all(color: _type == 'referral' ? EgcColors.primary : EgcColors.line, width: 1.5)),
                    child: Column(children: [
                      const Text('👥', style: TextStyle(fontSize: 24)),
                      const SizedBox(height: 4),
                      const Text('Bonus parrainage', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
                      const Text('Filleuls actifs × 500F', style: TextStyle(fontSize: 10, color: EgcColors.ink3), textAlign: TextAlign.center),
                    ]),
                  ),
                )),
                const SizedBox(width: 10),
                Expanded(child: GestureDetector(
                  onTap: () => setState(() => _type = 'cashback'),
                  child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
                    color: _type == 'cashback' ? EgcColors.okBg : EgcColors.bg,
                    borderRadius: EgcRadius.mdBorder,
                    border: Border.all(color: _type == 'cashback' ? EgcColors.ok : EgcColors.line, width: 1.5)),
                    child: Column(children: [
                      const Text('🎁', style: TextStyle(fontSize: 24)),
                      const SizedBox(height: 4),
                      const Text('Cashback', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
                      const Text('3% sur vos achats livrés', style: TextStyle(fontSize: 10, color: EgcColors.ink3), textAlign: TextAlign.center),
                    ]),
                  ),
                )),
              ]),
            ])),
          const SizedBox(height: 16),
          // Form
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              EgcTextField(label: 'Montant (F CFA)', controller: _amtC, keyboardType: TextInputType.number, hint: 'Ex : 15000', textInputAction: TextInputAction.next),
              const SizedBox(height: 14),
              const Text('Opérateur', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EgcColors.ink2)),
              const SizedBox(height: 8),
              ...kOperators.map((op) => Padding(padding: const EdgeInsets.only(bottom: 8),
                child: GestureDetector(onTap: () => setState(() => _operator = op['value']),
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(color: _operator == op['value'] ? EgcColors.primaryBg : EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: _operator == op['value'] ? EgcColors.primary : EgcColors.line, width: 1.5)),
                    child: Row(children: [
                      Container(width: 18, height: 18, decoration: BoxDecoration(shape: BoxShape.circle, color: _operator == op['value'] ? EgcColors.primary : Colors.transparent, border: Border.all(color: _operator == op['value'] ? EgcColors.primary : EgcColors.line2, width: 1.5)),
                        child: _operator == op['value'] ? const Icon(Icons.check, size: 10, color: Colors.white) : null),
                      const SizedBox(width: 10),
                      Text(op['emoji']!, style: const TextStyle(fontSize: 22)),
                      const SizedBox(width: 10),
                      Text(op['label']!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: EgcColors.ink)),
                    ]))))),
              const SizedBox(height: 6),
              EgcTextField(label: 'Numéro de paiement', controller: _accC, keyboardType: TextInputType.phone, hint: '07XXXXXXXX', textInputAction: TextInputAction.next),
              const SizedBox(height: 14),
              EgcTextField(label: 'Nom du titulaire', controller: _nameC, hint: 'Prénom NOM', textInputAction: TextInputAction.done),
              const SizedBox(height: 8),
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: EgcColors.primaryBg, borderRadius: EgcRadius.smBorder, border: Border.all(color: EgcColors.primaryMid)),
                child: const Text('⏱ Traitement sous 24 à 48h ouvrables.', style: TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.5))),
              const SizedBox(height: 14),
              EgcButton(label: 'Envoyer la demande', onTap: () => _submit(user), loading: _loading, icon: Icons.send_outlined),
            ])),
          const SizedBox(height: 16),
          // Historique
          Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: EgcColors.bg2, borderRadius: EgcRadius.mdBorder, border: Border.all(color: EgcColors.line, width: 1.5)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Historique', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: EgcColors.ink)),
              const SizedBox(height: 10),
              wdAsync.when(
                loading: () => const Center(child: CircularProgressIndicator(color: EgcColors.primary)),
                error: (_,__) => const Text('Erreur'),
                data: (list) {
                  final filtered = list.where((w) => w.deletedByUser != true).toList();
                  if (filtered.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('Aucun retrait', style: TextStyle(color: EgcColors.ink3))));
                  return Column(children: filtered.map((w) => Dismissible(
                    key: Key(w.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(color: EgcColors.err, borderRadius: BorderRadius.circular(10)),
                      child: const Icon(Icons.delete_outline, color: Colors.white)),
                    confirmDismiss: (_) => showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Supprimer ce retrait ?'),
                        content: const Text('Cette action supprimera le retrait de votre historique.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                          TextButton(onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Supprimer', style: TextStyle(color: Color(0xFFDC2626)))),
                        ],
                      ),
                    ),
                    onDismissed: (_) async {
                      await FirebaseFirestore.instance.collection('withdrawals').doc(w.id).update({'deletedByUser': true});
                      if (context.mounted) showSnack(context, 'Retrait supprime');
                    },
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Container(width: 38, height: 38, decoration: BoxDecoration(color: EgcColors.errBg, borderRadius: BorderRadius.circular(10)),
                          child: const Center(child: Text('💸', style: TextStyle(fontSize: 18)))),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(w.method.toUpperCase() + ' — ' + w.account, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: EgcColors.ink)),
                          Text(fmtDate(w.createdAt), style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
                        ])),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('-' + fmtPrice(w.amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: EgcColors.err)),
                          StatusPill(w.status, labels: kWithdrawalStatus),
                        ]),
                      ])),
                  )).toList());
                },
              ),
            ])),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }
}
