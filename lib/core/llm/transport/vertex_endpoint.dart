/// The region and project a Google Vertex AI URL is addressed to.
///
/// Vertex speaks the Gemini wire format on a different host and path, so a
/// Vertex connection is a `gemini` protocol connection whose endpoint carries
/// the region and, optionally, the Google Cloud project:
///
/// - `https://{region}-aiplatform.googleapis.com/v1/publishers/google/models/…`
/// - `…/v1/projects/{project}/locations/{region}/publishers/google/models/…`
///
/// The `global` region has no host prefix.
class VertexEndpoint {
  final String region;

  /// Empty when the URL names no project (express mode in the default region).
  final String projectId;

  const VertexEndpoint({this.region = defaultRegion, this.projectId = ''});

  static const String defaultRegion = 'us-central1';
  static const String globalRegion = 'global';

  static const String _host = 'aiplatform.googleapis.com';
  static final RegExp _hostLabel = RegExp(
    r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$',
  );

  /// Models Vertex serves, from SillyTavern's list. Vertex has no listing an
  /// API key can read, so the model picker offers these.
  static const List<String> models = [
    'gemini-4-carbon',
    'gemini-4-neon',
    'gemini-4-hydrogen',
    'gemini-helium',
    'gemini-3.8-flash',
    'gemini-3.7-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-pro-preview',
    'gemini-3.1-flash-lite',
    'gemini-3-flash-preview',
    'gemini-2.5-pro',
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
  ];

  /// Parses an official Vertex URL; null for any other host.
  static VertexEndpoint? tryParse(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(
      trimmed.contains('://') ? trimmed : 'https://$trimmed',
    );
    if (uri == null || uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    final String hostRegion;
    if (host == _host) {
      hostRegion = globalRegion;
    } else if (host.endsWith('-$_host')) {
      hostRegion = host.substring(0, host.length - _host.length - 1);
    } else {
      return null;
    }
    final segments = uri.pathSegments;
    String after(String name) {
      final index = segments.indexOf(name);
      return index >= 0 && index + 1 < segments.length
          ? segments[index + 1]
          : '';
    }

    final location = after('locations');
    return VertexEndpoint(
      region: location.isEmpty ? hostRegion : location,
      projectId: after('projects'),
    );
  }

  static bool matches(String raw) => tryParse(raw) != null;

  /// A region ends up in the host name, so only a plain host label is taken.
  static bool isValidRegion(String region) => _hostLabel.hasMatch(region);

  VertexEndpoint withProject(String projectId) =>
      VertexEndpoint(region: region, projectId: projectId);

  /// Everything up to and including `/models`.
  String get modelsBase {
    final origin = region == globalRegion
        ? 'https://$_host'
        : 'https://$region-$_host';
    final scope = projectId.isEmpty
        ? ''
        : '/projects/${Uri.encodeComponent(projectId)}/locations/$region';
    return '$origin/v1$scope/publishers/google/models';
  }

  String generateUrl({required String model, required bool stream}) {
    final name = model.trim();
    if (name.isEmpty) return modelsBase;
    final action = stream ? 'streamGenerateContent' : 'generateContent';
    return '$modelsBase/$name:$action';
  }
}
