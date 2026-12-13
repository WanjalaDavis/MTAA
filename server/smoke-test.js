require('dotenv').config();
const mysql=require('mysql2/promise'),jwt=require('jsonwebtoken');
(async()=>{
 const db=await mysql.createConnection({host:process.env.DB_HOST||'127.0.0.1',port:+(process.env.DB_PORT||3306),user:process.env.DB_USER||'root',password:process.env.DB_PASSWORD||'',database:process.env.DB_NAME});
 let ids=[];
 try{
  for(const [name,phone,email] of [['Smoke One','+254700000101','smoke.one@mtaa.invalid'],['Smoke Two','+254700000102','smoke.two@mtaa.invalid']]){
   let [rows]=await db.execute('SELECT id FROM users WHERE phone=? OR email=?',[phone,email]);
   if(rows.length){ids.push(rows[0].id);}else{const [r]=await db.execute('INSERT INTO users(full_name,phone,email,phone_verified,email_verified) VALUES(?,?,?,TRUE,TRUE)',[name,phone,email]);ids.push(r.insertId);}
  }
  const token=id=>jwt.sign({sub:String(id)},process.env.JWT_SECRET,{expiresIn:'5m',issuer:'mtaa-api',audience:'mtaa-app'});
  const base='http://127.0.0.1:4000';
  const match=await fetch(base+'/api/contacts/match',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token(ids[0])},body:JSON.stringify({phones:['+254700000102']})});
  const matched=await match.json();
  const groupRes=await fetch(base+'/api/groups',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token(ids[0])},body:JSON.stringify({name:'Smoke group',memberIds:[ids[1]]})});
  const groupBody=await groupRes.json();
  const groupSend=await fetch(base+'/api/groups/'+groupBody.group?.id+'/messages',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token(ids[0])},body:JSON.stringify({body:'MTAA group smoke test'})});
  const groupHistory=await fetch(base+'/api/groups/'+groupBody.group?.id+'/messages',{headers:{authorization:'Bearer '+token(ids[1])}});
  const groupHistoryBody=await groupHistory.json();
  const groupsList=await fetch(base+'/api/groups',{headers:{authorization:'Bearer '+token(ids[1])}});
  const groupsListBody=await groupsList.json();
  const groupOk=groupRes.ok&&groupSend.ok&&groupHistory.ok&&groupsList.ok&&(groupHistoryBody.messages||[]).some(x=>x.body==='MTAA group smoke test')&&(groupsListBody.groups||[]).some(x=>Number(x.id)===Number(groupBody.group?.id));
  const sent=await fetch(base+'/api/messages',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token(ids[0])},body:JSON.stringify({recipientId:ids[1],body:'MTAA messaging smoke test'})});
  const sentBody=await sent.json();
  const edited=await fetch(base+'/api/messages/'+sentBody.message.id,{method:'PATCH',headers:{'content-type':'application/json',authorization:'Bearer '+token(ids[0])},body:JSON.stringify({body:'Edited MTAA smoke test'})});
  const editedBody=await edited.json();
  const deleteRes=await fetch(base+'/api/messages/'+sentBody.message.id,{method:'DELETE',headers:{authorization:'Bearer '+token(ids[0])}});
  const deletedBody=await deleteRes.json();
  const markRead=await fetch(base+'/api/messages/'+ids[0]+'/read',{method:'POST',headers:{authorization:'Bearer '+token(ids[1])}});
  const readBody=await markRead.json();
  const history=await fetch(base+'/api/messages/'+ids[0],{headers:{authorization:'Bearer '+token(ids[1])}});
  const historyBody=await history.json();
  const senderHistory=await fetch(base+'/api/messages/'+ids[1],{headers:{authorization:'Bearer '+token(ids[0])}});
  const senderBody=await senderHistory.json();
  const stored=(historyBody.messages||[]).find(x=>Number(x.id)===Number(sentBody.message.id));
  const senderStored=(senderBody.messages||[]).find(x=>Number(x.id)===Number(sentBody.message.id));
  const ok=match.ok&&groupOk&&sent.ok&&edited.ok&&deleteRes.ok&&markRead.ok&&history.ok&&senderHistory.ok&&(matched.matches||[]).some(x=>Number(x.id)===Number(ids[1]))&&editedBody.message?.body==='Edited MTAA smoke test'&&!!deletedBody.message?.deleted_at&&stored?.body===''&&!!stored?.deleted_at&&readBody.updated>=1&&!!senderStored?.read_at;
  console.log(JSON.stringify({contactMatching:match.status,groupCreate:groupRes.status,groupSend:groupSend.status,groupHistory:groupHistory.status,groupOk,messageSend:sent.status,messageEdit:edited.status,messageDelete:deleteRes.status,markRead:markRead.status,messageHistory:history.status,readReceipt:!!senderStored?.read_at,roundTrip:ok}));
 }finally{
  if(ids.length){await db.execute('DELETE FROM messages WHERE sender_id IN (?,?) OR recipient_id IN (?,?)',[ids[0],ids[1],ids[0],ids[1]]);await db.execute('DELETE FROM users WHERE id IN (?,?)',[ids[0],ids[1]]);}
  await db.end();
 }
})().catch(e=>{console.error(e.message);process.exit(1);});
