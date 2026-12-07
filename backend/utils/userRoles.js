// Multi-role helpers.
// A person is ONE User document. `role` is their primary/default portal (unchanged, still required);
// `roles` lists any extra portals they may use. Documents without `roles` behave exactly as before.
export const ROLES = ["master", "director", "teacher", "student"];
export const PRIVILEGED_ROLES = ["master", "director"]; // portals that need two-factor authentication

export const getRoles = (user) => {
  const all = [user?.role, ...(user?.roles || [])].filter(Boolean);
  return ROLES.filter((r) => all.includes(r)); // unique, stable order
};
export const hasRole = (user, role) => getRoles(user).includes(role);
export const isPrivileged = (role) => PRIVILEGED_ROLES.includes(role);

// The role a session should act as: the requested one if the person really holds it, else their primary.
export const pickRole = (user, requested) => (requested && hasRole(user, requested) ? requested : user.role);

// Role for authorisation inside controllers: the session's active role (from the JWT) wins
// over the primary role stored on the user.
export const actingRole = (req, user) => req.authUser?.role || user?.role;

// Shape returned to the browser after login / role switch.
export const userPayload = (user, activeRole, mfa = false) => ({
  id: user._id,
  name: user.name,
  email: user.email,
  role: activeRole || user.role,
  roles: getRoles(user),
  mfa,
});

// Grants an extra portal to an existing person. Never touches `role`, password or other fields.
export async function attachRole(user, role) {
  if (!hasRole(user, role)) {
    user.roles = getRoles(user).filter((r) => r !== user.role).concat(role);
    await user.save();
  }
  return user;
}

// Used by the "create teacher / director / student / master" endpoints when the email or phone already
// belongs to someone. Returns { user } when linking is allowed, or { status, body } to send back.
export function checkRoleLink(existingUsers, { role, email, phone, confirmed }) {
  if (existingUsers.length > 1) {
    return { status: 409, body: { code: "CONFLICT", message: "That email and phone number belong to two different accounts" } };
  }
  const u = existingUsers[0];
  if ((email && u.email && u.email !== email) || (phone && u.phone && u.phone !== phone)) {
    return {
      status: 409,
      body: { code: "MISMATCH", message: "A user with that email or phone number already exists, but the other detail does not match that account" },
    };
  }
  if (hasRole(u, role)) {
    return { status: 409, body: { code: "ALREADY_HAS_ROLE", message: `${u.name} already has the ${role} role` } };
  }
  if (!confirmed) {
    return {
      status: 409,
      body: {
        code: "USER_EXISTS",
        message: "A user with that email or phone number already exists",
        prompt: `${u.name} already has an account (${getRoles(u).join(", ")}). Add the ${role} role to the same account? They will keep one login and can switch between portals.`,
        existingUser: { name: u.name, roles: getRoles(u) },
      },
    };
  }
  return { user: u };
}
