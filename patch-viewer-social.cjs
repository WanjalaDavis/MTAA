const fs=require('fs');
const p='C:/Users/USER/OneDrive/Desktop/MTAA/lib/story_reels_viewer.dart';
let s=fs.readFileSync(p,'utf8');
const anchor="class _StoryReelPageState extends State<_StoryReelPage> {";
if(!s.includes(anchor)) throw new Error('viewer state anchor missing');
if(!s.includes('void openCreatorProfile()')) {
 s=s.replace(anchor,anchor+String.raw`
  void openCreatorProfile() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SocialProfileSheet(userId: (widget.story['user_id'] as num).toInt(), initialName: widget.story['full_name']?.toString() ?? 'Mtaa user', initialAvatar: widget.story['avatar_url']?.toString()),
    );
  }
`);
}
const old = String.raw`        Positioned(
          right: 12,
          bottom: 45,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: like,`;
const newer = String.raw`        Positioned(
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
                      backgroundImage: (widget.story['avatar_url'] != null && widget.story['avatar_url'].toString().isNotEmpty)
                          ? NetworkImage(Api.absolute(widget.story['avatar_url'].toString()))
                          : null,
                      child: (widget.story['avatar_url'] == null || widget.story['avatar_url'].toString().isEmpty)
                          ? const Icon(Icons.person_rounded, color: Colors.white, size: 28)
                          : null,
                    ),
                    if (widget.story['user_id'].toString() != Api.me!['id'].toString())
                      Positioned(
                        bottom: -5, right: -4,
                        child: Container(
                          decoration: BoxDecoration(color: purple, shape: BoxShape.circle, border: Border.all(color: Colors.black, width: 2)),
                          child: Icon(following ? Icons.check : Icons.add, color: Colors.white, size: 18),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              IconButton(
                onPressed: like,`;
