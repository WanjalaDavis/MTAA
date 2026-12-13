const fs=require('fs');
const p='C:/Users/USER/OneDrive/Desktop/MTAA/server/src/stories.js';
let s=fs.readFileSync(p,'utf8');
const anchor="  app.get('/api/story-audience', auth, async(q,s,n) => {";
if(!s.includes(anchor)) throw new Error('anchor missing');
if(!s.includes("app.get('/api/users/:id/social'")){
const route = [
"  app.get('/api/users/:id/social', auth, async(q,s,n) => {",
"    try {",
"      await ready;",
"      const target=Number(q.params.id), viewer=Number(q.user.sub);",
"      if(!Number.isSafeInteger(target)||target<=0) return s.status(400).json({error:'Invalid account.'});",
"      const account=await query('SELECT u.id,u.full_name,p.username,p.avatar_url FROM users u LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.id=?',[target]);",
"      if(!account.length) return s.status(404).json({error:'Account not found.'});",
"      const counts=await query('SELECT (SELECT COUNT(*) FROM user_follows WHERE following_id=?) AS followers,(SELECT COUNT(*) FROM user_follows WHERE follower_id=?) AS following,EXISTS(SELECT 1 FROM user_follows WHERE follower_id=? AND following_id=?) AS followed',[target,target,viewer,target]);",
"      const kind=q.query.list==='following'?'following':'followers';",
"      const limit=Math.min(Math.max(Number(q.query.limit)||30,1),50), offset=Math.max(Number(q.query.offset)||0,0);",
"      const sql=kind==='followers' ? 'SELECT u.id,u.full_name,p.username,p.avatar_url,EXISTS(SELECT 1 FROM user_follows x WHERE x.follower_id=? AND x.following_id=u.id) AS followed FROM user_follows f JOIN users u ON u.id=f.follower_id LEFT JOIN user_profiles p ON p.user_id=u.id WHERE f.following_id=? ORDER BY f.created_at DESC LIMIT ? OFFSET ?' : 'SELECT u.id,u.full_name,p.username,p.avatar_url,EXISTS(SELECT 1 FROM user_follows x WHERE x.follower_id=? AND x.following_id=u.id) AS followed FROM user_follows f JOIN users u ON u.id=f.following_id LEFT JOIN user_profiles p ON p.user_id=u.id WHERE f.follower_id=? ORDER BY f.created_at DESC LIMIT ? OFFSET ?';",
"      const people=await query(sql,[viewer,target,limit,offset]);",
"      const total=kind==='followers'?Number(counts[0].followers):Number(counts[0].following);",
"      s.json({account:account[0],followers:Number(counts[0].followers),following:Number(counts[0].following),isFollowing:!!counts[0].followed,list:kind,people,hasMore:offset+people.length<total});",
"    } catch(e) { n(e); }",
"  });",
""
].join('\n');
s=s.replace(anchor,route+anchor);
}
fs.writeFileSync(p,s);
console.log('Added paginated social profile endpoint.');
