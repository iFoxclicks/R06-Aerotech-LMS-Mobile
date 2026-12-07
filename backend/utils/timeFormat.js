// src/utils/timeFormat.js

// Converts a native <input type="time"> value ("HH:MM", 24hr) into our
// stored 12hr display format, e.g. "08:10" -> "08:10 AM", "13:10" -> "01:10 PM".
// In src/utils/timeFormat.js, update to12Hour:
export function to12Hour(time) {
    if (!time) return "";
    // Already in 12hr format? Pass through unchanged.
    if (/AM|PM/i.test(time)) return time.toUpperCase();
  
    const [h, m] = time.split(":").map(Number);
    const period = h >= 12 ? "PM" : "AM";
    const hour12 = h % 12 === 0 ? 12 : h % 12;
    return `${String(hour12).padStart(2, "0")}:${String(m).padStart(2, "0")} ${period}`;
  }
  
  // Converts a stored 12hr string ("01:10 PM") back into 24hr "HH:MM" —
  // needed to populate <input type="time"> when editing, and internally
  // whenever we need to do time math (sorting, overlap checks).
  export function to24Hour(time12) {
    if (!time12) return "";
    const match = time12.trim().match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/i);
    if (!match) return time12; // already 24hr or malformed — pass through
    let [, h, m, period] = match;
    h = Number(h);
    period = period.toUpperCase();
    if (period === "PM" && h !== 12) h += 12;
    if (period === "AM" && h === 12) h = 0;
    return `${String(h).padStart(2, "0")}:${m}`;
  }
  
  // Converts a stored 12hr string directly to minutes-since-midnight, for
  // sorting and overlap comparisons (used instead of the old timeToMinutes
  // that assumed 24hr input).
  export function time12ToMinutes(time12) {
    const t24 = to24Hour(time12);
    if (!t24) return null;
    const [h, m] = t24.split(":").map(Number);
    return h * 60 + m;
  }