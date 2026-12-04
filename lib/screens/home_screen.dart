import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/saved_channel.dart';
import '../services/backup_service.dart';
import '../services/channel_database.dart';
import '../services/youtube_service.dart';

const _background = Color(0xFF090D16);
const _surface = Color(0xFF121A29);
const _surface2 = Color(0xFF1A2537);
const _primary = Color(0xFF8B7CFF);
const _mint = Color(0xFF43D6C5);
const _categories = ['عام', 'رياضة', 'تعليم', 'تقنية', 'ترفيه', 'أخبار', 'أخرى'];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  final _apiController = TextEditingController();
  final _backupService = BackupService();
  final _youtubeService = YouTubeService();
  List<SavedChannel> _channels = [];
  bool _loading = true;
  bool _busy = false;
  bool _showApiKey = false;
  bool _apiKeySaved = false;
  int _tab = 0;
  String _search = '';
  String _categoryFilter = 'الكل';
  String _sort = 'الأحدث';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _apiController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await ChannelDatabase.instance.all();
      final prefs = SharedPreferencesAsync();
      final key = await prefs.getString('youtube_api_key') ?? '';
      if (!mounted) return;
      setState(() {
        _channels = data;
        _apiController.text = key;
        _apiKeySaved = key.isNotEmpty;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _message('تعذر فتح مكتبتك: $error', error: true);
    }
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, textDirection: TextDirection.rtl),
        backgroundColor: error ? const Color(0xFF9D3B4A) : const Color(0xFF245F5B),
        behavior: SnackBarBehavior.floating,
      ));
  }

  List<SavedChannel> get _visibleChannels {
    final query = _search.trim().toLowerCase();
    final list = _channels.where((channel) {
      final matchesText = query.isEmpty || channel.title.toLowerCase().contains(query) || channel.note.toLowerCase().contains(query);
      final matchesCategory = _categoryFilter == 'الكل' || channel.category == _categoryFilter;
      return matchesText && matchesCategory;
    }).toList();
    if (_sort == 'الاسم') {
      list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    } else if (_sort == 'الأقدم') {
      list.sort((a, b) => a.addedAt.compareTo(b.addedAt));
    } else {
      list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    }
    return list;
  }

  Future<void> _addChannel() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      useSafeArea: true,
      builder: (context) => _AddChannelSheet(
        hasApiKey: _apiController.text.trim().isNotEmpty,
        onSave: _createChannel,
      ),
    );
    if (result == true) await _load();
  }

  Future<void> _createChannel(String url, String category, String note) async {
    final apiKey = _apiController.text.trim();
    if (apiKey.isEmpty) throw Exception('احفظ مفتاح YouTube API من الإعدادات أولاً.');
    final info = await _youtubeService.fetchChannel(url, apiKey);
    if (await ChannelDatabase.instance.contains(info.id)) throw Exception('هذه القناة محفوظة بالفعل في مكتبتك.');

    http.Response imageResponse;
    try {
      imageResponse = await http.get(Uri.parse(info.thumbnailUrl)).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw Exception('تعذر الاتصال لتنزيل صورة القناة. تحقق من الإنترنت وحاول مجدداً.');
    }
    final imageType = imageResponse.headers['content-type']?.toLowerCase() ?? '';
    if (imageResponse.statusCode != 200 || !imageType.startsWith('image/') || imageResponse.bodyBytes.isEmpty || imageResponse.bodyBytes.length > 12 * 1024 * 1024) {
      throw Exception('تعذر تنزيل صورة القناة الأصلية. لم يتم حفظ القناة.');
    }
    final docs = await getApplicationDocumentsDirectory();
    final imageDir = Directory('${docs.path}/channel_images');
    await imageDir.create(recursive: true);
    final imageFile = File('${imageDir.path}/${info.id}.img');
    await imageFile.writeAsBytes(imageResponse.bodyBytes, flush: true);
    final channel = SavedChannel(
      youtubeId: info.id,
      title: info.title,
      channelUrl: info.channelUrl,
      imagePath: imageFile.path,
      category: category,
      note: note.trim(),
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    try {
      await ChannelDatabase.instance.insert(channel);
    } catch (_) {
      if (await imageFile.exists()) await imageFile.delete();
      rethrow;
    }
  }

  Future<void> _openDetails(SavedChannel channel) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surface,
      useSafeArea: true,
      builder: (sheetContext) => _ChannelDetailsSheet(
        channel: channel,
        onOpen: () async {
          final uri = Uri.parse(channel.channelUrl);
          final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!opened && mounted) _message('تعذر فتح رابط القناة.', error: true);
        },
        onEdit: () async {
          Navigator.pop(sheetContext);
          await _editChannel(channel);
        },
        onDelete: () async {
          Navigator.pop(sheetContext);
          await _deleteChannel(channel);
        },
      ),
    );
  }

  Future<void> _editChannel(SavedChannel channel) async {
    final title = TextEditingController(text: channel.title);
    final note = TextEditingController(text: channel.note);
    var category = channel.category;
    final updated = await showDialog<SavedChannel>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('تعديل بيانات القناة'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم القناة')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _categories.contains(category) ? category : 'أخرى',
            decoration: const InputDecoration(labelText: 'التصنيف'),
            items: _categories.map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
            onChanged: (value) => setDialogState(() => category = value ?? 'عام'),
          ),
          const SizedBox(height: 12),
          TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'ملاحظة شخصية (اختياري)')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            if (title.text.trim().isEmpty) return;
            Navigator.pop(dialogContext, channel.copyWith(title: title.text.trim(), category: category, note: note.text.trim()));
          }, child: const Text('حفظ التعديل')),
        ],
      )),
    );
    title.dispose();
    note.dispose();
    if (updated == null) return;
    await ChannelDatabase.instance.update(updated);
    await _load();
    _message('تم تحديث بيانات القناة.');
  }

  Future<void> _deleteChannel(SavedChannel channel) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('حذف القناة؟'),
        content: Text('سيتم حذف «${channel.title}» وصورتها المحفوظة من هذا الجهاز.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirm != true) return;
    await ChannelDatabase.instance.delete(channel.youtubeId);
    final imagePath = channel.imagePath;
    if (imagePath != null) {
      final image = File(imagePath);
      if (await image.exists()) await image.delete();
    }
    await _load();
    _message('تم حذف القناة.');
  }

  Future<void> _saveApiKey() async {
    final value = _apiController.text.trim();
    if (value.isEmpty) {
      await SharedPreferencesAsync().remove('youtube_api_key');
      if (mounted) setState(() => _apiKeySaved = false);
      _message('تم حذف مفتاح API المحفوظ.');
      return;
    }
    await SharedPreferencesAsync().setString('youtube_api_key', value);
    if (mounted) setState(() => _apiKeySaved = true);
    _message('تم حفظ مفتاح API على هذا الجهاز.');
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final file = await _backupService.createBackup();
      await _backupService.shareBackup(file);
    } catch (error) {
      _message('تعذر إنشاء النسخة الاحتياطية: $error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('استعادة نسخة احتياطية'),
        content: const Text('سيتم دمج القنوات الموجودة في النسخة مع مكتبتك الحالية. القنوات الموجودة لن تُكرر ولن تُحذف.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('اختيار النسخة')),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _busy = true);
    try {
      final added = await _backupService.restoreBackup();
      if (added == null) return;
      await _load();
      _message('اكتملت الاستعادة: تمت إضافة $added قناة.');
    } catch (error) {
      _message('تعذرت استعادة النسخة: $error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        titleSpacing: 20,
        title: Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(color: _primary.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.play_arrow_rounded, color: _primary, size: 27)),
          const SizedBox(width: 10),
          const Text('CHANBOX', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.4, fontSize: 18)),
        ]),
        actions: [
          if (_tab == 0)
            IconButton(onPressed: _addChannel, tooltip: 'إضافة قناة', icon: const Icon(Icons.add_circle_outline_rounded, color: _mint, size: 27)),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _primary))
          : AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: _tab == 0 ? _libraryView() : _settingsView()),
      floatingActionButton: _tab == 0 ? FloatingActionButton.extended(
        onPressed: _addChannel,
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('إضافة قناة', style: TextStyle(fontWeight: FontWeight.bold)),
      ) : null,
      bottomNavigationBar: NavigationBar(
        backgroundColor: _surface,
        indicatorColor: _primary.withValues(alpha: .2),
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library_rounded), label: 'مكتبتي'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'الإعدادات'),
        ],
      ),
    );
  }

  Widget _libraryView() {
    final visible = _visibleChannels;
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 760 ? 4 : width >= 520 ? 3 : 2;
    return RefreshIndicator(
      color: _primary,
      backgroundColor: _surface,
      onRefresh: _load,
      child: CustomScrollView(key: const ValueKey('library'), physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 0), sliver: SliverToBoxAdapter(child: _welcomeCard())),
        SliverPadding(padding: const EdgeInsets.fromLTRB(18, 20, 18, 0), sliver: SliverToBoxAdapter(child: Row(children: [
          const Expanded(child: Text('مكتبة قنواتك', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
          Text('${_channels.length} قناة', style: const TextStyle(color: _mint, fontWeight: FontWeight.bold)),
        ]))),
        SliverPadding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 0), sliver: SliverToBoxAdapter(child: TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _search = value),
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            hintText: 'ابحث باسم القناة أو الملاحظة...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () { _searchController.clear(); setState(() => _search = ''); }),
          ),
        ))),
        SliverPadding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 0), sliver: SliverToBoxAdapter(child: _filters())),
        if (_channels.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: _emptyState(isFirst: true))
        else if (visible.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: _emptyState(isFirst: false))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 110),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate((context, index) => _channelCard(visible[index]), childCount: visible.length),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: .82),
            ),
          ),
      ]),
    );
  }

  Widget _welcomeCard() => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF29345C), Color(0xFF18233B), Color(0xFF132A35)]),
      border: Border.all(color: Colors.white.withValues(alpha: .07)),
    ),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('كل قنواتك في مكان واحد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text('احفظ القنوات المفضلة وارجع إليها بسرعة، حتى بدون إنترنت.', style: TextStyle(color: Colors.white.withValues(alpha: .75), height: 1.5, fontSize: 12)),
        const SizedBox(height: 14),
        Row(children: [
          const Icon(Icons.bookmark_rounded, size: 17, color: _mint),
          const SizedBox(width: 6),
          Text('${_channels.length} محفوظة', style: const TextStyle(color: _mint, fontWeight: FontWeight.bold)),
        ]),
      ])),
      const SizedBox(width: 12),
      Container(width: 68, height: 68, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), shape: BoxShape.circle), child: const Icon(Icons.video_collection_rounded, size: 35, color: Color(0xFFB9B0FF))),
    ]),
  );

  Widget _filters() => Column(children: [
    SizedBox(height: 38, child: ListView(scrollDirection: Axis.horizontal, children: ['الكل', ..._categories].map((item) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 7),
      child: ChoiceChip(label: Text(item), selected: _categoryFilter == item, onSelected: (_) => setState(() => _categoryFilter = item), selectedColor: _primary.withValues(alpha: .28)),
    )).toList())),
    const SizedBox(height: 8),
    Row(children: [
      const Icon(Icons.sort_rounded, size: 18, color: Colors.white54),
      const SizedBox(width: 6),
      const Text('ترتيب:', style: TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(width: 8),
      DropdownButton<String>(value: _sort, underline: const SizedBox(), isDense: true, items: ['الأحدث', 'الأقدم', 'الاسم'].map((value) => DropdownMenuItem(value: value, child: Text(value, style: const TextStyle(fontSize: 12)))).toList(), onChanged: (value) => setState(() => _sort = value ?? 'الأحدث')),
    ]),
  ]);

  Widget _channelCard(SavedChannel channel) => Material(
    color: _surface,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: () => _openDetails(channel), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: Stack(fit: StackFit.expand, children: [
        _channelImage(channel),
        Positioned(left: 9, top: 9, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(9)), child: Text(channel.category, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)))),
        Positioned(right: 9, bottom: 9, child: Container(width: 29, height: 29, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .68), shape: BoxShape.circle), child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 21))),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(channel.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, height: 1.3)),
        const SizedBox(height: 5),
        Text(_dateLabel(channel.addedAt), style: const TextStyle(color: Colors.white54, fontSize: 9)),
      ])),
    ])),
  );

  Widget _channelImage(SavedChannel channel) {
    final path = channel.imagePath;
    if (path != null) {
      return Image.file(File(path), fit: BoxFit.cover, errorBuilder: (_, __, ___) => _imageFallback());
    }
    return _imageFallback();
  }

  Widget _imageFallback() => Container(color: _surface2, child: const Center(child: Icon(Icons.smart_display_rounded, color: Colors.white38, size: 42)));

  Widget _emptyState({required bool isFirst}) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 86, height: 86, decoration: BoxDecoration(color: _primary.withValues(alpha: .12), shape: BoxShape.circle), child: Icon(isFirst ? Icons.video_library_outlined : Icons.search_off_rounded, size: 40, color: _primary)),
    const SizedBox(height: 18),
    Text(isFirst ? 'مكتبتك تنتظرك' : 'لا توجد نتائج', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    const SizedBox(height: 8),
    Text(isFirst ? 'أضف أول قناة YouTube واحفظ صورتها وبياناتها على جهازك.' : 'جرّب كلمة بحث أخرى أو غيّر التصنيف.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, height: 1.5)),
    if (isFirst) ...[
      const SizedBox(height: 18),
      FilledButton.icon(onPressed: _addChannel, icon: const Icon(Icons.add), label: const Text('إضافة أول قناة')),
    ],
  ])));

  String _dateLabel(int millis) {
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }

  Widget _settingsView() => ListView(key: const ValueKey('settings'), padding: const EdgeInsets.fromLTRB(18, 10, 18, 30), children: [
    const Text('الإعدادات', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
    const SizedBox(height: 6),
    const Text('إدارة الاتصال والنسخ الاحتياطي لمكتبتك.', style: TextStyle(color: Colors.white60)),
    const SizedBox(height: 20),
    _settingsCard(
      icon: Icons.key_rounded,
      title: 'مفتاح YouTube API',
      subtitle: 'مطلوب لجلب اسم القناة وصورتها الرسمية عند الإضافة.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: _apiController, obscureText: !_showApiKey, textDirection: TextDirection.ltr, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(hintText: 'ألصق مفتاح API هنا', suffixIcon: IconButton(onPressed: () => setState(() => _showApiKey = !_showApiKey), icon: Icon(_showApiKey ? Icons.visibility_off : Icons.visibility)))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text(_apiKeySaved ? 'المفتاح محفوظ على هذا الجهاز' : 'لم يتم حفظ مفتاح API', style: TextStyle(color: _apiKeySaved ? _mint : Colors.white54, fontSize: 11))),
          TextButton(onPressed: _saveApiKey, child: const Text('حفظ المفتاح')),
        ]),
        const Text('استخدم مفتاحاً من Google Cloud مع تفعيل YouTube Data API v3. قيّد المفتاح بتطبيقك وحصته لحماية الاستخدام.', style: TextStyle(color: Colors.white54, fontSize: 11, height: 1.5)),
      ]),
    ),
    const SizedBox(height: 14),
    _settingsCard(icon: Icons.backup_rounded, title: 'النسخ الاحتياطي', subtitle: 'ملف ZIP يتضمن بيانات القنوات والصور المحفوظة محلياً.', child: SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _busy ? null : _exportBackup, icon: const Icon(Icons.ios_share_rounded), label: const Text('إنشاء ومشاركة نسخة احتياطية')))),
    const SizedBox(height: 14),
    _settingsCard(icon: Icons.restore_rounded, title: 'استعادة المكتبة', subtitle: 'اختر نسخة CHANBOX بصيغة ZIP لدمج قنواتها مع مكتبتك الحالية.', child: SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _busy ? null : _importBackup, icon: const Icon(Icons.folder_open_rounded), label: const Text('اختيار ملف النسخة')))),
    if (_busy) ...[
      const SizedBox(height: 12),
      const LinearProgressIndicator(color: _primary, backgroundColor: _surface2),
    ],
    const SizedBox(height: 24),
    Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(18)), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(Icons.shield_outlined, color: _mint), SizedBox(width: 9), Text('بياناتك تبقى على جهازك', style: TextStyle(fontWeight: FontWeight.bold))]),
      SizedBox(height: 8),
      Text('القنوات وصورها محفوظة محلياً ولا تُرفع إلى خادم CHANBOX. حذف التطبيق أو مسح بياناته قد يحذف المكتبة؛ احتفظ بنسخة ZIP خارج الهاتف بانتظام.', style: TextStyle(color: Colors.white60, height: 1.55, fontSize: 12)),
    ])),
    const SizedBox(height: 22),
    const Center(child: Text('CHANBOX  •  الإصدار 1.0.0', style: TextStyle(color: Colors.white38, fontSize: 11))),
  ]);

  Widget _settingsCard({required IconData icon, required String title, required String subtitle, required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withValues(alpha: .04))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Container(width: 40, height: 40, decoration: BoxDecoration(color: _primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: _primary)), const SizedBox(width: 11), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 3), Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.4))]))]),
      const SizedBox(height: 15),
      child,
    ]),
  );
}

