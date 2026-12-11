// Node-only helpers for the test suite: wrap the in-memory export functions
// with file-system reads/writes, as the desktop shell does through Tauri.
import fs from "node:fs";
import { buildExportPackage, exportTemplateDocxWithReport as exportTemplateDocxBytes } from "../core/mixerExportService";
import type { DocxExportLayoutSummary, ExamExportInfo, MixedVariant } from "../core/types";

export async function exportTemplateDocxWithReport(
  sourceFilePath: string,
  variants: MixedVariant[],
  info: ExamExportInfo,
  outputPath: string
): Promise<DocxExportLayoutSummary> {
  const source = await fs.promises.readFile(sourceFilePath);
  const { docx, summary } = await exportTemplateDocxBytes(source, variants, info);
  await fs.promises.writeFile(outputPath, docx);
  return summary;
}

export async function exportPackageWithReport(opts: {
  variants: MixedVariant[];
  sourceName: string;
  sourceFilePath: string | null;
  info: ExamExportInfo;
  destinationZipPath: string;
}): Promise<{ outputPath: string; summary: DocxExportLayoutSummary }> {
  const sourceBytes =
    opts.sourceFilePath && fs.existsSync(opts.sourceFilePath)
      ? await fs.promises.readFile(opts.sourceFilePath)
      : null;
  const { zip, summary } = await buildExportPackage({
    variants: opts.variants,
    sourceBytes,
    info: opts.info,
  });
  await fs.promises.writeFile(opts.destinationZipPath, zip);
  return { outputPath: opts.destinationZipPath, summary };
}
