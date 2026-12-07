// utils/certificateThumbnail.js
import { pdf } from "pdf-to-img";

export async function generateCertificateThumbnailPng(pdfBuffer) {
  const document = await pdf(pdfBuffer, { scale: 1.2 }); // scale controls output resolution, not zoom-to-fit
  const firstPage = await document.getPage(1); // returns a Buffer/PNG of page 1
  return firstPage;
}