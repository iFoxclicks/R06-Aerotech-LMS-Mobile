import nodemailer from "nodemailer";

// Port 465 (implicit TLS) is frequently blocked outbound by ISPs / office
// networks / antivirus, which shows up as ECONNREFUSED. 587 (STARTTLS) is the
// reliable default. Override with SMTP_HOST / SMTP_PORT in .env if needed.
//
// NOTE: these are read when an email is sent (not when this file loads), so
// values from .env are picked up correctly.
//
// LOCAL TESTING ONLY: some antivirus / proxy software re-signs HTTPS traffic with
// its own certificate, which gives "self-signed certificate in certificate chain".
// Setting EMAIL_ALLOW_SELF_SIGNED=true in backend/.env skips that certificate
// check. Never set it on the live server.
export async function sendEmail({ to, subject, html }) {
  const host = process.env.SMTP_HOST || "smtp.gmail.com";
  const port = Number(process.env.SMTP_PORT) || 587;
  const allowSelfSigned = String(process.env.EMAIL_ALLOW_SELF_SIGNED || "").toLowerCase() === "true";

  const transporter = nodemailer.createTransport({
    host,
    port,
    secure: port === 465,       // true only for 465
    requireTLS: port !== 465,   // upgrade via STARTTLS on 587
    auth: {
      user: process.env.EMAIL_USER,
      pass: process.env.EMAIL_PASS,  // Gmail App Password, not the account password
    },
    ...(allowSelfSigned ? { tls: { rejectUnauthorized: false } } : {}),
    connectionTimeout: 15000,
    greetingTimeout: 15000,
    socketTimeout: 20000,
  });

  try {
    await transporter.sendMail({
      from: `"R06 Aerotech" <${process.env.EMAIL_USER}>`,
      to,
      subject,
      html,
    });
  } catch (err) {
    console.error(`SMTP send failed (${host}:${port}):`, err.code, err.message);
    throw err;
  }
}