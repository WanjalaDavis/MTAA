# MTAA API

Node.js REST API and Socket.IO backend for the MTAA Android app. Uses the MySQL database included with XAMPP.

## Current local setup
- API: http://localhost:4000
- Health check: GET /api/health
- Database: MySQL database mtaa on 127.0.0.1:3306
- Schema: sql/schema.sql

## Run it
1. Start MySQL from XAMPP Control Panel.
2. Copy .env.example to .env and set strong JWT_SECRET and OTP_PEPPER values.
3. Import sql/schema.sql into MySQL (the mtaa database is created by the script).
4. Run npm install, then npm run dev.

## OTP delivery
Configure SMTP and Africa's Talking credentials in .env before production. In development, missing providers print OTPs to the backend terminal; no real SMS/email is sent. Never commit .env.

## API routes
- POST /api/auth/register: {fullName, phone, email}
- POST /api/auth/register/verify: {challengeId, phoneCode, emailCode}
- POST /api/auth/login: {identifier}
- POST /api/auth/login/verify: {challengeId, code}
- GET /api/me (Bearer token)
- GET /api/contacts?q=... (Bearer token)
- GET /api/messages/:userId (Bearer token)
- POST /api/messages: {recipientId, body} (Bearer token)

Socket.IO uses the same JWT authentication and supports message:new and typing events.

The requested same OTP is delivered to both registration contacts and entered in both fields. This is weaker than separate proofs: someone with access to one channel could copy the code into both fields. Separate codes or channel-specific confirmation links are safer for production.