if(s.includes(old)) s=s.replace(old,newer);
else if(!s.includes('onTap: openCreatorProfile')) throw new Error('right action column anchor missing');
const tail = String.raw`
class SocialProfileSheet extends StatefulWidget {
  final int userId;
  final String initialName;
  final String? initialAvatar;
  const SocialProfileSheet({super.key, required this.userId, required this.initialName, this.initialAvatar});
  @override
  State<SocialProfileSheet> createState() => _SocialProfileSheetState();
}

class _SocialProfileSheetState extends State<SocialProfileSheet> {
  bool loading = true, loadingMore = false;
  String list = 'followers';
  int followers = 0, following = 0, offset = 0;
  bool isFollowing = false, hasMore = false;
  Map<String,dynamic>? account;
  List<dynamic> people = [];

  @override
  void initState() { super.initState(); load(reset: true); }

  Future<void> load({bool reset = false}) async {
    if (reset) { setState(() { loading = true; offset = 0; people = []; }); }
    else { setState(() => loadingMore = true); }
    try {
      final data = await Api.request('GET','/api/users/\${widget.userId}/social?list=\$list&limit=30&offset=\${reset ? 0 : offset}');
      if (!mounted) return;
      setState(() {
        account = Map<String,dynamic>.from(data['account'] ?? {});
        followers = (data['followers'] as num?)?.toInt() ?? 0;
        following = (data['following'] as num?)?.toInt() ?? 0;
        isFollowing = data['isFollowing'] == true || data['isFollowing'] == 1;
        final rows = List<dynamic>.from(data['people'] ?? []);
        if (reset) people = rows; else people.addAll(rows);
        offset = people.length;
        hasMore = data['hasMore'] == true;
        loading = false; loadingMore = false;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; loadingMore = false; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ',''))));
    }
  }

  Future<void> changeList(String next) async {
    if (list == next) return;
    setState(() => list = next);
    await load(reset: true);
  }

  Future<void> toggleFollow(int id, bool currentlyFollowing) async {
    try {
      if (currentlyFollowing) { await Api.request('DELETE','/api/users/$id/follow'); }
      else { await Api.post('/api/users/$id/follow',{}); }
      await load(reset: true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ',''))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = account?['full_name']?.toString() ?? widget.initialName;
    final avatar = account?['avatar_url']?.toString() ?? widget.initialAvatar ?? '';
    final isOwn = widget.userId.toString() == Api.me?['id']?.toString();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .78,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 42,height: 4,decoration: BoxDecoration(color: mutedInk.withOpacity(.6),borderRadius: BorderRadius.circular(4))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20,18,20,12),
              child: Row(children: [
                CircleAvatar(radius: 31,backgroundColor: panelSoft,backgroundImage: avatar.isNotEmpty ? NetworkImage(Api.absolute(avatar)) : null,child: avatar.isEmpty ? const Icon(Icons.person,color: Colors.white,size:32) : null),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
                  Text(name,style: const TextStyle(color: ink,fontSize: 18,fontWeight: FontWeight.w700)),
                  if ((account?['username'] ?? '').toString().isNotEmpty) Text('@\${account!['username']}',style: const TextStyle(color: mutedInk,fontSize: 13)),
                ])),
                if (!isOwn) OutlinedButton(
                  onPressed: () => toggleFollow(widget.userId,isFollowing),
                  style: OutlinedButton.styleFrom(foregroundColor: ink,side: BorderSide(color: isFollowing ? mutedInk : purple),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
                  child: Text(isFollowing ? 'Following' : 'Follow'),
                ),
              ]),
            ),
            Row(children: [
              Expanded(child: _countTab('Followers',followers,'followers')),
              Expanded(child: _countTab('Following',following,'following')),
            ]),
            const Divider(color: panelSoft,height: 1),
            Padding(padding: const EdgeInsets.fromLTRB(18,14,18,8),child: Align(alignment: Alignment.centerLeft,child: Text(list == 'followers' ? 'People following $name' : 'People $name follows',style: const TextStyle(color: mutedInk,fontSize: 13,fontWeight: FontWeight.w600)))),
            Expanded(child: loading ? const Center(child: CircularProgressIndicator(color: purple)) : people.isEmpty
              ? Center(child: Text(list == 'followers' ? 'No followers yet' : 'Not following anyone yet',style: const TextStyle(color: mutedInk)))
              : ListView.builder(itemCount: people.length + (hasMore ? 1 : 0),itemBuilder: (context,index) {
                  if (index == people.length) return Padding(padding: const EdgeInsets.all(12),child: Center(child: TextButton(onPressed: loadingMore ? null : () => load(),child: Text(loadingMore ? 'Loading…' : 'Load more',style: const TextStyle(color: purple)))));
                  final person = Map<String,dynamic>.from(people[index] as Map);
                  final personId = (person['id'] as num).toInt();
                  final personAvatar = person['avatar_url']?.toString() ?? '';
                  final followed = person['followed'] == true || person['followed'] == 1;
                  return ListTile(
                    leading: CircleAvatar(backgroundColor: panelSoft,backgroundImage: personAvatar.isNotEmpty ? NetworkImage(Api.absolute(personAvatar)) : null,child: personAvatar.isEmpty ? const Icon(Icons.person,color: ink) : null),
                    title: Text(person['full_name']?.toString() ?? 'Mtaa user',style: const TextStyle(color: ink,fontWeight: FontWeight.w600)),
                    subtitle: (person['username'] ?? '').toString().isNotEmpty ? Text('@\${person['username']}',style: const TextStyle(color: mutedInk)) : null,
                    trailing: personId == (Api.me?['id'] as num?)?.toInt() ? null : SizedBox(height:34,child: OutlinedButton(onPressed: () => toggleFollow(personId,followed),style: OutlinedButton.styleFrom(foregroundColor: ink,side: BorderSide(color: followed ? panelSoft : purple),padding: const EdgeInsets.symmetric(horizontal: 13),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),child: Text(followed ? 'Following' : 'Follow',style: const TextStyle(fontSize: 12)))),
                  );
                })),
          ],
        ),
      ),
    );
  }

  Widget _countTab(String label, int count, String value) => InkWell(
    onTap: () => changeList(value),
    child: Container(padding: const EdgeInsets.symmetric(vertical: 14),decoration: BoxDecoration(border: Border(bottom: BorderSide(color: list == value ? purple : Colors.transparent,width: 2))),
      child: Column(children: [
        Text(count.toString(),style: const TextStyle(color: ink,fontWeight: FontWeight.w800,fontSize: 19)),
        Text(label,style: TextStyle(color: list == value ? ink : mutedInk,fontSize: 12)),
      ]),
    ),
  );
}
`;
if(!s.includes('class SocialProfileSheet')) s += tail;
fs.writeFileSync(p,s);
console.log('Added TikTok-style creator profile sheet and avatar entry point.');
