import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rmobile/core/themes/app_colors.dart';
import 'package:rmobile/core/themes/statut_couleurs.dart';
import 'package:rmobile/core/utils/format.dart';
import 'package:rmobile/core/widgets/pastille_statut.dart';
import 'package:rmobile/features/accueil/model/loyer_model.dart';
import 'package:rmobile/features/paiement/model/transaction_saspay_model.dart';
import 'package:rmobile/features/paiement/viewmodel/declaration_paiement_viewmodel.dart';
import 'package:url_launcher/url_launcher.dart';

/// Ouvre la feuille de paiement d'un loyer (paiement en ligne SasPay ou
/// déclaration d'un versement).
/// Renvoie `true` lorsque le paiement a bien été enregistré ou confirmé.
Future<bool?> afficherDeclarationPaiement(
  BuildContext context,
  LoyerModel loyer,
) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DeclarationPaiementSheet(loyer: loyer),
  );
}

class DeclarationPaiementSheet extends StatefulWidget {
  final LoyerModel loyer;

  const DeclarationPaiementSheet({super.key, required this.loyer});

  @override
  State<DeclarationPaiementSheet> createState() =>
      _DeclarationPaiementSheetState();
}

class _DeclarationPaiementSheetState extends State<DeclarationPaiementSheet>
    with WidgetsBindingObserver {
  static const int _maxTentatives = 60;
  static const Duration _intervalleSuivi = Duration(seconds: 5);

  late final DeclarationPaiementViewModel _viewModel;
  Timer? _minuterie;
  int _tentatives = 0;
  String? _urlOuverte;
  bool _otpConfirmationVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewModel = DeclarationPaiementViewModel(loyer: widget.loyer);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _arreterSuivi();
    _viewModel.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Au retour de la page de paiement externe, on revérifie sans attendre.
    if (state == AppLifecycleState.resumed &&
        _viewModel.transaction?.estEnAttente == true) {
      _rafraichirStatut(silencieux: true);
    }
  }

  void _demarrerSuivi() {
    _arreterSuivi();
    _tentatives = 0;
    _minuterie = Timer.periodic(_intervalleSuivi, (_) {
      _rafraichirStatut(silencieux: true);
    });
  }

  void _arreterSuivi() {
    _minuterie?.cancel();
    _minuterie = null;
  }

  void _traiterResultat(ResultatPaiementSaspay? resultat) {
    if (resultat == null || !mounted) return;

    switch (resultat) {
      case ResultatPaiementSaspay.reussi:
        _arreterSuivi();
        Navigator.of(context).pop(true);
        return;
      case ResultatPaiementSaspay.enAttente:
        return;
      case ResultatPaiementSaspay.echoue:
      case ResultatPaiementSaspay.annule:
        _arreterSuivi();
        return;
    }
  }

  Future<void> _rafraichirStatut({bool silencieux = false}) async {
    if (!mounted || _viewModel.isLoading || _viewModel.transaction == null) {
      return;
    }

    _tentatives++;
    final resultat = await _viewModel.rafraichirStatut(silencieux: silencieux);
    if (!mounted) return;

    _traiterResultat(resultat);

    if (resultat == ResultatPaiementSaspay.enAttente &&
        _tentatives >= _maxTentatives) {
      _arreterSuivi();
      _viewModel.marquerSuiviEpuise();
    }
  }

  Future<void> _verifierMaintenant() async {
    _tentatives = 0;
    if (_minuterie == null) {
      _demarrerSuivi();
    }
    await _rafraichirStatut();
  }

  Future<void> _ouvrirPagePaiement(String? url) async {
    if (url == null || url.isEmpty) return;

    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      _viewModel.signalerErreur("L'adresse de paiement est invalide.");
      return;
    }

    try {
      final ouvert = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!ouvert) {
        _viewModel.signalerErreur(
          "Impossible d'ouvrir la page de paiement. Réessayez ou choisissez un autre moyen.",
        );
      }
    } catch (_) {
      _viewModel.signalerErreur(
        "Impossible d'ouvrir la page de paiement. Réessayez ou choisissez un autre moyen.",
      );
    }
  }

  Future<void> _ouvrirUrlSiNecessaire() async {
    final url = _viewModel.transaction?.urlPaiement;
    if (url == null || url.isEmpty || url == _urlOuverte) return;
    _urlOuverte = url;
    await _ouvrirPagePaiement(url);
  }

  Future<void> _payerEnLigne() async {
    FocusScope.of(context).unfocus();
    final resultat = await _viewModel.payerEnLigne();
    if (!mounted || resultat == null) return;

    if (resultat == ResultatPaiementSaspay.reussi) {
      Navigator.of(context).pop(true);
      return;
    }

    if (resultat == ResultatPaiementSaspay.enAttente) {
      // Si SasPay fournit une page de paiement (checkout_url), elle doit être
      // ouverte pour que le paiement ait lieu.
      await _ouvrirUrlSiNecessaire();
      if (!mounted) return;
      _demarrerSuivi();
    }
  }

  Future<void> _confirmerOtp() async {
    FocusScope.of(context).unfocus();
    final resultat = await _viewModel.confirmerOtp();
    if (!mounted || resultat == null) return;

    _traiterResultat(resultat);

    if (resultat == ResultatPaiementSaspay.enAttente && _minuterie == null) {
      _demarrerSuivi();
    }
  }

  Future<void> _relancer() async {
    FocusScope.of(context).unfocus();
    final resultat = await _viewModel.relancer();
    if (!mounted || resultat == null) return;

    if (resultat == ResultatPaiementSaspay.reussi) {
      Navigator.of(context).pop(true);
      return;
    }

    if (resultat == ResultatPaiementSaspay.enAttente) {
      await _ouvrirUrlSiNecessaire();
      if (!mounted) return;
      _demarrerSuivi();
    }
  }

  Future<void> _annulerDemande() async {
    final ok = await _viewModel.annuler();
    if (ok && mounted) {
      Navigator.of(context).pop(false);
    }
  }

  void _reinitialiser() {
    setState(() => _otpConfirmationVisible = false);
    _viewModel.reinitialiserTransaction();
  }

  Future<void> _enregistrer() async {
    FocusScope.of(context).unfocus();
    final succes = await _viewModel.enregistrer();
    if (succes && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, child) {
        final enLigne = _viewModel.mode == ModePaiementSheet.enLigne;

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.blanc,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _entete(),
                    const SizedBox(height: 16),
                    _resumeLoyer(),
                    if (_viewModel.enLigneDisponible &&
                        _viewModel.transaction == null) ...[
                      const SizedBox(height: 16),
                      _selecteurMode(enLigne),
                    ],
                    const SizedBox(height: 20),
                    if (enLigne)
                      ..._contenuEnLigne()
                    else
                      ..._contenuDeclaration(),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _entete() {
    final enLigne = _viewModel.mode == ModePaiementSheet.enLigne;
    final titre = _viewModel.transaction != null
        ? 'Paiement en ligne'
        : enLigne && _viewModel.enLigneDisponible
        ? 'Payer mon loyer'
        : 'Déclarer un paiement';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titre,
                style: const TextStyle(
                  color: AppColors.bleuprofond,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _viewModel.loyer.moisLisible,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        PastilleStatut(
          libelle: libelleStatutLoyer(_viewModel.loyer.statut),
          couleur: couleurStatutLoyer(_viewModel.loyer.statut),
        ),
        IconButton(
          onPressed: _viewModel.isLoading
              ? null
              : () => Navigator.of(context).pop(false),
          icon: Icon(Icons.close_rounded, color: Colors.grey.shade500),
        ),
      ],
    );
  }

  Widget _resumeLoyer() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F6FB),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _MontantResume(
            libelle: 'Loyer du',
            montant: _viewModel.loyer.montantDu,
          ),
          _separateur(),
          _MontantResume(
            libelle: 'Déjà reçu',
            montant: _viewModel.loyer.montantRecu,
          ),
          _separateur(),
          _MontantResume(
            libelle: 'Reste',
            montant: _viewModel.loyer.reste,
            enAvant: true,
          ),
        ],
      ),
    );
  }

  Widget _selecteurMode(bool enLigne) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F6FB),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ongletMode(
              libelle: 'Payer en ligne',
              icone: Icons.credit_card_rounded,
              selectionne: enLigne,
              onTap: () =>
                  _viewModel.changerModeSheet(ModePaiementSheet.enLigne),
            ),
          ),
          Expanded(
            child: _ongletMode(
              libelle: 'Déclarer un versement',
              icone: Icons.edit_note_rounded,
              selectionne: !enLigne,
              onTap: () =>
                  _viewModel.changerModeSheet(ModePaiementSheet.declaration),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ongletMode({
    required String libelle,
    required IconData icone,
    required bool selectionne,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _viewModel.isLoading ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selectionne ? AppColors.blanc : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: selectionne
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icone,
              size: 16,
              color: selectionne
                  ? AppColors.bleuBouton
                  : Colors.grey.shade600,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selectionne
                      ? AppColors.bleuBouton
                      : Colors.grey.shade600,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _contenuEnLigne() {
    if (_viewModel.chargementMoyens) {
      return [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 30),
          child: Center(
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
        Center(
          child: Text(
            'Chargement des moyens de paiement…',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
          ),
        ),
      ];
    }

    final transaction = _viewModel.transaction;
    if (transaction != null) {
      return _suiviTransaction(transaction);
    }

    final moyen = _viewModel.moyenSelectionne;

    return [
      _etiquette('Montant à payer'),
      const SizedBox(height: 8),
      _champMontant(),
      if (_viewModel.moyens.isNotEmpty) ...[
        const SizedBox(height: 20),
        _etiquette('Réseau de paiement'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _viewModel.moyens.map((element) {
            final selectionne =
                _viewModel.moyenSelectionne?.reseauCode == element.reseauCode;
            return ChoiceChip(
              label: Text(element.reseauNom),
              selected: selectionne,
              onSelected: _viewModel.isLoading
                  ? null
                  : (_) => _viewModel.choisirMoyen(element),
              selectedColor: const Color(0xFFEDF1FC),
              backgroundColor: const Color(0xFFF9FAFB),
              checkmarkColor: AppColors.bleuBouton,
              side: BorderSide(
                color: selectionne
                    ? AppColors.bleuBouton
                    : Colors.grey.shade300,
              ),
              labelStyle: TextStyle(
                color: selectionne
                    ? AppColors.bleuBouton
                    : Colors.grey.shade700,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            );
          }).toList(),
        ),
        if (moyen != null &&
            (moyen.montantMin != null || moyen.montantMax != null)) ...[
          const SizedBox(height: 10),
          Text(
            _texteBornes(moyen.montantMin, moyen.montantMax),
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
      if (moyen != null && moyen.otpRequis) ...[
        const SizedBox(height: 18),
        _etiquette('Code OTP (${moyen.reseauNom})'),
        if (moyen.otpInstructions != null) ...[
          const SizedBox(height: 4),
          Text(
            moyen.otpInstructions!,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _viewModel.otpController,
          keyboardType: TextInputType.number,
          onChanged: (_) => _viewModel.clearError(),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(12),
          ],
          style: const TextStyle(
            color: AppColors.bleuprofond,
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
          ),
          decoration: _decorationChamp(hint: 'Code généré par votre réseau'),
        ),
      ],
      if (_viewModel.errorMessage != null) ...[
        const SizedBox(height: 12),
        _texteErreur(_viewModel.errorMessage!),
      ],
      const SizedBox(height: 20),
      ListenableBuilder(
        listenable: _viewModel.montantController,
        builder: (context, child) {
          final montant =
              int.tryParse(
                _viewModel.montantController.text.replaceAll(RegExp(r'\D'), ''),
              ) ??
              0;
          return _boutonPrincipal(
            libelle: montant > 0
                ? 'Payer ${formaterMontant(montant)}'
                : 'Payer en ligne',
            onPressed: _payerEnLigne,
          );
        },
      ),
      const SizedBox(height: 8),
      Text(
        'Vous serez redirigé vers la page sécurisée SasPay. Votre loyer est mis à jour uniquement lorsque le paiement est confirmé.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.grey.shade500,
          fontSize: 11.5,
          height: 1.35,
        ),
      ),
    ];
  }

  List<Widget> _suiviTransaction(TransactionSaspayModel transaction) {
    if (transaction.estReussi) {
      return [
        _encart(
          couleurFond: const Color(0xFFECFDF5),
          couleurIcone: const Color(0xFF16A34A),
          icone: Icons.check_circle_outline_rounded,
          titre: 'Paiement confirmé',
          texte:
              'Votre paiement de ${formaterMontant(transaction.montant)} a bien été enregistré.',
        ),
        const SizedBox(height: 18),
        _boutonPrincipal(
          libelle: 'Terminer',
          onPressed: () async => Navigator.of(context).pop(true),
        ),
      ];
    }

    if (transaction.estEnAttente) {
      final messageAttente = transaction.aPagePaiement
          ? 'Terminez le paiement sur la page SasPay ouverte, puis revenez ici. La confirmation est vérifiée automatiquement.'
          : 'Une demande de paiement a été envoyée sur votre téléphone'
                '${transaction.reseau != null ? ' (${transaction.reseau})' : ''}. '
                'Validez-la avec votre code Mobile Money : la confirmation est automatique.';

      return [
        _encart(
          couleurFond: const Color(0xFFEDF4FE),
          couleurIcone: AppColors.bleuBouton,
          icone: Icons.hourglass_top_rounded,
          titre: 'En attente de confirmation',
          texte: messageAttente,
          progression: true,
        ),
        if (transaction.aPagePaiement) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              onPressed: _viewModel.isLoading
                  ? null
                  : () => _ouvrirPagePaiement(transaction.urlPaiement),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text(
                'Rouvrir la page de paiement',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.bleuBouton,
                side: const BorderSide(color: AppColors.bleuBouton),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
        if (transaction.estSoftpay) ...[
          const SizedBox(height: 14),
          if (!_otpConfirmationVisible)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _viewModel.isLoading
                    ? null
                    : () => setState(() => _otpConfirmationVisible = true),
                icon: const Icon(Icons.sms_outlined, size: 17),
                label: const Text(
                  'Un code de confirmation vous a été demandé ?',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.bleuBouton,
                  padding: EdgeInsets.zero,
                ),
              ),
            )
          else ...[
            _etiquette('Code de confirmation'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _viewModel.otpConfirmationController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _viewModel.clearError(),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(12),
                    ],
                    style: const TextStyle(
                      color: AppColors.bleuprofond,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                    decoration: _decorationChamp(
                      hint: 'Code reçu par SMS ou USSD',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.bleuBouton,
                      foregroundColor: AppColors.blanc,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    onPressed: _viewModel.isLoading ? null : _confirmerOtp,
                    child: const Text(
                      'Valider',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _viewModel.isLoading
                    ? null
                    : () => setState(() => _otpConfirmationVisible = false),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.grey.shade600,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Masquer', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ],
        if (_viewModel.errorMessage != null) ...[
          const SizedBox(height: 10),
          _texteErreur(_viewModel.errorMessage!),
        ],
        if (_viewModel.suiviAutoEpuise) ...[
          const SizedBox(height: 10),
          Text(
            'La vérification automatique est en pause. Vérifiez le statut manuellement ou revenez plus tard : votre loyer sera mis à jour dès la confirmation.',
            style: TextStyle(
              color: Colors.orange.shade800,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _viewModel.isLoading ? null : _verifierMaintenant,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text(
                    'Vérifier maintenant',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.bleuprofond,
                    side: BorderSide(color: Colors.grey.shade300),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: _viewModel.isLoading ? null : _annulerDemande,
              style: TextButton.styleFrom(
                foregroundColor: Colors.red.shade600,
              ),
              child: const Text(
                'Annuler',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ];
    }

    final echec = transaction.estEchec;

    return [
      _encart(
        couleurFond: echec
            ? const Color(0xFFFEF2F2)
            : const Color(0xFFF3F4F6),
        couleurIcone: echec ? Colors.red.shade600 : Colors.grey.shade600,
        icone: echec ? Icons.error_outline_rounded : Icons.cancel_outlined,
        titre: echec ? 'Paiement non abouti' : 'Paiement annulé',
        texte:
            transaction.erreur ??
            (echec
                ? "Le paiement n'a pas abouti. Vous pouvez réessayer."
                : 'Cette demande de paiement a été annulée.'),
      ),
      if (_viewModel.errorMessage != null) ...[
        const SizedBox(height: 10),
        _texteErreur(_viewModel.errorMessage!),
      ],
      const SizedBox(height: 16),
      if (echec && transaction.estSoftpay) ...[
        _boutonPrincipal(libelle: 'Réessayer le paiement', onPressed: _relancer),
        const SizedBox(height: 10),
      ],
      SizedBox(
        width: double.infinity,
        height: 50,
        child: OutlinedButton(
          onPressed: _viewModel.isLoading ? null : _reinitialiser,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.bleuprofond,
            side: BorderSide(color: Colors.grey.shade300),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: const Text(
            'Choisir un autre moyen',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ];
  }

  List<Widget> _contenuDeclaration() {
    return [
      _etiquette('Montant versé'),
      const SizedBox(height: 8),
      _champMontant(),
      const SizedBox(height: 20),
      _etiquette('Moyen de paiement'),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: DeclarationPaiementViewModel.modes.map((mode) {
          final selectionne = _viewModel.modePaiement == mode;
          return ChoiceChip(
            label: Text(libelleModePaiement(mode)),
            selected: selectionne,
            onSelected: _viewModel.isLoading
                ? null
                : (_) => _viewModel.changerMode(mode),
            selectedColor: const Color(0xFFEDF1FC),
            backgroundColor: const Color(0xFFF9FAFB),
            checkmarkColor: AppColors.bleuBouton,
            side: BorderSide(
              color: selectionne
                  ? AppColors.bleuBouton
                  : Colors.grey.shade300,
            ),
            labelStyle: TextStyle(
              color: selectionne
                  ? AppColors.bleuBouton
                  : Colors.grey.shade700,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          );
        }).toList(),
      ),
      const SizedBox(height: 18),
      TextField(
        controller: _viewModel.noteController,
        maxLines: 2,
        maxLength: 160,
        onChanged: (_) => _viewModel.clearError(),
        decoration: InputDecoration(
          hintText: 'Référence du transfert, remarque (facultatif)',
          hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
          counterText: '',
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.bleuBouton,
              width: 1.6,
            ),
          ),
        ),
      ),
      if (_viewModel.errorMessage != null) ...[
        const SizedBox(height: 10),
        _texteErreur(_viewModel.errorMessage!),
      ],
      const SizedBox(height: 18),
      _boutonPrincipal(libelle: 'Enregistrer mon paiement', onPressed: _enregistrer),
      const SizedBox(height: 8),
      Text(
        "Votre bailleur est notifié dès l'enregistrement du versement.",
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5),
      ),
    ];
  }

  Widget _etiquette(String texte) {
    return Text(
      texte,
      style: const TextStyle(
        color: AppColors.bleuprofond,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _champMontant() {
    return TextField(
      controller: _viewModel.montantController,
      keyboardType: TextInputType.number,
      onChanged: (_) => _viewModel.clearError(),
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(9),
      ],
      style: const TextStyle(
        color: AppColors.bleuprofond,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
      decoration: InputDecoration(
        suffixText: 'FCFA',
        suffixStyle: TextStyle(
          color: Colors.grey.shade500,
          fontWeight: FontWeight.w600,
        ),
        filled: true,
        fillColor: const Color(0xFFF9FAFB),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.bleuBouton, width: 1.6),
        ),
      ),
    );
  }

  InputDecoration _decorationChamp({required String hint}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: Colors.grey.shade400,
        fontSize: 13,
        letterSpacing: 0,
      ),
      filled: true,
      fillColor: const Color(0xFFF9FAFB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.bleuBouton, width: 1.6),
      ),
    );
  }

  Widget _boutonPrincipal({
    required String libelle,
    required Future<void> Function() onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.bleuBouton,
          foregroundColor: AppColors.blanc,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: _viewModel.isLoading ? null : () => onPressed(),
        child: _viewModel.isLoading
            ? const SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(
                  color: AppColors.blanc,
                  strokeWidth: 2.5,
                ),
              )
            : Text(
                libelle,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }

  Widget _texteErreur(String message) {
    return Text(
      message,
      style: TextStyle(
        color: Colors.red.shade600,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  String _texteBornes(int? minimum, int? maximum) {
    if (minimum != null && maximum != null) {
      return 'Montant autorisé : ${formaterMontant(minimum)} à ${formaterMontant(maximum)}';
    }
    if (minimum != null) {
      return 'Montant minimum : ${formaterMontant(minimum)}';
    }
    return 'Montant maximum : ${formaterMontant(maximum!)}';
  }

  Widget _encart({
    required Color couleurFond,
    required Color couleurIcone,
    required IconData icone,
    required String titre,
    required String texte,
    bool progression = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: couleurFond,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (progression)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: couleurIcone,
                ),
              ),
            )
          else
            Icon(icone, color: couleurIcone, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titre,
                  style: const TextStyle(
                    color: AppColors.bleuprofond,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  texte,
                  style: TextStyle(
                    color: Colors.grey.shade700,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _separateur() {
    return Container(width: 1, height: 34, color: Colors.grey.shade300);
  }
}

class _MontantResume extends StatelessWidget {
  final String libelle;
  final int montant;
  final bool enAvant;

  const _MontantResume({
    required this.libelle,
    required this.montant,
    this.enAvant = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            libelle,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formaterMontant(montant).replaceAll(' FCFA', ''),
              style: TextStyle(
                color: enAvant ? AppColors.bleuBouton : AppColors.bleuprofond,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            'FCFA',
            style: TextStyle(
              color: Colors.grey.shade500,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
