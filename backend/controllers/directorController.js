import Director from "../models/directorModel.js";
import College from "../models/collegeModel.js";
import Teacher from "../models/teacherModel.js";
import Student from "../models/studentModel.js";
import User from "../models/userModel.js";
import { checkRoleLink, attachRole, actingRole } from "../utils/userRoles.js";
import SecurityAlert from "../models/securityAlertModel.js";

function requireUser(req, res) {
  const userId = req.authUser?.userId || req.body.userId || req.query.userId;
  if (!userId) {
    res.status(400).json({ message: "userId is required" });
    return null;
  }
  return userId;
}

async function loadActingUser(userId, res) {
  const user = await User.findById(userId);
  if (!user) {
    res.status(404).json({ message: "Acting user not found" });
    return null;
  }
  return user;
}

async function notifyMasters({ actingUser, message }) {
  const masters = await User.find({ $or: [{ role: "master" }, { roles: "master" }] }).select("_id");
  const notifiedRoles = masters.map((m) => m._id.toString());

  await SecurityAlert.create({
    role: actingUser.role,
    userId: actingUser._id,
    name: actingUser.name,
    message,
    notifiedRoles,
  });
}

function shapeDirector(director) {
  return {
    _id: director._id,
    userId: director.userId?._id,
    name: director.userId?.name,
    email: director.userId?.email,
    phone: director.userId?.phone,
    status: director.userId?.status,
    collegeIds: (director.collegeIds || []).map((c) => (c?._id ? c._id : c)),
    createdAt: director.createdAt,
  };
}

