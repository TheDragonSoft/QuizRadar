import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'inline_error_banner.dart';
import 'moodle_form_state.dart';

export 'moodle_form_state.dart';

/// Shared Moodle sign-in inputs used by Onboarding Step 2 and Settings (`UC-05.1`).
/// Places errors at the top of the form card and supports inline field errors,
/// credential highlighting on auth rejection, and accessible secret reveal toggles.
class MoodleCredentialsFields extends StatefulWidget {
  const MoodleCredentialsFields({
    super.key,
    required this.controller,
    required this.onSubmit,
    this.useToken = false,
    this.allowSideBySide = false,
    this.enabled = true,
    this.fallbackBanner,
  });

  final MoodleSignInController controller;
  final VoidCallback onSubmit;
  final bool useToken;
  final bool allowSideBySide;
  final bool enabled;
  final String? fallbackBanner;

  @override
  State<MoodleCredentialsFields> createState() =>
      _MoodleCredentialsFieldsState();
}

class _MoodleCredentialsFieldsState extends State<MoodleCredentialsFields> {
  bool _obscureSecret = true;

  @override
  void didUpdateWidget(covariant MoodleCredentialsFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.useToken != widget.useToken) {
      _obscureSecret = true;
    }
  }

  InputDecoration _authFieldDecoration(
    BuildContext context, {
    required String label,
    String? hint,
    String? errorText,
    bool highlightAuth = false,
    Widget? suffixIcon,
  }) {
    final c = context.obs;
    final showAlertBorder = highlightAuth && errorText == null;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      suffixIcon: suffixIcon,
      floatingLabelStyle: showAlertBorder ? TextStyle(color: c.critical) : null,
      enabledBorder: showAlertBorder
          ? OutlineInputBorder(
              borderRadius: ObservatoryRadius.chip,
              borderSide: BorderSide(color: c.critical, width: 1.2),
            )
          : null,
      focusedBorder: showAlertBorder
          ? OutlineInputBorder(
              borderRadius: ObservatoryRadius.chip,
              borderSide: BorderSide(color: c.critical, width: 2),
            )
          : null,
    );
  }

  Widget _secretToggle(BuildContext context, String secretLabel) {
    final c = context.obs;
    return IconButton(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      tooltip: _obscureSecret ? 'Show $secretLabel' : 'Hide $secretLabel',
      onPressed: widget.enabled
          ? () => setState(() => _obscureSecret = !_obscureSecret)
          : null,
      icon: Icon(
        _obscureSecret
            ? Icons.visibility_outlined
            : Icons.visibility_off_outlined,
        size: 20,
        color: c.inkMuted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final errors = ctrl.errors;
        final bannerText = errors.banner ?? widget.fallbackBanner;
        final highlightAuth = errors.highlightAuthFields;

        final userField = TextField(
          controller: ctrl.userCtrl,
          focusNode: ctrl.userFocus,
          enabled: widget.enabled,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.username],
          onChanged: (_) => ctrl.clearFieldError(username: true),
          decoration: _authFieldDecoration(
            context,
            label: 'Username',
            errorText: errors.username,
            highlightAuth: highlightAuth,
          ),
        );

        final passField = TextField(
          controller: ctrl.passCtrl,
          focusNode: ctrl.passFocus,
          enabled: widget.enabled,
          obscureText: _obscureSecret,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onChanged: (_) => ctrl.clearFieldError(password: true),
          onSubmitted: (_) => widget.enabled ? widget.onSubmit() : null,
          decoration: _authFieldDecoration(
            context,
            label: 'Password',
            errorText: errors.password,
            highlightAuth: highlightAuth,
            suffixIcon: _secretToggle(context, 'password'),
          ),
        );

        return AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bannerText != null) ...[
                InlineErrorBanner(key: ctrl.errorKey, message: bannerText),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: ctrl.urlCtrl,
                focusNode: ctrl.urlFocus,
                enabled: widget.enabled,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.url],
                smartDashesType: SmartDashesType.disabled,
                smartQuotesType: SmartQuotesType.disabled,
                onChanged: (_) => ctrl.clearFieldError(url: true),
                decoration: InputDecoration(
                  labelText: 'Moodle URL',
                  hintText: 'https://e-learning.youruni.edu',
                  errorText: errors.url,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.useToken)
                TextField(
                  controller: ctrl.tokenCtrl,
                  focusNode: ctrl.tokenFocus,
                  enabled: widget.enabled,
                  obscureText: _obscureSecret,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => ctrl.clearFieldError(token: true),
                  onSubmitted: (_) => widget.enabled ? widget.onSubmit() : null,
                  decoration: _authFieldDecoration(
                    context,
                    label: 'Moodle Mobile Security Key',
                    hint: 'From Moodle Preferences → Security keys',
                    errorText: errors.token,
                    highlightAuth: highlightAuth,
                    suffixIcon: _secretToggle(context, 'security key'),
                  ),
                )
              else if (widget.allowSideBySide)
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 460) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: userField),
                          const SizedBox(width: 10),
                          Expanded(child: passField),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        userField,
                        const SizedBox(height: 12),
                        passField,
                      ],
                    );
                  },
                )
              else ...[
                userField,
                const SizedBox(height: 12),
                passField,
              ],
            ],
          ),
        );
      },
    );
  }
}
