import 'json_validation.dart';
import 'schema_validation_exception.dart';

export 'schema_validation_exception.dart';

class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    this.posterUrl,
    this.posterHeaders = const {},
    this.secondaryPosterUrl,
    this.subtitle,
    this.type,
    this.rating,
    this.ratingSource,
    this.badge,
  });

  factory MediaItem.fromJson(Map<String, dynamic> json) => _fromJson(json, '');

  static MediaItem _fromJson(Map<String, dynamic> json, String prefix) {
    return MediaItem(
      id: requireString(json, 'id', prefix: prefix),
      title: requireString(json, 'title', prefix: prefix),
      posterUrl: optionalString(json, 'posterUrl', prefix: prefix),
      posterHeaders: optionalStringMap(json, 'posterHeaders', prefix: prefix),
      secondaryPosterUrl:
          optionalString(json, 'secondaryPosterUrl', prefix: prefix),
      subtitle: optionalString(json, 'subtitle', prefix: prefix),
      type: optionalString(json, 'type', prefix: prefix),
      rating: optionalDouble(json, 'rating', prefix: prefix),
      ratingSource: optionalString(json, 'ratingSource', prefix: prefix),
      badge: optionalString(json, 'badge', prefix: prefix),
    );
  }

  final String id;
  final String title;
  final String? posterUrl;
  final Map<String, String> posterHeaders;
  final String? secondaryPosterUrl;
  final String? subtitle;
  final String? type;
  final double? rating;
  final String? ratingSource;
  final String? badge;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (posterUrl != null) 'posterUrl': posterUrl,
        if (posterHeaders.isNotEmpty) 'posterHeaders': posterHeaders,
        if (secondaryPosterUrl != null)
          'secondaryPosterUrl': secondaryPosterUrl,
        if (subtitle != null) 'subtitle': subtitle,
        if (type != null) 'type': type,
        if (rating != null) 'rating': rating,
        if (ratingSource != null) 'ratingSource': ratingSource,
        if (badge != null) 'badge': badge,
      };
}

class MediaCategory {
  const MediaCategory({
    required this.id,
    required this.name,
  });

  factory MediaCategory.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static MediaCategory _fromJson(Map<String, dynamic> json, String prefix) {
    return MediaCategory(
      id: requireString(json, 'id', prefix: prefix),
      name: requireString(json, 'name', prefix: prefix),
    );
  }

  static List<MediaCategory> listFromPayload(dynamic raw) {
    if (raw == null) {
      return const [];
    }
    if (raw is List) {
      return List<MediaCategory>.unmodifiable([
        for (var i = 0; i < raw.length; i++)
          _fromJson(asJsonMap(raw[i], 'categories[$i]'), 'categories[$i]'),
      ]);
    }
    final root = asJsonMap(raw, 'root');
    return parseModelList(
      root,
      'categories',
      _fromJson,
    );
  }

  final String id;
  final String name;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
      };
}

class MediaSection {
  const MediaSection({
    required this.id,
    required this.title,
    this.categoryId,
    this.layout = 'horizontal',
    required this.items,
  });

  factory MediaSection.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static MediaSection _fromJson(Map<String, dynamic> json, String prefix) {
    return MediaSection(
      id: requireString(json, 'id', prefix: prefix),
      title: requireString(json, 'title', prefix: prefix),
      categoryId: optionalString(json, 'categoryId', prefix: prefix),
      layout: optionalString(json, 'layout', prefix: prefix) ?? 'horizontal',
      items: parseModelList(
        json,
        'items',
        MediaItem._fromJson,
        prefix: prefix,
      ),
    );
  }

  static List<MediaSection> listFromPayload(dynamic raw) {
    if (raw == null) {
      return const [];
    }
    if (raw is List) {
      return List<MediaSection>.unmodifiable([
        for (var i = 0; i < raw.length; i++)
          _fromJson(asJsonMap(raw[i], 'sections[$i]'), 'sections[$i]'),
      ]);
    }
    final root = asJsonMap(raw, 'root');
    return parseModelList(
      root,
      'sections',
      _fromJson,
    );
  }