// POST /api/directors
// Body: { name, email, phone, collegeIds?, userId } — collegeIds optional
export const createDirector = async (req, res) => {
  try {
    const { name, email, phone, collegeIds } = req.body;
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    if (!name || !name.trim()) {
      return res.status(400).json({ message: "Director name is required" });
    }
    if (!email || !email.trim()) {
      return res.status(400).json({ message: "Email is required" });
    }
    if (!phone || !phone.trim()) {
      return res.status(400).json({ message: "Phone is required" });
    }

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const normalizedEmail = email.trim().toLowerCase();
    const normalizedPhone = phone.trim();

    const existingUsers = await User.find({
      $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
    });
    let reuseUser = null;
    if (existingUsers.length > 0) {
      const link = checkRoleLink(existingUsers, { role: "director", email: normalizedEmail, phone: normalizedPhone, confirmed: req.body.linkExistingUser === true });
      if (link.status) return res.status(link.status).json(link.body);
      reuseUser = link.user;
    }

    const cleanCollegeIds = Array.isArray(collegeIds) ? collegeIds.filter(Boolean) : [];

    // Guard: none of the requested colleges may already belong to another director
    if (cleanCollegeIds.length > 0) {
      const clashing = await Director.find({ collegeIds: { $in: cleanCollegeIds } }).populate("userId", "name");
      if (clashing.length > 0) {
        const names = clashing.map((d) => d.userId?.name || "another director").join(", ");
        return res.status(409).json({ message: `One or more selected colleges are already managed by: ${names}` });
      }
    }

    const newDirectorUser = reuseUser
      ? await attachRole(reuseUser, "director")
      : await User.create({
          name: name.trim(),
          email: normalizedEmail,
          phone: normalizedPhone,
          password: null,
          role: "director",
        });

    const director = await Director.create({ userId: newDirectorUser._id, collegeIds: cleanCollegeIds });

    if (cleanCollegeIds.length > 0) {
      await College.updateMany({ _id: { $in: cleanCollegeIds } }, { $set: { directorId: director._id } });
    }

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} created director ${newDirectorUser.name}${
        cleanCollegeIds.length > 0 ? ` and assigned ${cleanCollegeIds.length} college(s)` : ""
      }.`,
    });

    const populated = await Director.findById(director._id).populate("userId", "name email phone role status");
    return res.status(201).json(shapeDirector(populated));
  } catch (error) {
    console.error("CREATE DIRECTOR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/directors
export const getDirectors = async (req, res) => {
  try {
    const directors = await Director.find().sort({ createdAt: -1 }).populate("userId", "name email phone role status");
    return res.status(200).json(directors.map(shapeDirector));
  } catch (error) {
    console.error("GET DIRECTORS ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/directors/:directorId
export const getDirectorById = async (req, res) => {
  try {
    const director = await Director.findById(req.params.directorId).populate("userId", "name email phone role status");
    if (!director) return res.status(404).json({ message: "Director not found" });
    return res.status(200).json(shapeDirector(director));
  } catch (error) {
    console.error("GET DIRECTOR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// PATCH /api/directors/:directorId
// Body: { name, email, phone, collegeIds, userId }
export const updateDirector = async (req, res) => {
  try {
    const { name, email, phone, collegeIds } = req.body;
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const director = await Director.findById(req.params.directorId);
    if (!director) return res.status(404).json({ message: "Director not found" });

    const user = await User.findById(director.userId);
    if (!user) return res.status(404).json({ message: "Linked user account not found" });

    if (email || phone) {
      const normalizedEmail = email ? email.trim().toLowerCase() : user.email;
      const normalizedPhone = phone ? phone.trim() : user.phone;
      const clash = await User.findOne({
        _id: { $ne: user._id },
        $or: [{ email: normalizedEmail }, { phone: normalizedPhone }],
      });
      if (clash) {
        return res.status(409).json({ message: "A user with that email or phone number already exists" });
      }
      user.email = normalizedEmail;
      user.phone = normalizedPhone;
    }
    if (name && name.trim()) user.name = name.trim();
    await user.save();

    const cleanCollegeIds = Array.isArray(collegeIds) ? collegeIds.filter(Boolean) : director.collegeIds;

    if (Array.isArray(collegeIds)) {
      const clashing = await Director.find({
        _id: { $ne: director._id },
        collegeIds: { $in: cleanCollegeIds },
      }).populate("userId", "name");
      if (clashing.length > 0) {
        const names = clashing.map((d) => d.userId?.name || "another director").join(", ");
        return res.status(409).json({ message: `One or more selected colleges are already managed by: ${names}` });
      }

      const previousIds = (director.collegeIds || []).map((id) => id.toString());
      const nextIds = cleanCollegeIds.map((id) => id.toString());
      const removed = previousIds.filter((id) => !nextIds.includes(id));
      const added = nextIds.filter((id) => !previousIds.includes(id));

      if (removed.length > 0) {
        await College.updateMany({ _id: { $in: removed } }, { $unset: { directorId: "" } });
      }
      if (added.length > 0) {
        await College.updateMany({ _id: { $in: added } }, { $set: { directorId: director._id } });
      }

      director.collegeIds = cleanCollegeIds;
    }

    await director.save();

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} updated director ${user.name}.`,
    });

    const populated = await Director.findById(director._id).populate("userId", "name email phone role status");
    return res.status(200).json(shapeDirector(populated));
  } catch (error) {
    console.error("UPDATE DIRECTOR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// DELETE /api/directors/:directorId
// Body: { userId }
export const deleteDirector = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;
    const actingUser = await loadActingUser(actingUserId, res);
    if (!actingUser) return;

    const director = await Director.findById(req.params.directorId).populate("userId", "name");
    if (!director) return res.status(404).json({ message: "Director not found" });

    const directorName = director.userId?.name || "Unknown";

    if (director.collegeIds?.length > 0) {
      await College.updateMany({ _id: { $in: director.collegeIds } }, { $unset: { directorId: "" } });
    }

    if (director.userId) {
      await User.findByIdAndDelete(director.userId._id || director.userId);
    }
    await Director.findByIdAndDelete(req.params.directorId);

    await notifyMasters({
      actingUser,
      message: `${actingUser.name} deleted director ${directorName}.`,
    });

    return res.status(200).json({ message: "Director deleted" });
  } catch (error) {
    console.error("DELETE DIRECTOR ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};


// GET /api/directors/me/summary
// Returns the acting director's assigned colleges with real student/staff/department counts.
export const getMyDirectorSummary = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const director = await Director.findOne({ userId: actingUserId }).populate("collegeIds");
    if (!director) return res.status(404).json({ message: "Director profile not found" });

    if (!director.collegeIds || director.collegeIds.length === 0) {
      return res.status(200).json({ assigned: false, colleges: [] });
    }

    const collegeIds = director.collegeIds.map((c) => c._id);

    const [studentCount, teacherCount] = await Promise.all([
      Student.countDocuments({ collegeId: { $in: collegeIds } }),
      Teacher.countDocuments({ collegeId: { $in: collegeIds } }),
    ]);

    // Build a department roll-up (name, head, student count, staff count)
    // across every branch/department of every assigned college.
    const departmentRows = [];
    for (const college of director.collegeIds) {
      for (const branch of college.branches || []) {
        for (const dept of branch.departments || []) {
          const [deptStudents, deptTeachers] = await Promise.all([
            Student.countDocuments({ collegeId: college._id, branchId: branch._id, departmentId: dept._id }),
            Teacher.countDocuments({ collegeId: college._id, branchId: branch._id, departmentIds: dept._id }),
          ]);
          const hod = await Teacher.findOne({ collegeId: college._id, branchId: branch._id, departmentIds: dept._id, isHOD: true }).populate("userId", "name");
          departmentRows.push({
            name: dept.name,
            head: hod?.userId?.name || "—",
            students: deptStudents,
            staff: deptTeachers,
          });
        }
      }
    }

    return res.status(200).json({
      assigned: true,
      collegeNames: director.collegeIds.map((c) => c.name),
      totalStudents: studentCount,
      totalStaff: teacherCount,
      departments: departmentRows,
    });
  } catch (error) {
    console.error("GET MY DIRECTOR SUMMARY ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};

// GET /api/directors/me/colleges
// Returns the acting director's assigned colleges with real per-college
// branch/student/staff counts, for the Director Colleges page.
export const getMyColleges = async (req, res) => {
  try {
    const actingUserId = requireUser(req, res);
    if (!actingUserId) return;

    const director = await Director.findOne({ userId: actingUserId }).populate("collegeIds");
    if (!director) return res.status(404).json({ message: "Director profile not found" });

    if (!director.collegeIds || director.collegeIds.length === 0) {
      return res.status(200).json({ assigned: false, colleges: [] });
    }

    const collegeIds = director.collegeIds.map((c) => c._id);
    const studentCounts = await Student.aggregate([
      { $match: { collegeId: { $in: collegeIds } } },
      { $group: { _id: "$collegeId", count: { $sum: 1 } } },
    ]);
    const studentCountMap = new Map(studentCounts.map((s) => [s._id.toString(), s.count]));

    const shaped = director.collegeIds.map((c) => {
      const staffCount = (c.branches || []).reduce((sum, b) => sum + (b.teacherIds?.length || 0), 0);
      const studentCount = studentCountMap.get(c._id.toString()) || 0;
      return {
        _id: c._id,
        name: c.name,
        type: c.type,
        status: c.status,
        branchCount: (c.branches || []).length,
        studentCount,
        staffCount,
        createdAt: c.createdAt,
      };
    });

    return res.status(200).json({ assigned: true, colleges: shaped });
  } catch (error) {
    console.error("GET MY COLLEGES ERROR:", error);
    return res.status(500).json({ message: "Something went wrong", error: error.message });
  }
};