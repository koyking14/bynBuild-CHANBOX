import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/saved_channel.dart';
import 'channel_database.dart';

class BackupService {
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{6,80}$');

  Future<File> createBackup() async {
    final channels = await ChannelDatabase.instance.all();
    final archive = Archive();
    final manifest = <String, Object?>{
      'format': 'chanbox_backup',
      'version': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'channels': channels.map((channel) => channel.toBackupMap()).toList(),
    };
    final manifestBytes = utf8.encode(jsonEncode(manifest));
    archive.addFile(ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));

    for (final channel in channels) {
      final path = channel.imagePath;
      if (path == null) continue;
      final image = File(path);
      if (!await image.exists()) continue;
      final bytes = await image.readAsBytes();
      archive.addFile(ArchiveFile('images/${channel.youtubeId}.bin', bytes.length, bytes));
    }

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes.isEmpty) throw Exception('تعذر إنشاء ملف النسخة الاحتياطية.');
    final temp = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
    final output = File('${temp.path}/CHANBOX-backup-$stamp.zip');
    await output.writeAsBytes(zipBytes, flush: true);
    return output;
  }

  Future<void> shareBackup(File file) async {
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'application/zip')],
      text: 'نسخة احتياطية من مكتبة CHANBOX',
      subject: 'CHANBOX Backup',
    ));
  }

  Future<int?> restoreBackup() async {
    final selectedFile = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (selectedFile == null) return null;

    const maxBackupBytes = 150 * 1024 * 1024;
    final selectedLength = selectedFile.lengthSync() ?? await selectedFile.length();
    if (selectedLength != null && selectedLength > maxBackupBytes) {
      throw Exception('حجم النسخة الاحتياطية أكبر من الحد المدعوم (150 ميغابايت).');
    }

    final raw = await selectedFile.readAsBytes();
    if (raw.isEmpty) {
      throw Exception('تعذر قراءة ملف النسخة الاحتياطية.');
    }
    if (raw.length > maxBackupBytes) {
      throw Exception('حجم النسخة الاحتياطية أكبر من الحد المدعوم (150 ميغابايت).');
    }

    final decoded = ZipDecoder().decodeBytes(raw, verify: true);
    final manifestFile = decoded.findFile('manifest.json');
    if (manifestFile == null) throw Exception('هذا الملف ليس نسخة CHANBOX احتياطية.');
    final manifestBytes = _bytesOf(manifestFile);
    final manifest = jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
    if (manifest['format'] != 'chanbox_backup' || manifest['version'] != 1) {
      throw Exception('إصدار النسخة الاحتياطية غير مدعوم.');
    }
    final records = manifest['channels'];
    if (records is! List) {
      throw Exception('ملف النسخة الاحتياطية تالف.');
    }

    final imageEntries = <String, ArchiveFile>{};
    for (final item in decoded.files) {
      if (!item.isFile || !item.name.startsWith('images/')) {
        continue;
      }
      imageEntries[item.name] = item;
    }

    final docs = await getApplicationDocumentsDirectory();
    final imageDirectory = Directory('${docs.path}/channel_images');
    await imageDirectory.create(recursive: true);
    final imports = <SavedChannel>[];
    for (final dynamic value in records) {
      if (value is! Map) {
        throw Exception('يوجد سجل غير صالح في النسخة الاحتياطية.');
      }
      final id = value['youtubeId'];
      final title = value['title'];
      final url = value['channelUrl'];
      final addedAt = value['addedAt'];
      if (id is! String ||
          !_idPattern.hasMatch(id) ||
          title is! String ||
          title.trim().isEmpty ||
          url is! String ||
          addedAt is! num) {
        throw Exception('تحتوي النسخة الاحتياطية على بيانات قناة غير صالحة.');
      }
      final parsedUrl = Uri.tryParse(url);
      if (parsedUrl == null ||
          !{'youtube.com', 'www.youtube.com'}.contains(parsedUrl.host.toLowerCase())) {
        throw Exception('رابط قناة غير صالح داخل النسخة الاحتياطية.');
      }
      if (await ChannelDatabase.instance.contains(id) ||
          imports.any((channel) => channel.youtubeId == id)) {
        continue;
      }
      String? localImage;
      final entry = imageEntries['images/$id.bin'];
      if (entry != null) {
        final imageBytes = _bytesOf(entry);
        if (imageBytes.isNotEmpty && imageBytes.length <= 12 * 1024 * 1024) {
          final imageFile = File('${imageDirectory.path}/$id.img');
          await imageFile.writeAsBytes(imageBytes, flush: true);
          localImage = imageFile.path;
        }
      }
      imports.add(SavedChannel(
        youtubeId: id,
        title: title.trim(),
        channelUrl: url,
        imagePath: localImage,
        category: value['category'] is String ? value['category'] as String : 'عام',
        note: value['note'] is String ? value['note'] as String : '',
        addedAt: addedAt.toInt(),
      ));
    }
    return ChannelDatabase.instance.mergeBackup(imports);
  }

  Uint8List _bytesOf(ArchiveFile file) {
    final content = file.content;
    if (content is Uint8List) return content;
    if (content is List<int>) return Uint8List.fromList(content);
    throw Exception('محتوى ملف داخل النسخة الاحتياطية غير صالح.');
  }
}