class _AddChannelSheet extends StatefulWidget {
  const _AddChannelSheet({required this.hasApiKey, required this.onSave});
  final bool hasApiKey;
  final Future<void> Function(String url, String category, String note) onSave;
  @override
  State<_AddChannelSheet> createState() => _AddChannelSheetState();
}

class _AddChannelSheetState extends State<_AddChannelSheet> {
  final _url = TextEditingController();
  final _note = TextEditingController();
  String _category = 'عام';
  bool _saving = false;

  @override
  void dispose() { _url.dispose(); _note.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (_url.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ألصق رابط YouTube أولاً.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(_url.text.trim(), _category, _note.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', '')), backgroundColor: const Color(0xFF9D3B4A)));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
    child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(5)))),
      const SizedBox(height: 18),
      const Text('إضافة قناة جديدة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
      const SizedBox(height: 7),
      const Text('ألصق رابط قناة أو فيديو أو Shorts من YouTube.', style: TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 18),
      TextField(controller: _url, keyboardType: TextInputType.url, textDirection: TextDirection.ltr, autocorrect: false, decoration: const InputDecoration(hintText: 'https://www.youtube.com/@channel', prefixIcon: Icon(Icons.link_rounded))),
      const SizedBox(height: 13),
      DropdownButtonFormField<String>(value: _category, decoration: const InputDecoration(labelText: 'تصنيف القناة', prefixIcon: Icon(Icons.category_outlined)), items: _categories.map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(), onChanged: (value) => setState(() => _category = value ?? 'عام')),
      const SizedBox(height: 13),
      TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظة شخصية (اختياري)', prefixIcon: Icon(Icons.notes_rounded))),
      if (!widget.hasApiKey) ...[
        const SizedBox(height: 12),
        const Row(children: [Icon(Icons.info_outline, color: Colors.orangeAccent, size: 18), SizedBox(width: 7), Expanded(child: Text('أضف مفتاح YouTube API في الإعدادات قبل جلب القناة.', style: TextStyle(color: Colors.orangeAccent, fontSize: 11))) ]),
      ],
      const SizedBox(height: 18),
      FilledButton.icon(onPressed: _saving ? null : _submit, icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.download_done_rounded), label: Text(_saving ? 'جارٍ جلب البيانات وحفظ الصورة...' : 'جلب القناة وحفظها')),
      const SizedBox(height: 8),
    ])),
  );
}

