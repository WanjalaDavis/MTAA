import 'package:flutter/material.dart';

import 'main.dart';
import 'external_video_preview.dart';

class StoryReelsViewer extends StatefulWidget {
  final List<dynamic> stories;
  final int initialIndex;
  const StoryReelsViewer({
    super.key,
    required this.stories,
    required this.initialIndex,
  });
  @override
  State<StoryReelsViewer> createState() => _StoryReelsViewerState();
}

class _StoryReelsViewerState extends State<StoryReelsViewer> {
  late final PageController controller;
  late final List<List<dynamic>> peopleStories;
  late final List<int> originalIndexes;
  int initialPerson = 0;
  int initialStory = 0;

  @override
  void initState() {
    super.initState();
    final grouped = <String, List<dynamic>>{};
    final firstIndexes = <String, int>{};
    for (var i = 0; i < widget.stories.length; i++) {
      final story = Map<String, dynamic>.from(widget.stories[i] as Map);
      final key = story['user_id'].toString();
      grouped.putIfAbsent(key, () => []);
      firstIndexes.putIfAbsent(key, () => i);
      grouped[key]!.add(story);
    }
    peopleStories = grouped.values.toList();
    originalIndexes = grouped.keys.map((key) => firstIndexes[key]!).toList();
    for (var p = 0; p < peopleStories.length; p++) {
      final found = peopleStories[p].indexWhere(
        (story) =>
            story['id'].toString() ==
            (widget.stories[widget.initialIndex] as Map)['id'].toString(),
      );
      if (found >= 0) {
        initialPerson = p;
        initialStory = found;
        break;
      }
    }
    controller = PageController(initialPage: initialPerson);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        PageView.builder(
          controller: controller,
          scrollDirection: Axis.vertical,
          itemCount: peopleStories.length,
          itemBuilder: (c, i) => _StoryPersonPager(
            key: ValueKey('person-${peopleStories[i].first['user_id']}'),
            stories: peopleStories[i],
            initialIndex: i == initialPerson ? initialStory : 0,
          ),
        ),
        Positioned(
          top: MediaQuery.of(c).padding.top + 8,
          left: 12,
          child: IconButton(
            onPressed: () => Navigator.pop(c),
            icon: const Icon(Icons.arrow_back, color: Colors.white, size: 28),
          ),
        ),
      ],
    ),
  );
}

class _StoryPersonPager extends StatefulWidget {
  final List<dynamic> stories;
  final int initialIndex;
  const _StoryPersonPager({
    super.key,
    required this.stories,
    required this.initialIndex,
  });
  @override
  State<_StoryPersonPager> createState() => _StoryPersonPagerState();
}

class _StoryPersonPagerState extends State<_StoryPersonPager> {
  late final PageController controller;
  int current = 0;
  DateTime pageStarted = DateTime.now();

  @override
  void initState() {
    super.initState();
    current = widget.initialIndex;
    controller = PageController(initialPage: current);
    WidgetsBinding.instance.addPostFrameCallback((_) => markViewed(current));
  }

  Future<void> markViewed(int index) async {
    if (index < 0 || index >= widget.stories.length) return;
    try {
      await Api.post('/api/stories/${widget.stories[index]['id']}/view', {});
    } catch (_) {}
  }

  Future<void> changed(int index) async {
    final elapsed = DateTime.now().difference(pageStarted).inMilliseconds;
    if (elapsed > 0 && current < widget.stories.length) {
      try {
        await Api.post(
          '/api/stories/${widget.stories[current]['id']}/engagement',
          {'eventType': 'watch', 'watchMs': elapsed},
        );
      } catch (_) {}
    }
    current = index;
    pageStarted = DateTime.now();
    await markViewed(index);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: controller,
    scrollDirection: Axis.horizontal,
    itemCount: widget.stories.length,
    onPageChanged: changed,
    itemBuilder: (context, index) => _StoryReelPage(
      story: Map<String, dynamic>.from(widget.stories[index] as Map),
    ),
  );
}

class _StoryReelPage extends StatefulWidget {
  final Map<String, dynamic> story;
  const _StoryReelPage({required this.story});
  @override
  State<_StoryReelPage> createState() => _StoryReelPageState();
}