  final String id;
  final String title;
  final String? categoryId;
  final String layout;
  final List<MediaItem> items;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (categoryId != null) 'categoryId': categoryId,
        'layout': layout,
        'items': items.map((item) => item.toJson()).toList(),
      };
}

class PagedMediaResult {
  const PagedMediaResult({
    required this.items,
    this.hasNext = false,
  });

  factory PagedMediaResult.fromJson(Map<String, dynamic> json) {
    return PagedMediaResult(
      items: parseModelList(json, 'items', MediaItem._fromJson),
      hasNext: optionalBool(json, 'hasNext', defaultValue: false),
    );
  }

  final List<MediaItem> items;
  final bool hasNext;

  Map<String, dynamic> toJson() => {
        'items': items.map((item) => item.toJson()).toList(),
        'hasNext': hasNext,
      };
}

class Episode {
  const Episode({
    required this.id,
    required this.name,
  });

  factory Episode.fromJson(Map<String, dynamic> json) => _fromJson(json, '');

  static Episode _fromJson(Map<String, dynamic> json, String prefix) {
    return Episode(
      id: requireString(json, 'id', prefix: prefix),
      name: requireString(json, 'name', prefix: prefix),
    );
  }

  final String id;
  final String name;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
      };
}

class EpisodeServer {
  const EpisodeServer({
    required this.name,
    required this.episodes,
  });

  factory EpisodeServer.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static EpisodeServer _fromJson(Map<String, dynamic> json, String prefix) {
    return EpisodeServer(
      name: requireString(json, 'name', prefix: prefix),
      episodes: parseModelList(
        json,
        'episodes',
        Episode._fromJson,
        prefix: prefix,
      ),
    );
  }

  final String name;
  final List<Episode> episodes;

  Map<String, dynamic> toJson() => {
        'name': name,
        'episodes': episodes.map((ep) => ep.toJson()).toList(),
      };
}

class Chapter {
  const Chapter({
    required this.id,
    required this.name,
    this.updatedAt,
  });

  factory Chapter.fromJson(Map<String, dynamic> json) => _fromJson(json, '');

  static Chapter _fromJson(Map<String, dynamic> json, String prefix) {
    return Chapter(
      id: requireString(json, 'id', prefix: prefix),
      name: requireString(json, 'name', prefix: prefix),
      updatedAt: optionalString(json, 'updatedAt', prefix: prefix),
    );
  }

  final String id;
  final String name;
  final String? updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

class ExternalLink {
  const ExternalLink({
    required this.label,
    required this.url,
  });

  factory ExternalLink.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static ExternalLink _fromJson(Map<String, dynamic> json, String prefix) {
    return ExternalLink(
      label: requireString(json, 'label', prefix: prefix),
      url: requireString(json, 'url', prefix: prefix),
    );
  }

  final String label;
  final String url;

  Map<String, dynamic> toJson() => {
        'label': label,
        'url': url,
      };
}

class MediaDetail {
  const MediaDetail({
    required this.id,
    required this.title,
    this.posterUrl,
    this.posterHeaders = const {},
    this.author,
    this.description,
    this.tags = const [],
    this.servers = const [],
    this.chapters = const [],
    this.downloadLinks = const [],
    this.rating,
    this.ratingSource,
  });

