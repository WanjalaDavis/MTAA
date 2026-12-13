const fs = require('fs');
const root = 'C:/Users/USER/OneDrive/Desktop/MTAA/';
function file(rel) { return fs.readFileSync(root + rel, 'utf8'); }
function save(rel, s) { fs.writeFileSync(root + rel, s, 'utf8'); console.log('patched ' + rel); }
let p = 'lib/main.dart', s = file(p);
if (!s.includes("import 'external_video_preview.dart';")) s = s.replace("import 'story_reels_viewer.dart';", "import 'story_reels_viewer.dart';\nimport 'external_video_preview.dart';");
let n = 0;
s = s.replace(/\s*Positioned\(\s*bottom:\s*30,\s*child:\s*Text\(\s*'M',[\s\S]*?\n\s*\),(?=\s*\n\s*\],)/, () => { n++; return ''; });
if (n !== 1) throw new Error('Splash M removal=' + n);
const externalCard = /\s+else\s+GestureDetector\(\s+onTap: \(\) => openReels\(storyIndex\),\s+child: Container\(\s+height: 90,\s+width: double\.infinity,\s+color: brandMint,[\s\S]*?\n\s+\),\s+\),/;
n = 0;
s = s.replace(externalCard, () => {
  n++;
  return [
"                          else if (type == 'youtube' || type == 'tiktok')",
"                            Padding(",
"                              padding: const EdgeInsets.symmetric(horizontal: 12),",
"                              child: ExternalVideoPreview(",
"                                url: st['external_url'].toString(),",
"                                platform: type,",
"                                height: 205,",
"                                onTap: () => native.invokeMethod('openUrl', {",
"                                  'url': st['external_url'].toString(),",
"                                }),",
"                              ),",
"                            )",
"                          else",
"                            GestureDetector(",
"                              onTap: () => openReels(storyIndex),",
"                              child: Container(",
"                                height: 90,",
"                                width: double.infinity,",
"                                color: brandMint,",
"                                child: const Icon(Icons.link, size: 48, color: purple),",
"                              ),",
"                            ),"
  ].join('\n');
});
if (n !== 1) throw new Error('External card replacement=' + n);
const urlBlock = /\s+if \(st\['external_url'\] != null\)\s+Padding\(\s+padding: const EdgeInsets\.symmetric\(\s+horizontal: 16,\s+vertical: 4,\s+\),\s+child: SelectableText\(\s+st\['external_url'\]\.toString\(\),\s+style: TextStyle\(color: purple\),\s+\),\s+\),/;
n = 0; s = s.replace(urlBlock, () => { n++; return ''; });
if (n !== 1) throw new Error('URL text block=' + n);
const actionBlock = /\s+if \(type == 'youtube' \|\| type == 'tiktok'\) \.\.\.\[\s+TextButton\([\s\S]*?child: const Text\('Copy link'\),\s+\),\s+\],/;
n = 0; s = s.replace(actionBlock, () => { n++; return ''; });
if (n !== 1) throw new Error('External buttons=' + n);
save(p, s);

p = 'lib/story_reels_viewer.dart'; s = file(p);
if (!s.includes("import 'external_video_preview.dart';")) s = s.replace("import 'main.dart';", "import 'main.dart';\nimport 'external_video_preview.dart';");
const oldViewer = /    \} else \{\s+media = Center\(\s+child: Padding\(\s+padding: const EdgeInsets\.all\(28\),\s+child: Text\(\s+type == 'text'\s+\? caption\s+\: \(widget\.story\['external_url'\] \?\? 'Open shared video'\)\s+\.toString\(\),[\s\S]*?\n\s+\);\s+\}\s+return Stack\(/;
n = 0;
s = s.replace(oldViewer, () => {
  n++;
  return [
"    } else if (type == 'youtube' || type == 'tiktok') {",
"      media = ExternalVideoPreview(",
"        url: (widget.story['external_url'] ?? '').toString(),",
"        platform: type,",
"        fullScreen: true,",
"        onTap: () => native.invokeMethod('openUrl', {",
"          'url': widget.story['external_url'].toString(),",
"        }),",
"      );",
"    } else {",
"      media = Center(",
"        child: Padding(",
"          padding: const EdgeInsets.all(28),",
"          child: Text(",
"            caption,",
"            textAlign: TextAlign.center,",
"            style: const TextStyle(",
"              color: Colors.white,",
"              fontSize: 24,",
"              fontWeight: FontWeight.w700,",
"            ),",
"          ),",
"        ),",
"      );",
"    }",
"    return Stack("
  ].join('\n');
});
if (n !== 1) throw new Error('Viewer preview replacement=' + n);
save(p, s);

for (const [rel, from, to] of [
 ['android/app/src/main/res/drawable/mtaa_icon_classic.xml',
  '<path android:fillColor="#062B1B" android:pathData="M31,45h7l8,12 8,-12h7v24h-7v-13l-8,11 -8,-11v13h-7zM65,45h20v6h-7v18h-6v-18h-7z"/>',
  '<path android:fillColor="#062B1B" android:pathData="M34,50a5,5 0,1 0,10 0a5,5 0,1 0,-10 0 M49,50a5,5 0,1 0,10 0a5,5 0,1 0,-10 0 M64,50a5,5 0,1 0,10 0a5,5 0,1 0,-10 0"/>'],
 ['android/app/src/main/res/drawable/mtaa_icon_minimal.xml',
  '<path android:fillColor="#452D63" android:pathData="M31,38h8l15,17 15,-17h8v33h-8v-21l-15,17 -15,-17v21h-8z"/>',
  '<path android:fillColor="#452D63" android:pathData="M35,51a5,5 0,1 0,10 0a5,5 0,1 0,-10 0 M49,51a5,5 0,1 0,10 0a5,5 0,1 0,-10 0 M63,51a5,5 0,1 0,10 0a5,5 0,1 0,-10 0"/>']
]) {
  s = file(rel);
  if (!s.includes(from)) throw new Error('Missing icon path: ' + rel);
  save(rel, s.replace(from, to));
}
