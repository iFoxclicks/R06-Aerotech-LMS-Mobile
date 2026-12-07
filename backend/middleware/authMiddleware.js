import { verifyToken } from "../utils/jwtUtils.js";

// Attaches req.authUser = { userId, role } if the token is valid.
// Rejects with 401 if missing/invalid — use on any route that needs a logged-in user.
export function requireAuth(req, res, next) {
  const header = req.headers.authorization || "";
  let token = header.startsWith("Bearer ") ? header.slice(7) : null;

  if (!token && req.query.token) {
    token = req.query.token;
  }

  if (!token) {
    return res.status(401).json({ message: "Not authenticated" });
  }

  try {
    const decoded = verifyToken(token);
    req.authUser = { userId: decoded.userId, role: decoded.role, mfa: Boolean(decoded.mfa) };
    next();
  } catch (err) {
    return res.status(401).json({ message: "Invalid or expired session" });
  }
}

// Optional: restrict to specific roles, e.g. requireRole("master", "director")
export function requireRole(...roles) {
  return (req, res, next) => {
    if (!req.authUser || !roles.includes(req.authUser.role)) {
      return res.status(403).json({ message: "Not authorized for this action" });
    }
    next();
  };
}