  factory MediaDetail.fromJson(Map<String, dynamic> json) {
    return MediaDetail(
      id: requireString(json, 'id'),
      title: requireString(json, 'title'),
      posterUrl: optionalString(json, 'posterUrl'),
      posterHeaders: optionalStringMap(json, 'posterHeaders'),
      author: optionalString(json, 'author'),
      description: optionalString(json, 'description'),
      tags: optionalStringList(json, 'tags'),
      servers: parseModelList(
        json,
        'servers',
        EpisodeServer._fromJson,
        required: false,
      ),
      chapters: parseModelList(
        json,
        'chapters',
        Chapter._fromJson,
        required: false,
      ),
      downloadLinks: parseModelList(
        json,
        'downloadLinks',
        ExternalLink._fromJson,
        required: false,
      ),
      rating: optionalDouble(json, 'rating'),
      ratingSource: optionalString(json, 'ratingSource'),
    );
  }

  final String id;
  final String title;
  final String? posterUrl;
  final Map<String, String> posterHeaders;
  final String? author;
  final String? description;
  final List<String> tags;
  final List<EpisodeServer> servers;
  final List<Chapter> chapters;
  final List<ExternalLink> downloadLinks;
  final double? rating;
  final String? ratingSource;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (posterUrl != null) 'posterUrl': posterUrl,
        if (posterHeaders.isNotEmpty) 'posterHeaders': posterHeaders,
        if (author != null) 'author': author,
        if (description != null) 'description': description,
        'tags': tags,
        'servers': servers.map((s) => s.toJson()).toList(),
        'chapters': chapters.map((c) => c.toJson()).toList(),
        if (downloadLinks.isNotEmpty)
          'downloadLinks': downloadLinks.map((d) => d.toJson()).toList(),
        if (rating != null) 'rating': rating,
        if (ratingSource != null) 'ratingSource': ratingSource,
      };
}

class SubtitleTrack {
  const SubtitleTrack({
    required this.url,
    required this.label,
    this.lang,
  });

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static SubtitleTrack _fromJson(Map<String, dynamic> json, String prefix) {
    return SubtitleTrack(
      url: requireString(json, 'url', prefix: prefix),
      label: requireString(json, 'label', prefix: prefix),
      lang: optionalString(json, 'lang', prefix: prefix),
    );
  }

  final String url;
  final String label;
  final String? lang;

  Map<String, dynamic> toJson() => {
        'url': url,
        'label': label,
        if (lang != null) 'lang': lang,
      };
}

class StreamSource {
  const StreamSource({
    required this.url,
    this.quality,
    this.isEmbed = false,
    this.isAudio = false,
    this.headers = const {},
    this.subtitles = const [],
  });

  factory StreamSource.fromJson(Map<String, dynamic> json) =>
      _fromJson(json, '');

  static bool _hasAudioExtension(String url) {
    final clean = url.split('?').first.split('#').first.toLowerCase();
    return clean.endsWith('.mp3') ||
        clean.endsWith('.m4a') ||
        clean.endsWith('.aac') ||
        clean.endsWith('.ogg') ||
        clean.endsWith('.opus') ||
        clean.endsWith('.flac') ||
        clean.endsWith('.wav');
  }

  static StreamSource _fromJson(Map<String, dynamic> json, String prefix) {
    final typeRaw = optionalString(json, 'type', prefix: prefix);
    final typeLower = typeRaw?.trim().toLowerCase();
    final url = requireString(json, 'url', prefix: prefix, nonEmpty: true);
    final isEmbed = typeLower == 'embed' ||
        json['isEmbed'] == true ||
        json['embed'] == true;
    final isAudio = !isEmbed &&
        (typeLower == 'audio' ||
            json['isAudio'] == true ||
            _hasAudioExtension(url));
    return StreamSource(
      url: url,
      quality: optionalString(json, 'quality', prefix: prefix),
      isEmbed: isEmbed,
      isAudio: isAudio,
      headers: optionalStringMap(json, 'headers', prefix: prefix),
      subtitles: parseModelList(
        json,
        'subtitles',
        SubtitleTrack._fromJson,
        prefix: prefix,
        required: false,
      ),
    );
  }

  final String url;
  final String? quality;
  final bool isEmbed;
  final bool isAudio;
  final Map<String, String> headers;
  final List<SubtitleTrack> subtitles;

