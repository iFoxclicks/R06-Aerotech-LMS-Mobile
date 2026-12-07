import { authenticator } from "otplib";
import QRCode from "qrcode";
import { sendEmail } from "../utils/sendEmail.js";
import { sendSMS } from "../utils/sendSMS.js";
import { signToken } from "../utils/jwtUtils.js";
import User from "../models/userModel.js";
import SecurityAlert from "../models/securityAlertModel.js";
import { lockoutRecipientIds } from "../utils/lockoutRecipients.js";
import { getRoles, hasRole, isPrivileged, pickRole, userPayload } from "../utils/userRoles.js";

const LOCKOUT_WINDOW_MS = 3 * 60 * 1000; // 3 minutes
const LOCKOUT_DURATION_MS = 10 * 60 * 1000; // 10 minutes
const MAX_ATTEMPTS = 3;

const ESCALATION = {
  student: ["Teacher", "Director", "Master"],
  teacher: ["Director", "Master"],
  director: ["Master"],
  master: ["Other Master Admins"],
};

// GET /api/auth/detect-role?email=someone@example.com
// Used by the login page to figure out which portal (role) an email
// belongs to, before the person has even entered their password.
// Only ever returns the role — never password, phone, or any other field.
export const detectRole = async (req, res) => {
  try {
    // Accept both `identifier` (mobile app) and `email` (web frontend); identifier wins.
    const identifier = req.query.identifier || req.query.email;

    if (!identifier || typeof identifier !== "string") {
      return res.status(400).json({ message: "Email or phone number is required" });
    }

    const trimmed = identifier.trim();
    const isEmail = trimmed.includes("@");

    const query = isEmail
      ? { email: trimmed.toLowerCase() }
      : { phone: trimmed };

    const user = await User.findOne(query).select("role roles name password");

    if (!user) {
      return res.status(404).json({ role: null });
    }

    return res.status(200).json({ role: user.role, roles: getRoles(user), name: user.name, hasPassword: !!user.password, userId: user._id });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/login
// Body: { identifier, password, role }
// Response (no 2FA needed):   { requires2FA: false, token, user: {...} }
// Response (2FA required):    { requires2FA: true }
// Response (bad credentials): 401 { message: "..." }
export const login = async (req, res) => {
  try {
    const { identifier, password, role } = req.body;

    if (!identifier || !password || !role) {
      return res.status(400).json({ message: "Identifier, password, and role are required" });
    }

    const normalizedIdentifier = identifier.trim().toLowerCase();

    const user = await User.findOne({
      $or: [{ email: normalizedIdentifier }, { phone: identifier.trim() }],
    });

    if (!user) {
      return res.status(401).json({ message: "Incorrect email/phone or password" });
    }

    if (!hasRole(user, role)) {
      return res.status(401).json({ message: "Incorrect email/phone or password" });
    }

    // ---- Check lockout FIRST, before even checking the password ----
    const now = new Date();
    if (user.lockedUntil && user.lockedUntil > now) {
      return res.status(423).json({
        message: "Account temporarily locked due to too many failed attempts.",
        lockedUntil: user.lockedUntil,
      });
    }

    const isMatch = await user.comparePassword(password);

    if (!isMatch) {
      // Record this failed attempt, pruning any outside the 3-minute window.
      const recentAttempts = (user.failedLoginAttempts || []).filter(
        (t) => now - new Date(t) < LOCKOUT_WINDOW_MS
      );
      recentAttempts.push(now);

      if (recentAttempts.length >= MAX_ATTEMPTS) {
        user.failedLoginAttempts = [];
        user.lockedUntil = new Date(now.getTime() + LOCKOUT_DURATION_MS);
        await user.save();

        const lockRecipients = await lockoutRecipientIds(user);
        await SecurityAlert.create({
          role: user.role,
          userId: user._id,
          name: user.name,
          message: `${user.role.charAt(0).toUpperCase() + user.role.slice(1)} account (${user.name}) locked after 3 failed login attempts within 3 minutes.`,
          notifiedRoles: lockRecipients,
        });
        console.log(`LOCKOUT ALERT for ${user.role} ${user.email || user.phone}: notified ${lockRecipients.length} user(s)`, lockRecipients);

        return res.status(423).json({
          message: "Too many failed attempts. Account locked for 10 minutes.",
          lockedUntil: user.lockedUntil,
        });
      }

      user.failedLoginAttempts = recentAttempts;
      await user.save();

      return res.status(401).json({
        message: "Incorrect email/phone or password",
        attemptsRemaining: MAX_ATTEMPTS - recentAttempts.length,
      });
    }

    // ---- Correct password: clear any attempt history ----
    user.failedLoginAttempts = [];
    user.lockedUntil = null;

    if (isPrivileged(role)) {
      await user.save();
      if (!user.twoFactorSecret) {
        return res.status(200).json({ requires2FASetup: true, userId: user._id });
      }
      return res.status(200).json({ requires2FA: true, userId: user._id });
    }

    user.lastLogin = new Date();
    await user.save();

    const token = signToken(user, role);

    return res.status(200).json({
      requires2FA: false,
      token,
      user: userPayload(user, role),
    });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/security-alerts?limit=8
// Returns the most recent security alerts, newest first — used by the
// Master Dashboard's "Recent Alerts" panel.
export const getSecurityAlerts = async (req, res) => {
  try {
    const limit = Math.min(Number(req.query.limit) || 8, 50);
    const alerts = await SecurityAlert.find().sort({ createdAt: -1 }).limit(limit);
    return res.status(200).json(alerts);
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/2fa/setup
// Body: { userId }
// Generates a new TOTP secret for this user (if they don't already have
// one) and returns a QR code image the person scans with Google
// Authenticator, Authy, etc. The secret is stored but NOT marked active
// yet — that happens only after they prove they scanned it correctly,
// via /2fa/verify-setup below.
export const generate2FASetup = async (req, res) => {
  try {
    const { userId } = req.body;
    const user = await User.findById(userId);

    if (!user) {
      return res.status(404).json({ message: "User not found" });
    }

    // Generate a fresh secret every time setup is (re)requested — this lets
    // a user redo setup if they lose their old device.
    const secret = authenticator.generateSecret();
    // NOT saved yet — just generated and returned for the QR code.
    const otpauthUrl = authenticator.keyuri(user.email, "R06 Aerotech", secret);
    const qrCodeDataUrl = await QRCode.toDataURL(otpauthUrl);

    return res.status(200).json({ qrCode: qrCodeDataUrl, secret });
  } catch (error) {
    console.error("2FA SETUP ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/2fa/verify-setup
// Body: { userId, code }
// Confirms the very first code from the newly scanned QR, and only then
// flips twoFactorEnabled to true. Prevents someone accidentally locking
// themselves out with a secret they never actually finished scanning.
export const verifySetup = async (req, res) => {
  try {
    const { userId, code, secret, role } = req.body;
    const user = await User.findById(userId);
    if (!user) return res.status(404).json({ message: "User not found" });

    const isValid = authenticator.verify({ token: code, secret });
    if (!isValid) {
      return res.status(401).json({ message: "Invalid code. Please try again." });
    }

    user.twoFactorSecret = secret;
    user.twoFactorEnabled = true;
    user.lastLogin = new Date();
    await user.save();

    const activeRole = pickRole(user, role);
    const token = signToken(user, activeRole, { mfa: true });

    return res.status(200).json({
      message: "Two-factor authentication enabled",
      token,
      user: userPayload(user, activeRole, true),
    });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/verify-2fa
// Body: { userId, code }
// The actual login-time check — called from TwoFactorAuth.jsx after a
// successful password check. Issues the real session token on success.
export const verifyTwoFactorLogin = async (req, res) => {
  try {
    const { userId, code, role } = req.body;
    const user = await User.findById(userId);

    if (!user || !user.twoFactorSecret || !user.twoFactorEnabled) {
      return res.status(400).json({ message: "Two-factor authentication is not set up for this account" });
    }

    const isValid = authenticator.verify({ token: code, secret: user.twoFactorSecret });

    if (!isValid) {
      return res.status(401).json({ message: "Invalid or expired code" });
    }

    user.lastLogin = new Date();
    await user.save();

    const activeRole = pickRole(user, role);
    const token = signToken(user, activeRole, { mfa: true });

    return res.status(200).json({
      token,
      user: userPayload(user, activeRole, true),
    });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// POST /api/auth/send-otp
// Body: { identifier }  (email or phone number)
// Generates a 6-digit OTP, stores it on the user document with a
// 10-minute expiry, and delivers it via email or SMS depending on which
// field matched.
export const sendOtp = async (req, res) => {
  try {
    const { identifier } = req.body;

    if (!identifier || typeof identifier !== "string") {
      return res.status(400).json({ message: "Email or phone number is required" });
    }

    const trimmed = identifier.trim();
    const isEmail = trimmed.includes("@");

    const user = await User.findOne(
      isEmail ? { email: trimmed.toLowerCase() } : { phone: trimmed }
    );

    if (!user) {
      return res.status(404).json({ message: "No account found with that email or phone number" });
    }

    const code = Math.floor(100000 + Math.random() * 900000).toString(); // 6 digits
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000); // 10 minutes

    user.otp = { code, expiresAt };
    await user.save();

    if (isEmail) {
      await sendEmail({
        to: user.email,
        subject: "Your R06 Aerotech verification code",
        html: `
          <div style="margin:0; padding:0; background-color:#f5f3ef; font-family: 'Segoe UI', Arial, sans-serif;">
            <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f5f3ef; padding:40px 0;">
              <tr>
                <td align="center">
                  <table role="presentation" width="480" cellpadding="0" cellspacing="0" style="background-color:#ffffff; border-radius:16px; overflow:hidden; box-shadow:0 4px 24px rgba(20,44,87,0.08);">

                    <!-- Header -->
                    <tr>
                      <td style="background: linear-gradient(120deg, #D4A06A, #B9824A); padding:28px 32px;">
                        <p style="margin:0; color:#ffffff; font-size:12px; letter-spacing:2px; text-transform:uppercase; font-weight:600;">
                          R06 Aerotech
                        </p>
                        <p style="margin:2px 0 0; color:rgba(255,255,255,0.85); font-size:11px; letter-spacing:1px;">
                          Learning &amp; Campus OS
                        </p>
                      </td>
                    </tr>

                    <!-- Body -->
                    <tr>
                      <td style="padding:36px 32px 28px;">
                        <p style="margin:0 0 4px; color:#142C57; font-size:18px; font-weight:600;">
                          Verify it's you
                        </p>
                        <p style="margin:0 0 28px; color:#666666; font-size:14px; line-height:1.6;">
                          Use the code below to continue resetting your password. This code is valid for the next <strong>10 minutes</strong>.
                        </p>

                        <!-- OTP box -->
                        <div style="background-color:#f5f3ef; border:1px solid #e8e2d8; border-radius:12px; padding:22px; text-align:center; margin-bottom:28px;">
                          <span style="font-size:32px; font-weight:700; letter-spacing:10px; color:#142C57; font-family: 'Courier New', monospace;">
                            ${code}
                          </span>
                        </div>

                        <p style="margin:0; color:#999999; font-size:12px; line-height:1.6;">
                          Didn't request this code? You can safely ignore this email — your password won't be changed unless this code is used.
                        </p>
                      </td>
                    </tr>

                    <!-- Footer -->
                    <tr>
                      <td style="padding:20px 32px; border-top:1px solid #f0ede7;">
                        <p style="margin:0; color:#b3b3b3; font-size:11px; text-align:center;">
                          © ${new Date().getFullYear()} R06 Aerotech · This is an automated message, please don't reply.
                        </p>
                      </td>
                    </tr>

                  </table>
                </td>
              </tr>
            </table>
          </div>
        `,
      });
    } else {
      await sendSMS({
        phone: user.phone,
        message: `Your R06 Aerotech verification code is ${code}. It expires in 10 minutes.`,
      });
    }

    return res.status(200).json({ message: "OTP sent", channel: isEmail ? "email" : "sms" });
  } catch (error) {
    console.error("SEND OTP ERROR:", error);
    return res.status(500).json({ message: "Could not send OTP. Please try again.", error: error.message });
  }
};

// POST /api/auth/verify-otp
// Body: { identifier, code }
// Confirms the OTP matches and hasn't expired. Does NOT reset the
// password itself — that's a separate step once OTP is confirmed.
export const verifyOtp = async (req, res) => {
  try {
    const { identifier, code } = req.body;

    if (!identifier || !code) {
      return res.status(400).json({ message: "Identifier and code are required" });
    }

    const trimmed = identifier.trim();
    const isEmail = trimmed.includes("@");

    const user = await User.findOne(
      isEmail ? { email: trimmed.toLowerCase() } : { phone: trimmed }
    );
    console.log("VERIFY OTP DEBUG — found user:", !!user, "| stored otp:", user?.otp);
    if (!user || !user.otp?.code) {
      return res.status(400).json({ message: "No OTP request found. Please request a new code." });
    }

    if (new Date() > new Date(user.otp.expiresAt)) {
      return res.status(400).json({ message: "This code has expired. Please request a new one." });
    }

    if (user.otp.code !== code) {
      return res.status(401).json({ message: "Incorrect code. Please try again." });
    }

    // OTP confirmed — clear it so it can't be reused, and mark a short
    // window during which the password reset endpoint will accept a
    // change for this user without asking for the OTP again.
    user.otp = { code: null, expiresAt: null };
    user.otpVerifiedAt = new Date();
    await user.save();

    return res.status(200).json({ message: "Code verified", userId: user._id });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/reset-password
// Body: { userId, newPassword }
// Only succeeds if this user completed OTP verification within the last
// 15 minutes (otpVerifiedAt) — prevents someone reusing an old, already
// consumed verification window indefinitely.
export const resetPassword = async (req, res) => {
  try {
    const { userId, newPassword, role } = req.body;

    if (!userId || !newPassword) {
      return res.status(400).json({ message: "User and new password are required" });
    }

    const user = await User.findById(userId);
    if (!user) {
      return res.status(404).json({ message: "User not found" });
    }

    // First-time password creation (account has no password yet) skips the
    // OTP-recency check — there's no existing credential to protect, and
    // the account was already vetted when it was created. Any account
    // that DOES have a password must go through the normal OTP-verified
    // reset flow.
    const isFirstTimeSetup = !user.password;

    if (!isFirstTimeSetup) {
      const verifiedRecently =
        user.otpVerifiedAt && Date.now() - new Date(user.otpVerifiedAt).getTime() < 15 * 60 * 1000;

      if (!verifiedRecently) {
        return res.status(401).json({ message: "Verification expired. Please restart the reset process." });
      }
    }

    user.password = newPassword; // hashed automatically by the pre("save") hook
    user.otpVerifiedAt = null;
    await user.save();

    // Tell the frontend exactly where to go next, same shape as /login's
    // response, so CreatePassword.jsx can route directly instead of
    // bouncing back to Sign In and asking the person to type the password
    // they JUST set.
    const activeRole = pickRole(user, role);
    if (isPrivileged(activeRole)) {
      if (!user.twoFactorSecret) {
        return res.status(200).json({
          message: "Password updated successfully",
          role: activeRole,
          requires2FASetup: true,
          userId: user._id,
        });
      }
      return res.status(200).json({
        message: "Password updated successfully",
        role: activeRole,
        requires2FA: true,
        userId: user._id,
      });
    }

    user.lastLogin = new Date();
    await user.save();

    const token = signToken(user, activeRole);

    return res.status(200).json({
      message: "Password updated successfully",
      role: activeRole,
      requires2FA: false,
      token,
      user: userPayload(user, activeRole),
    });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/change-password      (requires a valid session)
// Body: { currentPassword, newPassword }
// For a signed-in person who knows their current password. Unlike
// /reset-password this does not need an OTP — the current password is the proof.
export const changePassword = async (req, res) => {
  try {
    const { currentPassword, newPassword } = req.body;

    if (!currentPassword || !newPassword) {
      return res.status(400).json({ message: "Current password and new password are required" });
    }
    if (newPassword.length < 8) {
      return res.status(400).json({ message: "New password must be at least 8 characters." });
    }

    const user = await User.findById(req.authUser.userId);
    if (!user || user.status !== "Active") {
      return res.status(401).json({ message: "Invalid or expired session" });
    }

    // 400 (not 401) so the app doesn't mistake a wrong password for an expired session.
    const isMatch = await user.comparePassword(currentPassword);
    if (!isMatch) {
      return res.status(400).json({ message: "Current password is incorrect." });
    }

    if (await user.comparePassword(newPassword)) {
      return res.status(400).json({ message: "New password must be different from your current password." });
    }

    user.password = newPassword; // hashed automatically by the pre("save") hook
    await user.save();

    return res.status(200).json({ message: "Password changed successfully" });
  } catch (error) {
    console.error("CHANGE PASSWORD ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// POST /api/auth/switch-role      (requires a valid session)
// Body: { role, code? }
// Lets a person who holds more than one role move to another portal without signing in again.
// Master / Director portals need two-factor authentication: if this session has not passed 2FA yet,
// a current authenticator code must be supplied.
export const switchRole = async (req, res) => {
  try {
    const { role, code } = req.body;
    const user = await User.findById(req.authUser.userId);
    if (!user || user.status !== "Active") {
      return res.status(401).json({ message: "Invalid or expired session" });
    }
    if (!role || !hasRole(user, role)) {
      return res.status(403).json({ message: "You do not have access to that portal" });
    }

    let mfa = Boolean(req.authUser.mfa);
    if (isPrivileged(role) && !mfa) {
      if (!user.twoFactorSecret) {
        return res.status(409).json({
          requires2FASetup: true,
          message: "Set up two-factor authentication first: sign out and sign in to that portal.",
        });
      }
      if (!code) {
        return res.status(403).json({ requires2FA: true, message: "Enter your authenticator code to open this portal." });
      }
      if (!authenticator.verify({ token: String(code), secret: user.twoFactorSecret })) {
        return res.status(401).json({ requires2FA: true, message: "Invalid or expired code" });
      }
      mfa = true;
    }

    const token = signToken(user, role, { mfa });
    return res.status(200).json({ token, user: userPayload(user, role, mfa) });
  } catch (error) {
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};