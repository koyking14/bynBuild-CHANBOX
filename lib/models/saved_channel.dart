class SavedChannel {
  const SavedChannel({
    required this.youtubeId,
    required this.title,
    required this.channelUrl,
    required this.addedAt,
    this.imagePath,
    this.category = 'عام',
    this.note = '',
    this.isFavorite = false,
  });

  final String youtubeId;
  final String title;
  final String channelUrl;
  final int addedAt;
  final String? imagePath;
  final String category;
  final String note;
  final bool isFavorite;

  SavedChannel copyWith({
    String? title,
    String? channelUrl,
    String? imagePath,
    String? category,
    String? note,
    bool? isFavorite,
  }) => SavedChannel(
        youtubeId: youtubeId,
        title: title ?? this.title,
        channelUrl: channelUrl ?? this.channelUrl,
        addedAt: addedAt,
        imagePath: imagePath ?? this.imagePath,
        category: category ?? this.category,
        note: note ?? this.note,
        isFavorite: isFavorite ?? this.isFavorite,
      );

  Map<String, Object?> toMap() => {
        'youtube_id': youtubeId,
        'title': title,
        'channel_url': channelUrl,
        'image_path': imagePath,
        'category': category,
        'note': note,
        'added_at': addedAt,
        'is_favorite': isFavorite ? 1 : 0,
      };

  factory SavedChannel.fromMap(Map<String, Object?> map) => SavedChannel(
        youtubeId: map['youtube_id'] as String,
        title: map['title'] as String,
        channelUrl: map['channel_url'] as String,
        imagePath: map['image_path'] as String?,
        category: (map['category'] as String?) ?? 'عام',
        note: (map['note'] as String?) ?? '',
        addedAt: (map['added_at'] as num).toInt(),
        isFavorite: ((map['is_favorite'] as num?)?.toInt() ?? 0) == 1,
      );

  Map<String, Object?> toBackupMap() => {
        'youtubeId': youtubeId,
        'title': title,
        'channelUrl': channelUrl,
        'category': category,
        'note': note,
        'addedAt': addedAt,
        'hasImage': imagePath != null,
        'isFavorite': isFavorite,
      };
}
