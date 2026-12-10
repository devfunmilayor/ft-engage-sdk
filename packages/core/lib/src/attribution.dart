import 'deep_link.dart';

class AttributionResult {
  const AttributionResult({
    required this.attributed,
    this.source,
    this.medium,
    this.campaign,
    this.method,
    this.deepLink,
    this.deepLinkValue,
    this.confidence,
    this.retry = false,
  });

  factory AttributionResult.fromJson(Map<String, dynamic> json) =>
      AttributionResult(
        attributed: json['attributed'] == true,
        source: json['source'] as String?,
        medium: json['medium'] as String?,
        campaign: json['campaign'] as String?,
        method: json['method'] as String?,
        deepLink: json['deepLink'] as String?,
        deepLinkValue: deepLinkFromBody(json, deferred: true),
        confidence: json['confidence'] as String?,
        retry: json['retry'] == true,
      );

  final bool attributed;
  final String? source;
  final String? medium;
  final String? campaign;
  final String? method;
  final String? deepLink;

  /// The link that led to the install, as a screen and parameters.
  final EngageDeepLink? deepLinkValue;

  /// `exact`, or `probable` for a match by network and OS version.
  final String? confidence;
  final bool retry;

  Map<String, Object?> toJson() => {
    'attributed': attributed,
    'source': source,
    'medium': medium,
    'campaign': campaign,
    'method': method,
    'deepLink': deepLink,
    'confidence': confidence,
    if (deepLinkValue != null) 'deepLinkValue': deepLinkValue!.toJson(),
  };
}
