import 'package:flutter/material.dart';
import 'package:rmobile/core/themes/app_colors.dart';
import 'package:rmobile/features/auth/view/biometric_lock_screen.dart';
import 'package:rmobile/features/auth/viewmodel/auth_viewmodel.dart';
import 'package:rmobile/features/navigationBar/view/navigation_screen.dart';

class MotDePasseScreen extends StatefulWidget {
  final AuthViewModel viewModel;

  const MotDePasseScreen({super.key, required this.viewModel});

  @override
  State<MotDePasseScreen> createState() => _MotDePasseScreenState();
}

class _MotDePasseScreenState extends State<MotDePasseScreen> {
  bool _masquerMotDePasse = true;
  bool _masquerConfirmation = true;

  bool get _creation => !widget.viewModel.motDePasseDefini;

  Future<void> _onValider() async {
    FocusScope.of(context).unfocus();

    final succes = _creation
        ? await widget.viewModel.definirMotDePasse()
        : await widget.viewModel.connecter();
    if (!succes || !mounted) return;

    final biometrie = await widget.viewModel.biometrieDisponible();
    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) => biometrie
            ? const BiometricLockScreen()
            : const NavigationScreen(),
      ),
      (route) => false,
    );
  }

  void _retour() {
    widget.viewModel
      ..clearError()
      ..motDePasseController.clear()
      ..confirmationController.clear();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, child) {
        return Scaffold(
          backgroundColor: AppColors.blanc,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 32,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: widget.viewModel.isLoading ? null : _retour,
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: const BoxDecoration(
                                color: Color(0xFFF3F4F6),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.chevron_left,
                                color: AppColors.bleuprofond,
                                size: 24,
                              ),
                            ),
                          ),

                          const SizedBox(height: 32),

                          Container(
                            width: 70,
                            height: 70,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDF1FC),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              _creation
                                  ? Icons.lock_outline_rounded
                                  : Icons.lock_open_rounded,
                              color: AppColors.bleuBouton,
                              size: 30,
                            ),
                          ),

                          const SizedBox(height: 24),

                          Text(
                            _creation
                                ? "Créez votre mot de passe"
                                : "Saisissez votre mot de passe",
                            style: const TextStyle(
                              color: AppColors.bleuprofond,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                          ),

                          const SizedBox(height: 10),

                          if (_creation)
                            RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 15,
                                  height: 1.5,
                                ),
                                children: [
                                  const TextSpan(
                                    text:
                                        "Votre numéro a été reconnu. Définissez un mot de passe pour sécuriser l'accès à votre espace.\n",
                                  ),
                                  TextSpan(
                                    text: widget.viewModel.maskedPhoneNumber,
                                    style: const TextStyle(
                                      color: AppColors.bleuprofond,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 15,
                                  height: 1.5,
                                ),
                                children: [
                                  const TextSpan(
                                    text: "Entrez le mot de passe associé au\n",
                                  ),
                                  TextSpan(
                                    text: widget.viewModel.maskedPhoneNumber,
                                    style: const TextStyle(
                                      color: AppColors.bleuprofond,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          const SizedBox(height: 28),

                          Text(
                            _creation ? "Nouveau mot de passe" : "Mot de passe",
                            style: const TextStyle(
                              color: AppColors.bleuprofond,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _ChampMotDePasse(
                            controller: widget.viewModel.motDePasseController,
                            hint: "8 caractères minimum",
                            masquer: _masquerMotDePasse,
                            onChanged: (_) => widget.viewModel.clearError(),
                            onToggle: () => setState(
                              () => _masquerMotDePasse = !_masquerMotDePasse,
                            ),
                          ),

                          if (_creation) ...[
                            const SizedBox(height: 18),
                            const Text(
                              "Confirmez le mot de passe",
                              style: TextStyle(
                                color: AppColors.bleuprofond,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _ChampMotDePasse(
                              controller: widget.viewModel.confirmationController,
                              hint: "Ressaisissez le mot de passe",
                              masquer: _masquerConfirmation,
                              onChanged: (_) => widget.viewModel.clearError(),
                              onToggle: () => setState(
                                () => _masquerConfirmation =
                                    !_masquerConfirmation,
                              ),
                            ),
                          ],

                          if (widget.viewModel.errorMessage != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              widget.viewModel.errorMessage!,
                              style: TextStyle(
                                color: Colors.red.shade600,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],

                          const SizedBox(height: 28),

                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.bleuBouton,
                                foregroundColor: AppColors.blanc,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: widget.viewModel.isLoading
                                  ? null
                                  : _onValider,
                              child: widget.viewModel.isLoading
                                  ? const SizedBox(
                                      height: 22,
                                      width: 22,
                                      child: CircularProgressIndicator(
                                        color: AppColors.blanc,
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : Text(
                                      _creation
                                          ? "Créer mon mot de passe"
                                          : "Se connecter",
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ),

                          const Spacer(),
                          const SizedBox(height: 20),

                          Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 16,
                                  color: Colors.grey.shade500,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  "Vos informations restent confidentielles",
                                  style: TextStyle(
                                    color: Colors.grey.shade500,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _ChampMotDePasse extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final bool masquer;
  final ValueChanged<String> onChanged;
  final VoidCallback onToggle;

  const _ChampMotDePasse({
    required this.controller,
    required this.hint,
    required this.masquer,
    required this.onChanged,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: masquer,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      onChanged: onChanged,
      style: TextStyle(
        color: AppColors.bleuprofond,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 1,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: Colors.grey.shade400,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 16, right: 12),
          child: Icon(
            Icons.key_rounded,
            color: Colors.grey.shade500,
            size: 20,
          ),
        ),
        suffixIcon: IconButton(
          onPressed: onToggle,
          icon: Icon(
            masquer
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            color: Colors.grey.shade500,
            size: 20,
          ),
        ),
        filled: true,
        fillColor: const Color(0xFFF3F4F6),
        contentPadding: const EdgeInsets.symmetric(
          vertical: 18,
          horizontal: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: AppColors.bleuBouton,
            width: 1.5,
          ),
        ),
      ),
    );
  }
}
