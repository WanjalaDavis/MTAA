import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';

const _green = Color(0xFF25D366);
const _bg = Color(0xFF0B141A);
const _panel = Color(0xFF111B21);
const _muted = Color(0xFF8696A0);

class StatusMediaSelection {
  final XFile? file;
  final String? text;
  const StatusMediaSelection.file(this.file) : text = null;
  const StatusMediaSelection.text(this.text) : file = null;
}

class MtaaStatusMediaPicker extends StatefulWidget {
  const MtaaStatusMediaPicker({super.key});
  static Future<StatusMediaSelection?> show(BuildContext context) =>
      Navigator.of(context).push<StatusMediaSelection>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const MtaaStatusMediaPicker(),
        ),
      );
  @override
  State<MtaaStatusMediaPicker> createState() => _MtaaStatusMediaPickerState();
}

class _MtaaStatusMediaPickerState extends State<MtaaStatusMediaPicker> {
  List<AssetPathEntity> albums = [];
  List<AssetEntity> assets = [];
  AssetPathEntity? selectedAlbum;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadAlbums();
  }

  Future<void> _loadAlbums() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        setState(() {
          loading = false;
          error = 'Allow MTAA to access your photos and videos.';
        });
        return;
      }
      final result = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        filterOption: FilterOptionGroup(
          orders: [
            const OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (!mounted) return;
      albums = result;
      if (result.isEmpty) {
        setState(() {
          loading = false;
        });
        return;
      }
      selectedAlbum = result.firstWhere(
        (a) => a.isAll,
        orElse: () => result.first,
      );
      await _loadAssets();
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error = 'Could not open your gallery. ${e.toString()}';
        });
    }
  }

  Future<void> _loadAssets() async {
    final album = selectedAlbum;
    if (album == null) {
      if (mounted)
        setState(() {
          loading = false;
          assets = [];
        });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await album.getAssetListPaged(page: 0, size: 180);
      if (mounted)
        setState(() {
          assets = result;
          loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          error = 'Unable to read gallery items.';
        });
    }
  }

  Future<void> _camera() async {
    final permission = await PhotoManager.requestPermissionExtend();
    if (!permission.isAuth && !permission.hasAccess) {
      await PhotoManager.openSetting();
      return;
    }
    final file = await ImagePicker().pickImage(source: ImageSource.camera);
    if (file != null && mounted)
      Navigator.pop(context, StatusMediaSelection.file(file));
  }

  Future<void> _choose(AssetEntity asset) async {
    final file = await asset.file;
    if (file != null && mounted)
      Navigator.pop(context, StatusMediaSelection.file(XFile(file.path)));
  }

  Future<void> _textStatus() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panel,
        title: const Text('Create text status'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 5,
          maxLength: 500,
          decoration: const InputDecoration(
            hintText: 'What would you like to share?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Next'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null && value.trim().isNotEmpty && mounted)
      Navigator.pop(context, StatusMediaSelection.text(value.trim()));
  }

  void _comingSoon(String feature) => ScaffoldMessenger.of(context)
      .showSnackBar(
        SnackBar(content: Text('$feature is coming soon to MTAA status.')),
      );

  Widget _quickAction(IconData icon, String label, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Column(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: const BoxDecoration(
                  color: Color(0xFF26343B),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    body: SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 8),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white38,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          SizedBox(
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Text(
                  'Add status',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Positioned(
                  left: 4,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
            child: Row(
              children: [
                _quickAction(Icons.edit_outlined, 'Text', _textStatus),
                _quickAction(
                  Icons.grid_view_rounded,
                  'Layout',
                  () => _comingSoon('Layout'),
                ),
                _quickAction(
                  Icons.mic_none_rounded,
                  'Voice',
                  () => _comingSoon('Voice status'),
                ),
                _quickAction(
                  Icons.auto_awesome,
                  'AI images',
                  () => _comingSoon('AI images'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<AssetPathEntity>(
                      value: selectedAlbum,
                      dropdownColor: _panel,
                      icon: const Icon(
                        Icons.keyboard_arrow_down,
                        color: Colors.white,
                      ),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                      isExpanded: true,
                      hint: const Text(
                        'Recents',
                        style: TextStyle(color: Colors.white),
                      ),
                      items: albums
                          .map(
                            (a) => DropdownMenuItem(
                              value: a,
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (a) {
                        if (a != null) {
                          setState(() => selectedAlbum = a);
                          _loadAssets();
                        }
                      },
                    ),
                  ),
                ),
                Text(
                  '${assets.length} items',
                  style: TextStyle(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator(color: _green))
                : error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.photo_library_outlined,
                            color: _muted,
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70),
                          ),
                          TextButton(
                            onPressed: PhotoManager.openSetting,
                            child: const Text('Open settings'),
                          ),
                        ],
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 2,
                          mainAxisSpacing: 2,
                        ),
                    itemCount: assets.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0)
                        return InkWell(
                          onTap: _camera,
                          child: Container(
                            color: const Color(0xFF202C33),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.camera_alt_outlined,
                                  color: Colors.white,
                                  size: 34,
                                ),
                                SizedBox(height: 7),
                                Text(
                                  'Camera',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      final asset = assets[index - 1];
                      return GestureDetector(
                        onTap: () => _choose(asset),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FutureBuilder<Uint8List?>(
                              future: asset.thumbnailDataWithSize(
                                const ThumbnailSize(360, 360),
                              ),
                              builder: (context, snapshot) => snapshot.hasData
                                  ? Image.memory(
                                      snapshot.data!,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(color: const Color(0xFF202C33)),
                            ),
                            if (asset.type == AssetType.video)
                              Positioned(
                                right: 5,
                                bottom: 5,
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.videocam,
                                      color: Colors.white,
                                      size: 15,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      _duration(asset.duration),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );

  String _duration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
