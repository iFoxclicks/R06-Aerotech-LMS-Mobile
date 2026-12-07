import axios from "axios";

// Sends an OTP SMS via Fast2SMS's quick-transactional route.
// Docs: https://www.fast2sms.com/dev-api
// Throws if the API reports failure — callers should catch and respond
// with a 500 rather than silently pretending the SMS went out.
export async function sendSMS({ phone, message }) {
  const response = await axios.post(
    "https://www.fast2sms.com/dev/bulkV2",
    {
      route: "q", // quick/transactional route — good for OTPs
      message,
      language: "english",
      flash: 0,
      numbers: phone,
    },
    {
      headers: {
        authorization: process.env.FAST2SMS_API_KEY,
        "Content-Type": "application/json",
      },
    }
  );

  if (!response.data?.return) {
    throw new Error(response.data?.message?.[0] || "SMS delivery failed");
  }

  return response.data;
}