module.exports = function registerStoryRoutes(app, { query, io, auth }) {
  const ready = (async () => {
    const columns = await query("SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='stories'");
    const names = new Set(columns.map(x => x.COLUMN_NAME));
    if (!names.has('privacy')) await query("ALTER TABLE stories ADD COLUMN privacy ENUM('contacts','public','selected','contacts_except') NOT NULL DEFAULT 'contacts' AFTER external_url");
    if (!names.has('original_story_id')) await query("ALTER TABLE stories ADD COLUMN original_story_id BIGINT UNSIGNED NULL AFTER privacy");
    await query("CREATE TABLE IF NOT EXISTS story_audience (story_id BIGINT UNSIGNED NOT NULL,user_id BIGINT UNSIGNED NOT NULL,audience_type ENUM('include','exclude') NOT NULL DEFAULT 'include',PRIMARY KEY(story_id,user_id),INDEX story_audience_user_idx(user_id,story_id),CONSTRAINT story_audience_story_fk FOREIGN KEY(story_id) REFERENCES stories(id) ON DELETE CASCADE,CONSTRAINT story_audience_user_fk FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
    await query("CREATE TABLE IF NOT EXISTS story_events (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,story_id BIGINT UNSIGNED NOT NULL,user_id BIGINT UNSIGNED NOT NULL,event_type ENUM('view','watch','complete','skip','like','comment','share','rewatch') NOT NULL,watch_ms INT UNSIGNED NOT NULL DEFAULT 0,created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,INDEX story_events_user_idx(user_id,created_at),INDEX story_events_story_idx(story_id,event_type),CONSTRAINT story_events_story_fk FOREIGN KEY(story_id) REFERENCES stories(id) ON DELETE CASCADE,CONSTRAINT story_events_user_fk FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
    await query("CREATE TABLE IF NOT EXISTS user_follows (follower_id BIGINT UNSIGNED NOT NULL,following_id BIGINT UNSIGNED NOT NULL,created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY(follower_id,following_id),INDEX user_follows_target_idx(following_id,follower_id),CONSTRAINT user_follows_follower_fk FOREIGN KEY(follower_id) REFERENCES users(id) ON DELETE CASCADE,CONSTRAINT user_follows_following_fk FOREIGN KEY(following_id) REFERENCES users(id) ON DELETE CASCADE) ENGINE=InnoDB");
    const indexRows = await query("SELECT INDEX_NAME FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='stories' AND INDEX_NAME='stories_discover_idx'");
    if (!indexRows.length) await query("CREATE INDEX stories_discover_idx ON stories(privacy,expires_at,created_at)");
  })();

  async function canView(storyId, viewerId) {
    const rows = await query(
      "SELECT st.id,st.user_id,st.privacy FROM stories st WHERE st.id=? AND st.expires_at>NOW() AND (st.user_id=? OR st.privacy='public' OR (st.privacy='contacts' AND EXISTS(SELECT 1 FROM user_contacts uc WHERE uc.owner_id=st.user_id AND uc.contact_id=?)) OR (st.privacy='selected' AND EXISTS(SELECT 1 FROM story_audience sa WHERE sa.story_id=st.id AND sa.user_id=? AND sa.audience_type='include')) OR (st.privacy='contacts_except' AND EXISTS(SELECT 1 FROM user_contacts uc WHERE uc.owner_id=st.user_id AND uc.contact_id=?) AND NOT EXISTS(SELECT 1 FROM story_audience sa WHERE sa.story_id=st.id AND sa.user_id=? AND sa.audience_type='exclude')))",
      [storyId, viewerId, viewerId, viewerId, viewerId, viewerId]
    );
    return rows[0] || null;
  }

  async function saveAudience(storyId, ownerId, privacy, audienceIds) {
    if (!['contacts','public','selected','contacts_except'].includes(privacy)) throw Error('Choose a valid status audience.');
    const ids = [...new Set((Array.isArray(audienceIds) ? audienceIds : []).map(Number).filter(x => Number.isSafeInteger(x) && x > 0 && x !== Number(ownerId)))];
    if (ids.length > 500) throw Error('Choose no more than 500 people.');
    if ((privacy === 'selected' || privacy === 'contacts_except') && ids.length === 0) throw Error('Choose at least one person for this privacy setting.');
    if (ids.length) {
      const contacts = await query('SELECT contact_id FROM user_contacts WHERE owner_id=? AND contact_id IN (' + ids.map(() => '?').join(',') + ')', [ownerId, ...ids]);
      if (contacts.length !== ids.length) throw Error('Status audiences can only contain people in your saved MTAA contacts.');
    }
    await query('UPDATE stories SET privacy=? WHERE id=? AND user_id=?', [privacy, storyId, ownerId]);
    if (ids.length) {
      const mode = privacy === 'contacts_except' ? 'exclude' : 'include';
      for (const id of ids) await query('INSERT IGNORE INTO story_audience(story_id,user_id,audience_type) VALUES(?,?,?)', [storyId, id, mode]);
    }
  }

  app.post('/api/users/:id/follow', auth, async(q,s,n) => {
    try {
      await ready;
      const target = Number(q.params.id);
      if (!Number.isSafeInteger(target) || target <= 0 || target === Number(q.user.sub)) return s.status(400).json({error:'Choose a valid account to follow.'});
      const exists = await query('SELECT id FROM users WHERE id=?',[target]);
      if (!exists.length) return s.status(404).json({error:'Account not found.'});
      await query('INSERT IGNORE INTO user_follows(follower_id,following_id) VALUES(?,?)',[q.user.sub,target]);
      const counts = await query('SELECT (SELECT COUNT(*) FROM user_follows WHERE following_id=?) AS followers,(SELECT COUNT(*) FROM user_follows WHERE follower_id=?) AS following',[target,target]);
      s.json({following:true,followers:Number(counts[0].followers),followingCount:Number(counts[0].following)});
    } catch(e) { n(e); }
  });

  app.delete('/api/users/:id/follow', auth, async(q,s,n) => {
    try {
      await ready;
      const target = Number(q.params.id);
      if (!Number.isSafeInteger(target) || target <= 0 || target === Number(q.user.sub)) return s.status(400).json({error:'Choose a valid account to unfollow.'});
      await query('DELETE FROM user_follows WHERE follower_id=? AND following_id=?',[q.user.sub,target]);
      s.json({following:false});
    } catch(e) { n(e); }
  });

  app.get('/api/users/:id/follow-status', auth, async(q,s,n) => {
    try {
      await ready;
      const target = Number(q.params.id);
      const rows = await query('SELECT EXISTS(SELECT 1 FROM user_follows WHERE follower_id=? AND following_id=?) AS following,(SELECT COUNT(*) FROM user_follows WHERE following_id=?) AS followers',( [q.user.sub,target,target] ));
      s.json({following:!!rows[0].following,followers:Number(rows[0].followers)});
    } catch(e) { n(e); }
  });

  app.get('/api/users/:id/social', auth, async(q,s,n) => {
    try {
      await ready;
      const target=Number(q.params.id), viewer=Number(q.user.sub);
      if(!Number.isSafeInteger(target)||target<=0) return s.status(400).json({error:'Invalid account.'});
      const account=await query('SELECT u.id,u.full_name,p.username,p.avatar_url FROM users u LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.id=?',[target]);
      if(!account.length) return s.status(404).json({error:'Account not found.'});
      const counts=await query('SELECT (SELECT COUNT(*) FROM user_follows WHERE following_id=?) AS followers,(SELECT COUNT(*) FROM user_follows WHERE follower_id=?) AS following,EXISTS(SELECT 1 FROM user_follows WHERE follower_id=? AND following_id=?) AS followed',[target,target,viewer,target]);
      const kind=q.query.list==='following'?'following':'followers';
      const limit=Math.min(Math.max(Number(q.query.limit)||30,1),50), offset=Math.max(Number(q.query.offset)||0,0);
      const sql=kind==='followers' ? 'SELECT u.id,u.full_name,p.username,p.avatar_url,EXISTS(SELECT 1 FROM user_follows x WHERE x.follower_id=? AND x.following_id=u.id) AS followed FROM user_follows f JOIN users u ON u.id=f.follower_id LEFT JOIN user_profiles p ON p.user_id=u.id WHERE f.following_id=? ORDER BY f.created_at DESC LIMIT ? OFFSET ?' : 'SELECT u.id,u.full_name,p.username,p.avatar_url,EXISTS(SELECT 1 FROM user_follows x WHERE x.follower_id=? AND x.following_id=u.id) AS followed FROM user_follows f JOIN users u ON u.id=f.following_id LEFT JOIN user_profiles p ON p.user_id=u.id WHERE f.follower_id=? ORDER BY f.created_at DESC LIMIT ? OFFSET ?';
      const people=await query(sql,[viewer,target,limit,offset]);
      const total=kind==='followers'?Number(counts[0].followers):Number(counts[0].following);
      s.json({account:account[0],followers:Number(counts[0].followers),following:Number(counts[0].following),isFollowing:!!counts[0].followed,list:kind,people,hasMore:offset+people.length<total});
    } catch(e) { n(e); }
  });
  app.get('/api/story-audience', auth, async(q,s,n) => {
    try {
      await ready;
      s.json({contacts:await query('SELECT u.id,u.full_name,p.username FROM user_contacts c JOIN users u ON u.id=c.contact_id LEFT JOIN user_profiles p ON p.user_id=u.id WHERE c.owner_id=? ORDER BY u.full_name',[q.user.sub])});
    } catch(e) { n(e); }
  });

  app.post('/api/stories', auth, async (q, s, n) => {
    try {
      await ready;
      const mediaUrl = String(q.body.mediaUrl || ''), mediaType = String(q.body.mediaType || ''), caption = String(q.body.caption || '').trim();
      const external = ['youtube','tiktok'].includes(mediaType);
      const privacy = String(q.body.privacy || 'contacts');
      const audienceIds = Array.isArray(q.body.audienceIds) ? q.body.audienceIds : [];
      if ((!external && mediaType !== 'text' && !/^\/uploads\/[a-f0-9-]+\.[a-z0-9]{1,8}$/i.test(mediaUrl)) || (mediaType === 'text' && mediaUrl) || (external && mediaUrl) || !['image','video','text','youtube','tiktok'].includes(mediaType) || caption.length > 500 || (mediaType === 'text' && !caption)) return s.status(400).json({error:'Invalid status content.'});
      if (!['contacts','public','selected','contacts_except'].includes(privacy)) return s.status(400).json({error:'Invalid status privacy setting.'});
      if (mediaType === 'youtube' || mediaType === 'tiktok') { let u; try { u = new URL(String(q.body.externalUrl || '')); } catch {} if (!u || !['youtube.com','www.youtube.com','youtu.be','www.tiktok.com','tiktok.com','vm.tiktok.com'].includes(u.hostname)) return s.status(400).json({error:'Only valid YouTube or TikTok links are accepted.'}); }
      const result = await query('INSERT INTO stories(user_id,media_url,media_type,caption,external_url,privacy,expires_at) VALUES(?,?,?,?,?,?,DATE_ADD(NOW(),INTERVAL 24 HOUR))',[q.user.sub,mediaUrl,mediaType,caption||null,q.body.externalUrl||null,privacy]);
      await saveAudience(result.insertId, q.user.sub, privacy, audienceIds);
      const story = {id:result.insertId,user_id:Number(q.user.sub),media_url:mediaUrl,media_type:mediaType,caption,external_url:q.body.externalUrl||null,privacy,created_at:new Date(),expires_at:new Date(Date.now()+86400000)};
      io.to('user:'+q.user.sub).emit('story:new', story);
      s.status(201).json({story});
    } catch(e) { if (e.message && (e.message.startsWith('Choose') || e.message.startsWith('Status audiences'))) return s.status(400).json({error:e.message}); n(e); }
  });

  app.get('/api/stories', auth, async (q,s,n) => {
    try {
      await ready;
      const viewer = Number(q.user.sub), feed = q.query.feed === 'discover' ? 'discover' : 'following';
      const limit = Math.min(Math.max(Number(q.query.limit) || 30,1),50), before = Number(q.query.before) || 0;
      const visibility = feed === 'discover'
        ? "st.privacy='public' AND st.user_id<>?"
        : "(st.user_id=? OR (st.privacy='public' AND EXISTS(SELECT 1 FROM user_follows uf WHERE uf.follower_id=? AND uf.following_id=st.user_id)) OR (st.privacy='contacts' AND EXISTS(SELECT 1 FROM user_contacts uc WHERE uc.owner_id=st.user_id AND uc.contact_id=?)) OR (st.privacy='selected' AND EXISTS(SELECT 1 FROM story_audience sa WHERE sa.story_id=st.id AND sa.user_id=? AND sa.audience_type='include')) OR (st.privacy='contacts_except' AND EXISTS(SELECT 1 FROM user_contacts uc WHERE uc.owner_id=st.user_id AND uc.contact_id=?) AND NOT EXISTS(SELECT 1 FROM story_audience sa WHERE sa.story_id=st.id AND sa.user_id=? AND sa.audience_type='exclude')))";
      const score = feed === 'discover'
        ? "(COALESCE((SELECT SUM(CASE WHEN ev.event_type IN ('complete','like','comment','share','rewatch') THEN 3 WHEN ev.event_type='skip' THEN -4 ELSE 0 END) FROM story_events ev JOIN stories sx ON sx.id=ev.story_id WHERE ev.user_id=? AND sx.user_id=st.user_id),0) + (SELECT COUNT(*)*1.5 FROM story_reactions sr WHERE sr.story_id=st.id) + (SELECT COUNT(*)*2 FROM story_comments sc WHERE sc.story_id=st.id) + (SELECT COUNT(*)*2.5 FROM story_views sv WHERE sv.story_id=st.id) + 1) / POW(GREATEST(TIMESTAMPDIFF(HOUR,st.created_at,NOW())+2,2),0.8)"
        : "st.created_at";
      const visibilityArgs = feed === 'discover' ? [viewer] : [viewer,viewer,viewer,viewer,viewer,viewer];
      const params = [viewer,viewer,viewer,...visibilityArgs,before,before,...(feed === 'discover' ? [viewer] : []),limit];
      const stories = await query(
        "SELECT st.id,st.user_id,u.full_name,p.avatar_url,p.username,st.media_url,st.media_type,st.caption,st.external_url,st.privacy,st.original_story_id,st.created_at,st.expires_at,EXISTS(SELECT 1 FROM user_follows uf WHERE uf.follower_id=? AND uf.following_id=st.user_id) AS followed,(SELECT COUNT(*) FROM story_views sv WHERE sv.story_id=st.id) AS views,(SELECT COUNT(*) FROM story_reactions sr WHERE sr.story_id=st.id) AS likes,(SELECT COUNT(*) FROM story_comments sc WHERE sc.story_id=st.id) AS comments,EXISTS(SELECT 1 FROM story_views sv WHERE sv.story_id=st.id AND sv.viewer_id=?) AS viewed,EXISTS(SELECT 1 FROM story_reactions sr WHERE sr.story_id=st.id AND sr.user_id=?) AS liked,orig_u.full_name AS original_creator FROM stories st JOIN users u ON u.id=st.user_id LEFT JOIN user_profiles p ON p.user_id=st.user_id LEFT JOIN stories orig ON orig.id=st.original_story_id LEFT JOIN users orig_u ON orig_u.id=orig.user_id WHERE st.expires_at>NOW() AND " + visibility + " AND (?=0 OR st.id<?) ORDER BY " + score + " DESC,st.id DESC LIMIT ?",
        params
      );
      s.json({stories,feed,nextBefore:stories.length ? stories[stories.length-1].id : null});
    } catch(e) { n(e); }
  });

  app.post('/api/stories/:id/view', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id), story=await canView(id,q.user.sub); if(!story) return s.status(404).json({error:'Status is unavailable or you do not have permission to view it.'});
      if(Number(story.user_id)!==Number(q.user.sub)) { await query('INSERT IGNORE INTO story_views(story_id,viewer_id) VALUES(?,?)',[id,q.user.sub]); await query("INSERT INTO story_events(story_id,user_id,event_type) VALUES(?,?,'view')",[id,q.user.sub]); }
      s.json({viewed:true});
    } catch(e) { n(e); }
  });

  app.post('/api/stories/:id/engagement', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id), story=await canView(id,q.user.sub), type=String(q.body.eventType||''), watchMs=Math.min(Math.max(Number(q.body.watchMs)||0,0),3600000);
      if(!story) return s.status(404).json({error:'Status is unavailable or you do not have permission to view it.'});
      if(!['watch','complete','skip','rewatch'].includes(type)) return s.status(400).json({error:'Invalid engagement event.'});
      await query('INSERT INTO story_events(story_id,user_id,event_type,watch_ms) VALUES(?,?,?,?)',[id,q.user.sub,type,watchMs]); s.json({tracked:true});
    } catch(e) { n(e); }
  });

  app.post('/api/stories/:id/like', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id), story=await canView(id,q.user.sub); if(!story) return s.status(404).json({error:'Status is unavailable or you do not have permission to view it.'});
      const exists=await query('SELECT 1 FROM story_reactions WHERE story_id=? AND user_id=?',[id,q.user.sub]);
      let liked;
      if(exists.length){await query('DELETE FROM story_reactions WHERE story_id=? AND user_id=?',[id,q.user.sub]);liked=false;}
      else {await query('INSERT INTO story_reactions(story_id,user_id,reaction) VALUES(?,?,?)',[id,q.user.sub,String(q.body.reaction||'❤️').slice(0,12)]);liked=true;await query("INSERT INTO story_events(story_id,user_id,event_type) VALUES(?,?,'like')",[id,q.user.sub]);}
      const count=await query('SELECT COUNT(*) AS total FROM story_reactions WHERE story_id=?',[id]);
      io.to('user:'+story.user_id).emit('story:reaction',{storyId:id,from:Number(q.user.sub),liked});
      s.json({liked,likes:Number(count[0].total)});
    } catch(e) { n(e); }
  });

  app.post('/api/stories/:id/reshare', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id), original=await canView(id,q.user.sub); if(!original) return s.status(404).json({error:'Original status is unavailable or you do not have permission to share it.'});
      if(Number(original.user_id)===Number(q.user.sub)) return s.status(400).json({error:'You cannot reshare your own status.'});
      const privacy=String(q.body.privacy||'contacts'), audienceIds=Array.isArray(q.body.audienceIds)?q.body.audienceIds:[];
      if(original.privacy !== 'public') return s.status(403).json({error:'Only public statuses can be reshared. The original owner’s audience settings are protected.'});
      if(!['contacts','public','selected','contacts_except'].includes(privacy)) return s.status(400).json({error:'Choose a valid audience.'});
      const source=(await query('SELECT media_url,media_type,caption,external_url FROM stories WHERE id=?',[id]))[0];
      const result=await query('INSERT INTO stories(user_id,media_url,media_type,caption,external_url,privacy,original_story_id,expires_at) VALUES(?,?,?,?,?,?,?,DATE_ADD(NOW(),INTERVAL 24 HOUR))',[q.user.sub,source.media_url,source.media_type,source.caption,source.external_url,privacy,id]);
      await saveAudience(result.insertId,q.user.sub,privacy,audienceIds);
      await query("INSERT INTO story_events(story_id,user_id,event_type) VALUES(?,?,'share')",[id,q.user.sub]);
      io.to('user:'+q.user.sub).emit('story:new',{id:result.insertId,user_id:Number(q.user.sub),original_story_id:id,privacy});
      s.status(201).json({reshared:true,storyId:result.insertId,originalCreatorId:original.user_id});
    } catch(e) { if (e.message && (e.message.startsWith('Choose') || e.message.startsWith('Status audiences'))) return s.status(400).json({error:e.message}); n(e); }
  });

  app.get('/api/stories/:id/comments', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id); if(!await canView(id,q.user.sub)) return s.status(404).json({error:'Status is unavailable or you do not have permission to view it.'});
      s.json({comments:await query('SELECT c.id,c.story_id,c.user_id,u.full_name,p.username,p.avatar_url,c.body,c.created_at FROM story_comments c JOIN users u ON u.id=c.user_id LEFT JOIN user_profiles p ON p.user_id=c.user_id WHERE c.story_id=? ORDER BY c.created_at ASC LIMIT 500',[id])});
    } catch(e) { n(e); }
  });

  app.post('/api/stories/:id/comments', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id),body=String(q.body.body||'').trim(); if(!Number.isSafeInteger(id)||!body||body.length>1000)return s.status(400).json({error:'Write a comment of up to 1,000 characters.'});
      const story=await canView(id,q.user.sub); if(!story)return s.status(404).json({error:'Status is unavailable or you do not have permission to view it.'});
      const result=await query('INSERT INTO story_comments(story_id,user_id,body) VALUES(?,?,?)',[id,q.user.sub,body]);
      await query("INSERT INTO story_events(story_id,user_id,event_type) VALUES(?,?,'comment')",[id,q.user.sub]);
      const user=(await query('SELECT u.full_name,p.username,p.avatar_url FROM users u LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.id=?',[q.user.sub]))[0];
      const comment={id:result.insertId,story_id:id,user_id:Number(q.user.sub),...user,body,created_at:new Date()};
      io.to('user:'+story.user_id).emit('story:comment',comment); s.status(201).json({comment});
    } catch(e) { n(e); }
  });

  app.delete('/api/stories/:id', auth, async(q,s,n) => {
    try { await ready; const id=Number(q.params.id); const rows=await query('SELECT id FROM stories WHERE id=? AND user_id=?',[id,q.user.sub]); if(!rows.length)return s.status(404).json({error:'Status not found.'}); await query('DELETE FROM stories WHERE id=?',[id]); s.json({deleted:true}); }
    catch(e) { n(e); }
  });
  return ready;
};
