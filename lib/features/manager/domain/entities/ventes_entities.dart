/// Une période agrégée (jour, semaine, mois, trimestre ou année).
class PeriodeVentes {
  const PeriodeVentes({
    required this.label,
    required this.dateDebut,
    required this.ventes,
    required this.achats,
    required this.marge,
    required this.nbCommandes,
  });

  final String label;
  final DateTime dateDebut;
  final int ventes;
  final int achats;
  final int marge;
  final int nbCommandes;

  bool get sansActivite => ventes == 0 && achats == 0;
}

/// Granularités disponibles dans la vue Ventes.
enum GranulariteVentes {
  jour('Jour', 'jour'),
  semaine('Semaine', 'semaine'),
  mois('Mois', 'mois'),
  trimestre('Trimestre', 'trimestre'),
  annee('Année', 'annee');

  const GranulariteVentes(this.libelle, this.code);
  final String libelle;
  final String code;
}
