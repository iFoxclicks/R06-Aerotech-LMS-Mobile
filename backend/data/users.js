import bcrypt from "bcryptjs";

const users = [
  {
    name: "Ravi Chandran",
    email: "ravi.chandran@r06aero.com",
    phone: "9000000001",
    password: bcrypt.hashSync("master123", 10),
    role: "master",
  },
  {
    name: "Dr. S. Lakshmi Narayanan",
    email: "director@artscollege.edu",
    phone: "9000000002",
    password: bcrypt.hashSync("director123", 10),
    role: "director",
  },
  {
    name: "Dr. Meera Krishnan",
    email: "meera.k@r06aero.edu",
    phone: "9000000003",
    password: bcrypt.hashSync("teacher123", 10),
    role: "teacher",
  },
  {
    name: "Aravind Suresh",
    email: "aravind.s@student.r06aero.edu",
    phone: "9000000004",
    password: bcrypt.hashSync("student123", 10),
    role: "student",
  },
];

export default users;