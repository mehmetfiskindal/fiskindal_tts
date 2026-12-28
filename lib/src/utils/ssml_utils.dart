/// Utilities for handling SSML markup on platforms without native SSML support.
abstract final class SsmlUtils {
  static final RegExp _xmlDeclaration = RegExp(r'<\?[^>]*\?>');
  static final RegExp _xmlComment = RegExp(r'<!--[\s\S]*?-->');
  static final RegExp _xmlTag = RegExp(r'<[^>]+>');
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Strips SSML/XML tags and unescapes common XML entities to produce clean
  /// plain text suitable as a fallback for platforms without native SSML.
  static String stripTags(String ssml) {
    if (ssml.isEmpty) return '';
    String text = ssml
        .replaceAll(_xmlDeclaration, ' ')
        .replaceAll(_xmlComment, ' ')
        .replaceAll(_xmlTag, ' ');
    text = text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
    return text.replaceAll(_whitespace, ' ').trim();
  }
}
