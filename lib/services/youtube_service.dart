import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class YouTubeChannelInfo {
  const YouTubeChannelInfo({required this.id, required this.title, required this.thumbnailUrl});
  final String id;
  final String title;
  final String thumbnailUrl;
  String get channelUrl => 'https://www.youtube.com/channel/$id';
}

class YouTubeService {
  YouTubeService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const _base = 'https://www.googleapis.com/youtube/v3';

  Future<YouTubeChannelInfo> fetchChannel(String input, String apiKey) async {
    if (apiKey.trim().isEmpty) throw const YouTubeException('أضف مفتاح YouTube API من الإعدادات أولاً.');
    final uri = Uri.tryParse(input.trim());
    if (uri == null || !uri.hasScheme || !{'youtube.com', 'www.youtube.com', 'm.youtube.com', 'music.youtube.com', 'youtu.be'}.contains(uri.host.toLowerCase())) {
      throw const YouTubeException('الرابط غير صحيح. استخدم رابط قناة أو فيديو من YouTube.');
    }

    String? channelId;
    Map<String, dynamic>? channelJson;
    final parts = uri.pathSegments;

    if (uri.host.toLowerCase() == 'youtu.be') {
      if (parts.isNotEmpty) channelId = await _channelFromVideo(parts.first, apiKey);
    } else if (parts.isNotEmpty && parts.first.startsWith('@')) {
      channelJson = await _getOne('channels', {'part': 'snippet', 'forHandle': parts.first.substring(1), 'key': apiKey});
    } else if (parts.length >= 2 && parts.first == 'channel') {
      channelId = parts[1];
    } else if (parts.length >= 2 && parts.first == 'user') {
      channelJson = await _getOne('channels', {'part': 'snippet', 'forUsername': parts[1], 'key': apiKey});
    } else if (parts.length >= 2 && parts.first == 'c') {
      final result = await _getJson('search', {'part': 'snippet', 'type': 'channel', 'q': parts[1], 'maxResults': '1', 'key': apiKey});
      final items = result['items'] as List<dynamic>? ?? [];
      if (items.isNotEmpty) channelId = (items.first as Map<String, dynamic>)['id']?['channelId'] as String?;
    } else if (parts.isNotEmpty && {'watch', 'shorts', 'live', 'embed'}.contains(parts.first)) {
      final videoId = parts.first == 'watch' ? uri.queryParameters['v'] : (parts.length > 1 ? parts[1] : null);
      if (videoId != null && videoId.isNotEmpty) channelId = await _channelFromVideo(videoId, apiKey);
    } else {
      throw const YouTubeException('لم أتعرف على صيغة الرابط. استخدم رابط قناة أو فيديو أو Shorts.');
    }

    channelJson ??= channelId == null
        ? null
        : await _getOne('channels', {'part': 'snippet', 'id': channelId, 'key': apiKey});

    if (channelJson == null) throw const YouTubeException('لم يتم العثور على القناة. تحقق من الرابط ومفتاح API.');
    final id = channelJson['id'] as String?;
    final snippet = channelJson['snippet'] as Map<String, dynamic>?;
    final title = (snippet?['title'] as String?)?.trim();
    final thumbnails = snippet?['thumbnails'] as Map<String, dynamic>? ?? {};
    String? image;
    for (final size in ['maxres', 'standard', 'high', 'medium', 'default']) {
      final item = thumbnails[size] as Map<String, dynamic>?;
      final url = item?['url'] as String?;
      if (url != null && url.startsWith('https://')) { image = url; break; }
    }
    if (id == null || title == null || title.isEmpty || image == null) {
      throw const YouTubeException('بيانات القناة أو صورتها الأصلية غير متاحة من YouTube.');
    }
    return YouTubeChannelInfo(id: id, title: title, thumbnailUrl: image);
  }

  Future<String?> _channelFromVideo(String videoId, String key) async {
    final result = await _getJson('videos', {'part': 'snippet', 'id': videoId, 'key': key});
    final items = result['items'] as List<dynamic>? ?? [];
    if (items.isEmpty) throw const YouTubeException('الفيديو غير موجود أو غير متاح.');
    final snippet = (items.first as Map<String, dynamic>)['snippet'] as Map<String, dynamic>?;
    return snippet?['channelId'] as String?;
  }

  Future<Map<String, dynamic>?> _getOne(String endpoint, Map<String, String> query) async {
    final result = await _getJson(endpoint, query);
    final items = result['items'] as List<dynamic>? ?? [];
    if (items.isEmpty) return null;
    return items.first as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _getJson(String endpoint, Map<String, String> query) async {
    http.Response response;
    try {
      response = await _client.get(Uri.parse('$_base/$endpoint').replace(queryParameters: query)).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const YouTubeException('انتهت مهلة الاتصال بـ YouTube. تحقق من الإنترنت وحاول مجدداً.');
    } on http.ClientException {
      throw const YouTubeException('تعذر الاتصال بخدمة YouTube. تحقق من الإنترنت وحاول مجدداً.');
    }
    Map<String, dynamic> data;
    try { data = jsonDecode(response.body) as Map<String, dynamic>; }
    catch (_) { throw const YouTubeException('استجابة غير مفهومة من YouTube. حاول مرة أخرى.'); }
    if (response.statusCode == 403) {
      final message = (data['error']?['message'] as String?) ?? '';
      if (message.toLowerCase().contains('quota')) throw const YouTubeException('تم استهلاك حصة طلبات YouTube API. حاول لاحقاً.');
      throw const YouTubeException('رفض YouTube الطلب. تحقق من صلاحية مفتاح API وقيوده.');
    }
    if (response.statusCode == 400 || response.statusCode == 401) throw const YouTubeException('مفتاح API غير صحيح أو إعداداته غير مكتملة.');
    if (response.statusCode != 200) throw YouTubeException('تعذر جلب بيانات YouTube (HTTP ${response.statusCode}).');
    return data;
  }
}

class YouTubeException implements Exception {
  const YouTubeException(this.message);
  final String message;
  @override
  String toString() => message;
}
