const fs=require('fs');
const p='C:/Users/USER/OneDrive/Desktop/MTAA/lib/main.dart';
let s=fs.readFileSync(p,'utf8').split(/\r?\n/).join('\n');
const anchor=s.indexOf('itemCount: peopleWithStories.length');
const start=s.indexOf('                    return Card(',anchor);
const end=s.indexOf('\n                  },\n                ),',start);
if(anchor<0||start<0||end<0) throw new Error('Could not isolate status list row');
const row = [
"                    final avatarUrl = st['avatar_url']?.toString();",
"                    final viewed = st['viewed'] == true || st['viewed'] == 1;",
"                    final name = mine ? 'Your status' : st['full_name'].toString();",
"                    return Material(",
"                      color: Colors.transparent,",
"                      child: InkWell(",
"                        borderRadius: BorderRadius.circular(40),",
"                        onTap: () => openReels(storyIndex),",
"                        child: Padding(",
"                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),",
"                          child: Row(",
"                            children: [",
"                              Container(",
"                                width: 62,",
"                                height: 62,",
"                                padding: const EdgeInsets.all(3),",
"                                decoration: BoxDecoration(",
"                                  shape: BoxShape.circle,",
"                                  border: Border.all(",
"                                    color: viewed ? mutedInk.withValues(alpha: .55) : purple,",
"                                    width: 2.5,",
"                                  ),",
"                                ),",
"                                child: ClipOval(",
"                                  child: avatarUrl != null && avatarUrl.isNotEmpty",
"                                      ? Image.network(",
"                                          Api.absolute(avatarUrl),",
"                                          fit: BoxFit.cover,",
"                                          errorBuilder: (_, __, ___) => _statusInitial(st, mine),",
"                                        )",
"                                      : _statusInitial(st, mine),",
"                                ),",
"                              ),",
"                              const SizedBox(width: 14),",
"                              Expanded(",
"                                child: Text(",
"                                  name,",
"                                  maxLines: 1,",
"                                  overflow: TextOverflow.ellipsis,",
"                                  style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w700),",
"                                ),",
"                              ),",
"                            ],",
"                          ),",
"                        ),",
"                      ),",
"                    );"
].join('\n');
s=s.slice(0,start)+row+s.slice(end);
const helper = [
"  Widget _statusInitial(Map<String, dynamic> story, bool mine) {",
"    final name = (story['full_name'] ?? '').toString().trim();",
"    return Container(",
"      color: panelSoft,",
"      alignment: Alignment.center,",
"      child: Text(",
"        mine ? 'Y' : (name.isEmpty ? '?' : name[0].toUpperCase()),",
"        style: TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w800),",
"      ),",
"    );",
"  }",
""
].join('\n');
const insert=s.indexOf('  @override\n  Widget build(BuildContext context) => Column(',s.indexOf('class _StoriesPageState'));
if(insert<0) throw new Error('Stories build method not found');
s=s.slice(0,insert)+helper+s.slice(insert);
fs.writeFileSync(p,s,'utf8');
console.log('Replaced status cards with circular avatar + name rows.');
