import 'exceptions.dart';
import 'property_guard.dart';
import 'text_redactor.dart';

/// What went wrong for the person. Matches the `kind` of the issue contract.
enum IssueKind {
  signInFailed('sign_in_failed'),
  signUpFailed('sign_up_failed'),
  paymentFailed('payment_failed'),
  transferFailed('transfer_failed'),
  kycFailed('kyc_failed'),
  otpFailed('otp_failed'),
  requestFailed('request_failed'),
  appError('app_error'),
  custom('custom');

  const IssueKind(this.wire);

  final String wire;
}

final _code = RegExp(r'^[a-z][a-z0-9_.]{0,63}$');
final _request = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');
final _email = RegExp(r'^[^@\s]{1,64}@[^@\s]{1,255}$');
final _phone = RegExp(r'^\+[1-9][0-9]{6,14}$');

/// Builds the body of `POST /v1/issues`. There is no way to pass a password:
/// the message is masked, property names that look like secrets are refused,
/// and an email or phone that is not well formed is left out.
Map<String, Object?> buildIssue({
  required String issueId,
  required String installId,
  required IssueKind kind,
  required DateTime at,
  String? code,
  String? message,
  String? screen,
  int? httpStatus,
  String? requestId,
  String? attemptedEmail,
  String? attemptedPhone,
  Map<String, Object?> props = const {},
}) {
  if (code != null && !_code.hasMatch(code)) {
    throw InvalidEventException(
      'Issue code "$code" must be lowercase letters, digits, dots and underscores.',
    );
  }
  if (props.length > 20) {
    throw const InvalidEventException(
      'An issue can have at most 20 properties.',
    );
  }
  validateProps(props);
  final email = attemptedEmail?.trim().toLowerCase();
  final phone = attemptedPhone?.replaceAll(RegExp(r'[\s()-]'), '');
  final masked = message == null ? null : redactText(message, max: 300);
  final where = screen?.trim();
  return {
    'issueId': issueId,
    'installId': installId,
    'kind': kind.wire,
    'code': ?code,
    'message': ?masked,
    if (where != null && where.isNotEmpty)
      'screen': where.length > 128 ? where.substring(0, 128) : where,
    if (httpStatus != null && httpStatus >= 100 && httpStatus <= 599)
      'httpStatus': httpStatus,
    if (requestId != null && _request.hasMatch(requestId))
      'requestId': requestId,
    if (email != null && email.length <= 320 && _email.hasMatch(email))
      'attemptedEmail': email,
    if (phone != null && _phone.hasMatch(phone)) 'attemptedPhone': phone,
    if (props.isNotEmpty)
      'props': {
        for (final e in props.entries)
          e.key: e.value is String
              ? redactText(e.value! as String, max: 200)
              : e.value,
      },
    'at': at.toUtc().toIso8601String(),
  };
}
