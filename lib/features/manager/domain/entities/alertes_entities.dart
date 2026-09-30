import 'package:equatable/equatable.dart';

class SeuilsAlertes extends Equatable {
  const SeuilsAlertes({
    required this.seuilAchatsMensuel,
    required this.alerteSoldeNegatif,
  });

  /// Seuil achats mensuels en FCFA. 0 = désactivé.
  final int seuilAchatsMensuel;
  final bool alerteSoldeNegatif;

  SeuilsAlertes copyWith({int? seuilAchatsMensuel, bool? alerteSoldeNegatif}) =>
      SeuilsAlertes(
        seuilAchatsMensuel: seuilAchatsMensuel ?? this.seuilAchatsMensuel,
        alerteSoldeNegatif: alerteSoldeNegatif ?? this.alerteSoldeNegatif,
      );

  @override
  List<Object?> get props => [seuilAchatsMensuel, alerteSoldeNegatif];
}
