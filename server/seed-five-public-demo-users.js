require('dotenv').config();
const mysql = require('mysql2/promise');
(async()=>{
 const db=await mysql.createConnection({host:process.env.DB_HOST||'127.0.0.1',port:+(process.env.DB_PORT||3306),user:process.env.DB_USER||'root',password:process.env.DB_PASSWORD||'',database:process.env.DB_NAME});
 const demo=[
  ['Amani Wekesa','+254700001001','amani.demo@mtaa.test','amani_wekesa','Small moments, big memories. 🌿'],
  ['Zuri Achieng','+254700001002','zuri.demo@mtaa.test','zuri_achieng','Good energy only. What made you smile today? ☀️'],
  ['Brian Otieno','+254700001003','brian.demo@mtaa.test','brian_otieno','Building ideas and connecting people. 💡'],
  ['Faith Nyambura','+254700001004','faith.demo@mtaa.test','faith_nyambura','Choose kindness. It always matters. 💚'],
  ['Kevin Mwangi','+254700001005','kevin.demo@mtaa.test','kevin_mwangi','Exploring new places and new possibilities. 🌍']
 ];
 await db.query("CREATE TABLE IF NOT EXISTS user_profiles(user_id BIGINT UNSIGNED PRIMARY KEY,about VARCHAR(160) NULL,username VARCHAR(30) NULL UNIQUE,links VARCHAR(1000) NULL,avatar_url VARCHAR(500) NULL,updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,CONSTRAINT user_profiles_user_fk FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
 await db.query("CREATE TABLE IF NOT EXISTS stories(id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,user_id BIGINT UNSIGNED NOT NULL,media_url VARCHAR(500) NULL,media_type ENUM('image','video','text','youtube','tiktok') NOT NULL,caption VARCHAR(500) NULL,external_url VARCHAR(1000) NULL,privacy ENUM('contacts','public','selected','contacts_except') NOT NULL DEFAULT 'contacts',original_story_id BIGINT UNSIGNED NULL,created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,expires_at DATETIME NOT NULL,INDEX stories_expiry_idx(expires_at),INDEX stories_user_idx(user_id,created_at),INDEX stories_discover_idx(privacy,expires_at,created_at),CONSTRAINT stories_user_fk FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
 await db.query("CREATE TABLE IF NOT EXISTS user_follows(follower_id BIGINT UNSIGNED NOT NULL,following_id BIGINT UNSIGNED NOT NULL,created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY(follower_id,following_id),INDEX user_follows_target_idx(following_id,follower_id),CONSTRAINT user_follows_follower_fk FOREIGN KEY(follower_id) REFERENCES users(id) ON DELETE CASCADE,CONSTRAINT user_follows_following_fk FOREIGN KEY(following_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
 const ids=[];
 for(const [name,phone,email,username,caption] of demo){
  await db.execute("INSERT INTO users(full_name,phone,email,phone_verified,email_verified) VALUES(?,?,?,TRUE,TRUE) ON DUPLICATE KEY UPDATE full_name=VALUES(full_name),phone_verified=TRUE,email_verified=TRUE",[name,phone,email]);
  const [[u]]=await db.execute("SELECT id FROM users WHERE email=?",[email]); ids.push(Number(u.id));
  await db.execute("INSERT INTO user_profiles(user_id,about,username) VALUES(?,?,?) ON DUPLICATE KEY UPDATE about=VALUES(about),username=VALUES(username)",[u.id,'MTAA demo account for exploring public statuses and social features.',username]);
  await db.execute("DELETE FROM stories WHERE user_id=? AND caption=?",[u.id,caption]);
  await db.execute("INSERT INTO stories(user_id,media_url,media_type,caption,privacy,expires_at) VALUES(?,NULL,'text',?,'public',DATE_ADD(NOW(),INTERVAL 24 HOUR))",[u.id,caption]);
 }
 const marks=ids.map(()=>'?').join(',');
 await db.execute("DELETE FROM user_follows WHERE follower_id IN ("+marks+") OR following_id IN ("+marks+")",[...ids,...ids]);
 const edges=[[0,1],[0,2],[1,2],[1,3],[2,0],[2,3],[2,4],[3,0],[3,4],[4,0],[4,1]];
 for(const [a,b] of edges) await db.execute("INSERT IGNORE INTO user_follows(follower_id,following_id) VALUES(?,?)",[ids[a],ids[b]]);
 const [summary]=await db.execute("SELECT u.id,u.full_name,p.username,(SELECT COUNT(*) FROM stories s WHERE s.user_id=u.id AND s.expires_at>NOW() AND s.privacy='public') AS public_statuses,(SELECT COUNT(*) FROM user_follows f WHERE f.following_id=u.id) AS followers,(SELECT COUNT(*) FROM user_follows f WHERE f.follower_id=u.id) AS following FROM users u JOIN user_profiles p ON p.user_id=u.id WHERE u.id IN ("+marks+") ORDER BY u.id",ids);
 console.log(JSON.stringify({created:summary.length,accounts:summary.map(x=>({name:x.full_name,username:x.username,publicStatuses:Number(x.public_statuses),followers:Number(x.followers),following:Number(x.following)}))},null,2));
 await db.end();
})().catch(e=>{console.error(e.message);process.exit(1)});
