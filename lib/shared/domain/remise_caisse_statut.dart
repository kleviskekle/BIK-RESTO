enum RemiseCaisseStatut {
  enAttente('en_attente'),
  validee('validee'),
  refusee('refusee');

  const RemiseCaisseStatut(this.code);
  final String code;

  static RemiseCaisseStatut? depuisCode(String? code) => switch (code) {
        'en_attente' => RemiseCaisseStatut.enAttente,
        'validee'    => RemiseCaisseStatut.validee,
        'refusee'    => RemiseCaisseStatut.refusee,
        _            => null,
      };
}
