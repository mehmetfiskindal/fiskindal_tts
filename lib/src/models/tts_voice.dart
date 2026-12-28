import 'package:flutter/foundation.dart' show listEquals;

/// Strongly-typed representation of a TTS voice across all platforms.
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.locale,
    this.identifier,
    this.gender,
    this.quality,
    this.latency,
    this.networkRequired,
    this.features,
  });

  final String name;
  final String locale;
  final String? identifier;
  final String? gender;
  final String? quality;
  final String? latency;
  final bool? networkRequired;
  final List<String>? features;

  /// Parses a platform channel voice map into a [TtsVoice].
  factory TtsVoice.fromMap(Map<Object?, Object?> map) {
    final String name = map['name']?.toString() ?? '';
    final String locale = map['locale']?.toString() ?? '';
    final String? identifier = map['identifier']?.toString();
    final String? gender = map['gender']?.toString();
    final String? quality = map['quality']?.toString();
    final String? latency = map['latency']?.toString();

    bool? networkRequired;
    final Object? rawNetwork = map['network_required'];
    if (rawNetwork is bool) {
      networkRequired = rawNetwork;
    } else if (rawNetwork is String) {
      if (rawNetwork == '1' || rawNetwork.toLowerCase() == 'true') {
        networkRequired = true;
      } else if (rawNetwork == '0' || rawNetwork.toLowerCase() == 'false') {
        networkRequired = false;
      }
    } else if (rawNetwork is num) {
      networkRequired = rawNetwork != 0;
    }

    List<String>? features;
    final Object? rawFeatures = map['features'];
    if (rawFeatures is List<Object?>) {
      features = rawFeatures
          .where((Object? e) => e != null)
          .map((Object? e) => e.toString())
          .toList(growable: false);
    } else if (rawFeatures is String && rawFeatures.isNotEmpty) {
      final String trimmed = rawFeatures.trim();
      final String inner = trimmed.startsWith('[') && trimmed.endsWith(']')
          ? trimmed.substring(1, trimmed.length - 1)
          : trimmed;
      if (inner.isNotEmpty) {
        features = inner
            .split(',')
            .map((String e) => e.trim())
            .where((String e) => e.isNotEmpty)
            .toList(growable: false);
      }
    }

    return TtsVoice(
      name: name,
      locale: locale,
      identifier: identifier,
      gender: gender,
      quality: quality,
      latency: latency,
      networkRequired: networkRequired,
      features: features,
    );
  }

  /// Serializes this voice into the `Map<String, String>` expected by native
  /// `setVoice` handlers.
  Map<String, String> toPlatformMap() {
    final Map<String, String> result = <String, String>{
      'name': name,
      'locale': locale,
    };
    if (identifier != null && identifier!.isNotEmpty) {
      result['identifier'] = identifier!;
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TtsVoice &&
          name == other.name &&
          locale == other.locale &&
          identifier == other.identifier &&
          gender == other.gender &&
          quality == other.quality &&
          latency == other.latency &&
          networkRequired == other.networkRequired &&
          listEquals(features, other.features);

  @override
  int get hashCode => Object.hash(
        name,
        locale,
        identifier,
        gender,
        quality,
        latency,
        networkRequired,
        features == null ? null : Object.hashAll(features!),
      );

  @override
  String toString() =>
      'TtsVoice(name: $name, locale: $locale${identifier != null ? ', identifier: $identifier' : ''})';
}