class _ChannelDetailsSheet extends StatelessWidget {
  const _ChannelDetailsSheet({required this.channel, required this.onOpen, required this.onEdit, required this.onDelete});
  final SavedChannel channel;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(5)))),
      const SizedBox(height: 18),
      Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(width: 76, height: 76, child: channel.imagePath != null ? Image.file(File(channel.imagePath!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: _surface2, child: Icon(Icons.smart_display_rounded))) : const ColoredBox(color: _surface2, child: Icon(Icons.smart_display_rounded)))),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(channel.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17), maxLines: 2, overflow: TextOverflow.ellipsis), const SizedBox(height: 6), Text(channel.category, style: const TextStyle(color: _mint, fontSize: 12)), const SizedBox(height: 4), Text('أُضيفت ${DateTime.fromMillisecondsSinceEpoch(channel.addedAt).toLocal().toString().substring(0, 10)}', style: const TextStyle(color: Colors.white54, fontSize: 10))])),
      ]),
      if (channel.note.isNotEmpty) ...[
        const SizedBox(height: 15),
        Container(width: double.infinity, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: _surface2, borderRadius: BorderRadius.circular(12)), child: Text(channel.note, style: const TextStyle(height: 1.5))),
      ],
      const SizedBox(height: 18),
      FilledButton.icon(onPressed: onOpen, icon: const Icon(Icons.open_in_new_rounded), label: const Text('فتح القناة على YouTube')),
      const SizedBox(height: 8),
      Row(children: [Expanded(child: OutlinedButton.icon(onPressed: onEdit, icon: const Icon(Icons.edit_outlined), label: const Text('تعديل'))), const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: onDelete, icon: const Icon(Icons.delete_outline_rounded), label: const Text('حذف'), style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent))) ]),
    ]),
  );
}
