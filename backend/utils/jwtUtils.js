import jwt from "jsonwebtoken";

// activeRole = the portal this session acts as (defaults to the primary role);
// mfa = true once the session has passed two-factor authentication.
export function signToken(user, activeRole, { mfa = false } = {}) {
  return jwt.sign(
    { userId: user._id.toString(), role: activeRole || user.role, ...(mfa ? { mfa: true } : {}) },
    process.env.JWT_SECRET,
    { expiresIn: process.env.JWT_EXPIRES_IN || "7d" }
  );
}

export function verifyToken(token) {
  return jwt.verify(token, process.env.JWT_SECRET); // throws if invalid/expired
}