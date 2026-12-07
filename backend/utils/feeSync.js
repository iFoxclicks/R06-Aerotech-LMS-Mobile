import Student from "../models/studentModel.js";

// Tuition (scope "Year") lands in the FIRST semester of that year (odd sem).
// Semester-scoped items land in both semesters of that year.
function semestersForItem(item, yearNumber) {
  const firstSem = (yearNumber - 1) * 2 + 1;
  return item.scope === "Year" ? [firstSem] : [firstSem, firstSem + 1];
}

// Applies batch.feeStructure to ONE student document (does not save).
// Only covers years up to the student's current year (matches your "unlocked semesters" logic).
// Returns true if anything changed.
export function applyFeeStructureToStudent(student, batch) {
  if (!batch?.feeStructure?.length) return false;
  let changed = false;

  const maxYear = student.currentYearNumber || 1;

  for (const yearBlock of batch.feeStructure) {
    if (yearBlock.yearNumber > maxYear) continue;

    for (const sItem of yearBlock.items) {
      for (const semNum of semestersForItem(sItem, yearBlock.yearNumber)) {
        let sem = student.fees.find((f) => f.semesterNumber === semNum);
        if (!sem) {
          student.fees.push({ semesterNumber: semNum, items: [] });
          sem = student.fees[student.fees.length - 1];
        }

        const existing = sem.items.find(
          (it) => it.fromStructure && String(it.structureItemId) === String(sItem._id)
        );

        if (!existing) {
          sem.items.push({
            feeType: sItem.feeType,
            amount: sItem.amount,
            feeScope: sItem.scope,
            yearNumber: yearBlock.yearNumber,
            fromStructure: true,
            structureItemId: sItem._id,
            receipts: [],
          });
          changed = true;
        } else if (!existing.amountOverridden && existing.amount !== sItem.amount) {
          existing.amount = sItem.amount;
          changed = true;
        }
      }
    }
  }

  if (changed) student.markModified("fees");
  return changed;
}

// Sync every student in a batch (used when the structure is saved)
export async function syncBatchStudentsFees(college, batchId) {
  let batch = null;
  for (const branch of college.branches) {
    for (const dept of branch.departments) {
      const found = dept.batches.id(batchId);
      if (found) batch = found;
    }
  }
  if (!batch) return 0;

  const students = await Student.find({ batchId });
  let updated = 0;
  for (const s of students) {
    if (applyFeeStructureToStudent(s, batch)) {
      await s.save();
      updated += 1;
    }
  }
  return updated;
}