class _StoryReelPageState extends State<_StoryReelPage> {
  void openCreatorProfile() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SocialProfileSheet(
        userId: (widget.story['user_id'] as num).toInt(),
        initialName: widget.story['full_name']?.toString() ?? 'Mtaa user',
        initialAvatar: widget.story['avatar_url']?.toString(),
      ),
    );
  }

  bool liked = false;
  bool following = false;
  @override
  void initState() {
    super.initState();
    liked = widget.story['liked'] == true;
    following =
        widget.story['followed'] == true || widget.story['followed'] == 1;
  }

  Future<void> like() async {
    try {
      final r = await Api.post('/api/stories/${widget.story['id']}/like', {
        'reaction': '❤️',
      });
      if (mounted) setState(() => liked = r['liked'] == true);
    } catch (_) {}
  }

  Future<void> toggleFollow() async {
    final id = widget.story['user_id'];
    try {
      if (following) {
        await Api.request('DELETE', '/api/users/$id/follow');
      } else {
        await Api.post('/api/users/$id/follow', {});
      }
      if (mounted) setState(() => following = !following);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  Future<void> reshare() async {
    try {
      await Api.post('/api/stories/${widget.story['id']}/reshare', {
        'privacy': 'contacts',
        'audienceIds': [],
      });
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reshared to your contacts.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  void comments() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: panel,
    builder: (_) =>
        StoryCommentsSheet(storyId: (widget.story['id'] as num).toInt()),
  );
  @override
  Widget build(BuildContext c) {
    final type = widget.story['media_type'].toString();
    final caption = (widget.story['caption'] ?? '').toString();
    final original = widget.story['original_creator'];
    Widget media;
    if (type == 'image') {
      media = Image.network(
        Api.absolute(widget.story['media_url'].toString()),
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.broken_image, color: Colors.white, size: 48),
        ),
      );
    } else if (type == 'video') {
      media = Center(
        child: GestureDetector(
          onTap: () => native.invokeMethod('openUrl', {
            'url': Api.absolute(widget.story['media_url'].toString()),
          }),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 76,
              ),
              SizedBox(height: 12),
              Text('Play video', style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
      );
    } else if (type == 'youtube' || type == 'tiktok') {
      media = ExternalVideoPreview(
        url: (widget.story['external_url'] ?? '').toString(),
        platform: type,
        fullScreen: true,
        onTap: () => native.invokeMethod('openUrl', {
          'url': widget.story['external_url'].toString(),
        }),
      );
    } else {
      media = Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            caption,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: Colors.black, child: media),
        Positioned(
          left: 16,
          right: 78,
          bottom: 34,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.story['full_name'].toString(),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (original != null)
                Text(
                  'Reshared from $original',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              if (caption.isNotEmpty && type != 'text')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    caption,
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          right: 12,
          bottom: 45,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: openCreatorProfile,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 25,
                      backgroundColor: panelSoft,
                      backgroundImage:
                          (widget.story['avatar_url'] != null &&
                              widget.story['avatar_url'].toString().isNotEmpty)
                          ? NetworkImage(
                              Api.absolute(
                                widget.story['avatar_url'].toString(),
                              ),
                            )
                          : null,
                      child:
                          (widget.story['avatar_url'] == null ||
                              widget.story['avatar_url'].toString().isEmpty)
                          ? const Icon(
                              Icons.person_rounded,
                              color: Colors.white,
                              size: 28,
                            )
                          : null,
                    ),
                    if (widget.story['user_id'].toString() !=
                        Api.me!['id'].toString())
                      Positioned(
                        bottom: -5,
                        right: -4,
                        child: Container(
                          decoration: BoxDecoration(
                            color: purple,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.black, width: 2),
                          ),
                          child: Icon(
                            following ? Icons.check : Icons.add,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              IconButton(
                onPressed: like,
                icon: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? Colors.pink : Colors.white,
                  size: 32,
                ),
              ),
              Text(
                '${widget.story['likes'] ?? 0}',
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              IconButton(
                onPressed: comments,
                icon: const Icon(
                  Icons.mode_comment_outlined,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              Text(
                '${widget.story['comments'] ?? 0}',
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              if (widget.story['user_id'].toString() !=
                  Api.me!['id'].toString())
                IconButton(
                  onPressed: toggleFollow,
                  icon: Icon(
                    following
                        ? Icons.person_remove_alt_1_rounded
                        : Icons.person_add_alt_1_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              if (widget.story['user_id'].toString() !=
                  Api.me!['id'].toString())
                Text(
                  following ? 'Following' : 'Follow',
                  style: TextStyle(color: Colors.white),
                ),
              if (widget.story['privacy'] == 'public') ...[
                const SizedBox(height: 16),
                IconButton(
                  onPressed: reshare,
                  icon: const Icon(
                    Icons.repeat_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                const Text('Share', style: TextStyle(color: Colors.white)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class SocialProfileSheet extends StatefulWidget {
  final int userId;
  final String initialName;
  final String? initialAvatar;
  const SocialProfileSheet({
    super.key,
    required this.userId,
    required this.initialName,
    this.initialAvatar,
  });
  @override
  State<SocialProfileSheet> createState() => _SocialProfileSheetState();
}

class _SocialProfileSheetState extends State<SocialProfileSheet> {
  bool loading = true, loadingMore = false;
  String list = 'followers';
  int followers = 0, following = 0, offset = 0;
  bool isFollowing = false, hasMore = false;
  Map<String, dynamic>? account;
  List<dynamic> people = [];
  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  Future<void> load({bool reset = false}) async {
    if (reset) {
      setState(() {
        loading = true;
        offset = 0;
        people = [];
      });
    } else {
      setState(() => loadingMore = true);
    }
    try {
      final data = await Api.request(
        'GET',
        '/api/users/\${widget.userId}/social?list=\$list&limit=30&offset=\${reset ? 0 : offset}',
      );
      if (!mounted) return;
      setState(() {
        account = Map<String, dynamic>.from(data['account'] ?? {});
        followers = (data['followers'] as num?)?.toInt() ?? 0;
        following = (data['following'] as num?)?.toInt() ?? 0;
        isFollowing = data['isFollowing'] == true || data['isFollowing'] == 1;
        final rows = List<dynamic>.from(data['people'] ?? []);
        if (reset)
          people = rows;
        else
          people.addAll(rows);
        offset = people.length;
        hasMore = data['hasMore'] == true;
        loading = false;
        loadingMore = false;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          loadingMore = false;
        });
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  Future<void> changeList(String next) async {
    if (list == next) return;
    setState(() => list = next);
    await load(reset: true);
  }

  Future<void> toggleFollow(int id, bool currentlyFollowing) async {
    try {
      if (currentlyFollowing) {
        await Api.request('DELETE', '/api/users/$id/follow');
      } else {
        await Api.post('/api/users/$id/follow', {});
      }
      await load(reset: true);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = account?['full_name']?.toString() ?? widget.initialName;
    final avatar =
        account?['avatar_url']?.toString() ?? widget.initialAvatar ?? '';
    final isOwn = widget.userId.toString() == Api.me?['id']?.toString();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .78,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: mutedInk.withOpacity(.6),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 31,
                    backgroundColor: panelSoft,
                    backgroundImage: avatar.isNotEmpty
                        ? NetworkImage(Api.absolute(avatar))
                        : null,
                    child: avatar.isEmpty
                        ? const Icon(
                            Icons.person,
                            color: Colors.white,
                            size: 32,
                          )
                        : null,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if ((account?['username'] ?? '').toString().isNotEmpty)
                          Text(
                            "@${account!['username']}",
                            style: TextStyle(color: mutedInk, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                  if (!isOwn)
                    OutlinedButton(
                      onPressed: () => toggleFollow(widget.userId, isFollowing),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(
                          color: isFollowing ? mutedInk : purple,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                      child: Text(isFollowing ? 'Following' : 'Follow'),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(child: _countTab('Followers', followers, 'followers')),
                Expanded(child: _countTab('Following', following, 'following')),
              ],
            ),
            Divider(color: panelSoft, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  list == 'followers'
                      ? 'People following $name'
                      : 'People $name follows',
                  style: TextStyle(
                    color: mutedInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            Expanded(
              child: loading
                  ? Center(child: CircularProgressIndicator(color: purple))
                  : people.isEmpty
                  ? Center(
                      child: Text(
                        list == 'followers'
                            ? 'No followers yet'
                            : 'Not following anyone yet',
                        style: TextStyle(color: mutedInk),
                      ),
                    )
                  : ListView.builder(
                      itemCount: people.length + (hasMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == people.length)
                          return Padding(
                            padding: const EdgeInsets.all(12),
                            child: Center(
                              child: TextButton(
                                onPressed: loadingMore ? null : () => load(),
                                child: Text(
                                  loadingMore ? 'Loading…' : 'Load more',
                                  style: TextStyle(color: purple),
                                ),
                              ),
                            ),
                          );
                        final person = Map<String, dynamic>.from(
                          people[index] as Map,
                        );
                        final personId = (person['id'] as num).toInt();
                        final personAvatar =
                            person['avatar_url']?.toString() ?? '';
                        final followed =
                            person['followed'] == true ||
                            person['followed'] == 1;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: panelSoft,
                            backgroundImage: personAvatar.isNotEmpty
                                ? NetworkImage(Api.absolute(personAvatar))
                                : null,
                            child: personAvatar.isEmpty
                                ? Icon(Icons.person, color: ink)
                                : null,
                          ),
                          title: Text(
                            person['full_name']?.toString() ?? 'Mtaa user',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle:
                              (person['username'] ?? '').toString().isNotEmpty
                              ? Text(
                                  "@${person['username']}",
                                  style: TextStyle(color: mutedInk),
                                )
                              : null,
                          trailing: personId == (Api.me?['id'] as num?)?.toInt()
                              ? null
                              : SizedBox(
                                  height: 34,
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        toggleFollow(personId, followed),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: ink,
                                      side: BorderSide(
                                        color: followed ? panelSoft : purple,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    child: Text(
                                      followed ? 'Following' : 'Follow',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _countTab(String label, int count, String value) => InkWell(
    onTap: () => changeList(value),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: list == value ? purple : Colors.transparent,
            width: 2,
          ),
        ),
      ),
      child: Column(
        children: [
          Text(
            count.toString(),
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 19,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: list == value ? ink : mutedInk,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}