  Map<String, dynamic> toJson() => {
        'url': url,
        if (quality != null) 'quality': quality,
        if (isEmbed) 'type': 'embed' else if (isAudio) 'type': 'audio',
        'headers': headers,
        'subtitles': subtitles.map((sub) => sub.toJson()).toList(),
      };
}

class StreamResult {
  const StreamResult({
    required this.streams,
  });

  factory StreamResult.fromJson(Map<String, dynamic> json) {
    final streams = parseModelList(json, 'streams', StreamSource._fromJson);
    if (streams.isEmpty) {
      throw const SchemaValidationException(
        'streams',
        'must contain at least one stream',
      );
    }
    return StreamResult(streams: streams);
  }

  final List<StreamSource> streams;

  Map<String, dynamic> toJson() => {
        'streams': streams.map((s) => s.toJson()).toList(),
      };
}

class ComicImage {
  const ComicImage({
    required this.url,
    this.headers = const {},
  });

  factory ComicImage.fromJson(Map<String, dynamic> json) => _fromJson(json, '');

  static ComicImage _fromJson(Map<String, dynamic> json, String prefix) {
    return ComicImage(
      url: requireString(json, 'url', prefix: prefix, nonEmpty: true),
      headers: optionalStringMap(json, 'headers', prefix: prefix),
    );
  }

  final String url;
  final Map<String, String> headers;

  Map<String, dynamic> toJson() => {
        'url': url,
        'headers': headers,
      };
}

class ChapterContent {
  const ChapterContent({
    required this.type,
    this.images = const [],
    this.content,
    this.isHtml = false,
  });

  factory ChapterContent.fromJson(Map<String, dynamic> json) {
    final type = requireString(json, 'type');
    if (type != 'comic' && type != 'novel') {
      throw SchemaValidationException(
        'type',
        'must be "comic" or "novel", got "$type"',
      );
    }

    final images = parseModelList(
      json,
      'images',
      ComicImage._fromJson,
      required: false,
    );
    final content = optionalString(json, 'content');
    final isHtml = optionalBool(json, 'isHtml', defaultValue: false);

    if (type == 'comic' && images.isEmpty) {
      throw const SchemaValidationException(
        'images',
        'comic chapter must contain at least one image',
      );
    }
    if (type == 'novel' && content == null) {
      throw const SchemaValidationException(
        'content',
        'novel chapter must contain non-null content',
      );
    }

    return ChapterContent(
      type: type,
      images: images,
      content: content,
      isHtml: isHtml,
    );
  }

  final String type;
  final List<ComicImage> images;
  final String? content;
  final bool isHtml;

  Map<String, dynamic> toJson() => {
        'type': type,
        'images': images.map((img) => img.toJson()).toList(),
        if (content != null) 'content': content,
        'isHtml': isHtml,
      };
}

class IptvChannel {
  const IptvChannel({
    required this.id,
    required this.name,
    required this.group,
    this.logoUrl,
    required this.streamUrl,
    this.headers = const {},
    this.epgUrl,
  });

  factory IptvChannel.fromJson(Map<String, dynamic> json) {
    return IptvChannel(
      id: requireString(json, 'id'),
      name: requireString(json, 'name'),
      group: requireString(json, 'group'),
      logoUrl: optionalString(json, 'logoUrl'),
      streamUrl: requireString(json, 'streamUrl', nonEmpty: true),
      headers: optionalStringMap(json, 'headers'),
      epgUrl: optionalString(json, 'epgUrl'),
    );
  }

  final String id;
  final String name;
  final String group;
  final String? logoUrl;
  final String streamUrl;
  final Map<String, String> headers;
  final String? epgUrl;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'group': group,
        if (logoUrl != null) 'logoUrl': logoUrl,
        'streamUrl': streamUrl,
        'headers': headers,
        if (epgUrl != null) 'epgUrl': epgUrl,
      };
}
