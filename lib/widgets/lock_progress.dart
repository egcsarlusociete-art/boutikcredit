import 'package:flutter/material.dart';
import '../utils/theme.dart';
import '../utils/helpers.dart';

/// Carte du verrou de commande : 20 parrainages cumulés (10 000 F) pour pouvoir commander.
class LockProgressCard extends StatelessWidget {
  final int parrainages;
  const LockProgressCard({super.key, required this.parrainages});

  static const int objectif = 20;

  @override
  Widget build(BuildContext context) {
    final ouvert = parrainages >= objectif;
    final reste = ouvert ? 0 : objectif - parrainages;
    final progress = (parrainages / objectif).clamp(0.0, 1.0);
    final couleur = ouvert ? EgcColors.ok : EgcColors.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: ouvert ? EgcColors.okBg : EgcColors.primaryBg,
        borderRadius: EgcRadius.mdBorder,
        border: Border.all(color: ouvert ? EgcColors.ok : EgcColors.primaryMid, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ouvert ? '✅ Commandes débloquées' : '🔒 Commandes verrouillées',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: couleur)),
        const SizedBox(height: 6),
        Text(
          ouvert
            ? 'Vous avez atteint 20 parrainages : vous pouvez commander.'
            : 'Gagnez 10 000 F de parrainage (20 filleuls) pour débloquer vos commandes.',
          style: const TextStyle(fontSize: 11, color: EgcColors.ink2)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(50),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: EgcColors.line,
            valueColor: AlwaysStoppedAnimation<Color>(couleur),
          ),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('$parrainages / $objectif parrainages',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: couleur)),
          if (!ouvert)
            Text('Reste ${fmtPrice(reste * 500)}',
              style: const TextStyle(fontSize: 11, color: EgcColors.ink3)),
        ]),
      ]),
    );
  }
}
