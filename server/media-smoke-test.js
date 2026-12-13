require('dotenv').config();
const mysql=require('mysql2/promise'),jwt=require('jsonwebtoken'),fs=require('fs'),path=require('path');
(async()=>{
 const db=await mysql.createConnection({host:process.env.DB_HOST||'127.0.0.1',port:+(process.env.DB_PORT||3306),user:process.env.DB_USER||'root',password:process.env.DB_PASSWORD||'',database:process.env.DB_NAME});
 let ids=[],uploadedPath=null,storyId=null;
 const base='http://127.0.0.1:4000';
 const token=id=>jwt.sign({sub:String(id)},process.env.JWT_SECRET,{expiresIn:'5m',issuer:'mtaa-api',audience:'mtaa-app'});
 const headers=id=>({authorization:'Bearer '+token(id)});
 try{
  for(const [name,phone,email] of [['Media Smoke One','+254700000201','media.one@mtaa.invalid'],['Media Smoke Two','+254700000202','media.two@mtaa.invalid']]){
   let [rows]=await db.execute('SELECT id FROM users WHERE phone=? OR email=?',[phone,email]);
   if(rows.length)ids.push(rows[0].id);else{const [r]=await db.execute('INSERT INTO users(full_name,phone,email,phone_verified,email_verified) VALUES(?,?,?,TRUE,TRUE)',[name,phone,email]);ids.push(r.insertId);}
  }
  for(const [owner,phone] of [[ids[0],'+254700000202'],[ids[1],'+254700000201']]){
   await fetch(base+'/api/contacts/match',{method:'POST',headers:{...headers(owner),'content-type':'application/json'},body:JSON.stringify({phones:[phone]})});
  }
  const form=new FormData();form.append('file',new Blob(['MTAA media upload test'],{type:'text/plain'}),'mtaa-note.txt');
  const up=await fetch(base+'/api/media/upload',{method:'POST',headers:headers(ids[0]),body:form});const upBody=await up.json();uploadedPath=upBody.file?.url;
  const sent=await fetch(base+'/api/messages',{method:'POST',headers:{...headers(ids[0]),'content-type':'application/json'},body:JSON.stringify({recipientId:ids[1],body:'',mediaUrl:uploadedPath,mediaType:upBody.file?.mimeType,fileName:'mtaa-note.txt'})});
  const sentBody=await sent.json();
  const posted=await fetch(base+'/api/stories',{method:'POST',headers:{...headers(ids[0]),'content-type':'application/json'},body:JSON.stringify({mediaUrl:uploadedPath,mediaType:'text',caption:'MTAA status smoke test'})});
  const postedBody=await posted.json();storyId=postedBody.story?.id;
  const feed=await fetch(base+'/api/stories',{headers:headers(ids[1])});const feedBody=await feed.json();
  const view=await fetch(base+'/api/stories/'+storyId+'/view',{method:'POST',headers:{...headers(ids[1]),'content-type':'application/json'},body:'{}'});
  const like=await fetch(base+'/api/stories/'+storyId+'/like',{method:'POST',headers:{...headers(ids[1]),'content-type':'application/json'},body:JSON.stringify({reaction:'❤️'})});
  const ext=await fetch(base+'/api/stories',{method:'POST',headers:{...headers(ids[0]),'content-type':'application/json'},body:JSON.stringify({mediaUrl:'',mediaType:'youtube',externalUrl:'https://youtu.be/dQw4w9WgXcQ',caption:'Shared video'})});
  const ok=up.ok&&sent.ok&&posted.ok&&feed.ok&&view.ok&&like.ok&&ext.ok&&(feedBody.stories||[]).some(x=>Number(x.id)===Number(storyId))&&sentBody.message?.media_url===uploadedPath;
  console.log(JSON.stringify({upload:up.status,mediaMessage:sent.status,storyCreate:posted.status,storyVisibleToContact:feed.status,storyView:view.status,storyLike:like.status,socialLinkStory:ext.status,passed:ok}));
  if(!ok)process.exitCode=1;
 }finally{
  if(storyId)await db.execute('DELETE FROM stories WHERE user_id=?',[ids[0]]);
  if(ids.length)await db.execute('DELETE FROM users WHERE id IN (?,?)',[ids[0],ids[1]]);
  if(uploadedPath){const f=path.join(__dirname,'uploads',path.basename(uploadedPath));if(fs.existsSync(f))fs.unlinkSync(f);}
  await db.end();
 }
})().catch(e=>{console.error(e);process.exit(1);});
