import 'package:flutter/material.dart';

import '../../connectors/connector.dart';
import '../../connectors/moodle/moodle_api_transport.dart';
import 'inline_error_banner.dart';

/// Structured validation and sign-in error state for Moodle credential forms.
class MoodleFormErrors {
  const MoodleFormErrors({
    this.banner,
    this.url,
    this.username,
    this.password,
    this.token,
    this.highlightAuthFields = false,
  });

  final String? banner;
  final String? url;
  final String? username;
  final String? password;
  final String? token;
  final bool highlightAuthFields;

  bool get hasAny =>
      banner != null ||
      url != null ||
      username != null ||
      password != null ||
      token != null ||
      highlightAuthFields;

  MoodleFormErrors copyWith({
    String? banner,
    bool clearBanner = false,
    String? url,
    bool clearUrl = false,
    String? username,
    bool clearUsername = false,
    String? password,
    bool clearPassword = false,
    String? token,
    bool clearToken = false,
    bool? highlightAuthFields,
  }) => MoodleFormErrors(
    banner: clearBanner ? null : (banner ?? this.banner),
    url: clearUrl ? null : (url ?? this.url),
    username: clearUsername ? null : (username ?? this.username),
    password: clearPassword ? null : (password ?? this.password),
    token: clearToken ? null : (token ?? this.token),
    highlightAuthFields: highlightAuthFields ?? this.highlightAuthFields,
  );
}

/// Validates required Moodle inputs locally before sending any network request.
MoodleFormErrors? validateMoodleCredentials({
  required String url,
  required bool useToken,
  String username = '',
  String password = '',
  String token = '',
}) {
  final urlErr = url.trim().isEmpty ? 'Enter your Moodle URL.' : null;
  if (useToken) {
    final tokenErr =
        token.trim().isEmpty ? 'Enter your Moodle security key.' : null;
    if (urlErr == null && tokenErr == null) return null;
    return MoodleFormErrors(url: urlErr, token: tokenErr);
  }
  final userErr =
      username.trim().isEmpty ? 'Enter your Moodle username.' : null;
  final passErr = password.isEmpty ? 'Enter your Moodle password.' : null;
  if (urlErr == null && userErr == null && passErr == null) return null;
  return MoodleFormErrors(url: urlErr, username: userErr, password: passErr);
}

/// Maps any Moodle sign-in exception into clean inline banner / field feedback.
MoodleFormErrors mapMoodleSignInError(Object error) {
  final message = formatUserError(
    error,
    fallback: 'Could not sign in to Moodle. Check your details and try again.',
  );
  if (error is MoodleException) {
    if (error.kind == ConnectorErrorKind.invalidFormat) {
      return MoodleFormErrors(url: message);
    }
    if (error.isAuthExpired) {
      return MoodleFormErrors(banner: message, highlightAuthFields: true);
    }
    return MoodleFormErrors(banner: message);
  }
  return MoodleFormErrors(banner: message);
}

/// Owns text controllers, focus nodes, and inline error state for a Moodle form.
class MoodleSignInController extends ChangeNotifier {
  final urlCtrl = TextEditingController();
  final userCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final tokenCtrl = TextEditingController();
  final urlFocus = FocusNode();
  final userFocus = FocusNode();
  final passFocus = FocusNode();
  final tokenFocus = FocusNode();
  final errorKey = GlobalKey();

  MoodleFormErrors _errors = const MoodleFormErrors();
  MoodleFormErrors get errors => _errors;

  /// Validates locally, focusing the first missing input on failure.
  bool validate({required bool useToken}) {
    final next = validateMoodleCredentials(
      url: urlCtrl.text,
      useToken: useToken,
      username: userCtrl.text,
      password: passCtrl.text,
      token: tokenCtrl.text,
    );
    if (next == null) {
      clearErrors();
      return true;
    }
    _errors = next;
    notifyListeners();
    if (next.url != null) {
      urlFocus.requestFocus();
    } else if (next.token != null) {
      tokenFocus.requestFocus();
    } else if (next.username != null) {
      userFocus.requestFocus();
    } else if (next.password != null) {
      passFocus.requestFocus();
    }
    return false;
  }

  /// Displays a thrown sign-in error inline and scrolls it into view.
  void applyError(BuildContext context, Object error) {
    final mapped = mapMoodleSignInError(error);
    _errors = mapped;
    notifyListeners();
    if (!context.mounted) return;
    if (mapped.url != null) {
      urlFocus.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
      scrollBannerIntoView(context, errorKey);
    }
  }

  void clearFieldError({
    bool url = false,
    bool username = false,
    bool password = false,
    bool token = false,
  }) {
    if (!_errors.hasAny) return;
    _errors = _errors.copyWith(
      clearBanner: true,
      clearUrl: url,
      clearUsername: username,
      clearPassword: password,
      clearToken: token,
      highlightAuthFields: false,
    );
    notifyListeners();
  }

  void clearErrors() {
    if (!_errors.hasAny) return;
    _errors = const MoodleFormErrors();
    notifyListeners();
  }

  @override
  void dispose() {
    urlCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();
    tokenCtrl.dispose();
    urlFocus.dispose();
    userFocus.dispose();
    passFocus.dispose();
    tokenFocus.dispose();
    super.dispose();
  }
}
