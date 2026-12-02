import fs from "node:fs";
import path from "node:path";
import type { ReleaseAsset, UpdateCheckResult } from "./types";

export const GITHUB_OWNER = "dtoffice1921";
export const GITHUB_REPO = "DTMix";
export const GITHUB_RELEASES_URL = `https://github.com/${GITHUB_OWNER}/${GITHUB_REPO}/releases`;
export const GITHUB_LATEST_API_URL = `https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPO}/releases/latest`;

interface ParsedVersion {
  major: number;
  minor: number;
  patch: number;
  prerelease: string;
}

function parseSemVer(raw: string): ParsedVersion | null {
  const cleaned = raw.trim().replace(/^v/i, "");
  const match = cleaned.match(/^(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?/);
  if (!match) return null;
  return {
    major: parseInt(match[1], 10) || 0,
    minor: parseInt(match[2] ?? "0", 10) || 0,
    patch: parseInt(match[3] ?? "0", 10) || 0,
    prerelease: match[4] ?? "",
  };
}

export function normalizeVersionString(raw: string): string {
  const parsed = parseSemVer(raw);
  if (!parsed) return raw.trim().replace(/^v/i, "");
  const base = `${parsed.major}.${parsed.minor}.${parsed.patch}`;
  return parsed.prerelease ? `${base}-${parsed.prerelease}` : base;
}

/**
 * Returns > 0 if `a > b`, < 0 if `a < b`, 0 if equal.
 */
export function compareSemVer(a: string, b: string): number {
  const va = parseSemVer(a);
  const vb = parseSemVer(b);
  if (!va && !vb) return 0;
  if (!va) return -1;
  if (!vb) return 1;

  if (va.major !== vb.major) return va.major - vb.major;
  if (va.minor !== vb.minor) return va.minor - vb.minor;
  if (va.patch !== vb.patch) return va.patch - vb.patch;

  if (va.prerelease === vb.prerelease) return 0;
  if (!va.prerelease) return 1; // Stable > prerelease
  if (!vb.prerelease) return -1;
  return va.prerelease.localeCompare(vb.prerelease);
}

export function isNewerVersion(latest: string, current: string): boolean {
  return compareSemVer(latest, current) > 0;
}

export function selectBestAssetForPlatform(
  assets: ReleaseAsset[],
  opts: {
    platform: NodeJS.Platform;
    arch: string;
    isPortableWin?: boolean;
  }
): ReleaseAsset | null {
  const validAssets = assets.filter((a) => !/\.blockmap$/i.test(a.name));
  if (validAssets.length === 0) return null;

  if (opts.platform === "win32") {
    const exeAssets = validAssets.filter((a) => /\.exe$/i.test(a.name));
    if (exeAssets.length === 0) return null;

    if (opts.isPortableWin) {
      const portable = exeAssets.find((a) => !/(?:setup|installer)/i.test(a.name));
      if (portable) return portable;
    } else {
      const setup = exeAssets.find((a) => /(?:setup|installer)/i.test(a.name));
      if (setup) return setup;
    }
    return exeAssets[0];
  }

  if (opts.platform === "darwin") {
    const macAssets = validAssets.filter((a) => /(?:-mac\.zip|\.dmg)$/i.test(a.name));
    if (macAssets.length === 0) return null;

    const archMatched = macAssets.find((a) =>
      opts.arch === "arm64" ? /arm64/i.test(a.name) : !/arm64/i.test(a.name)
    );
    if (archMatched) return archMatched;
    return macAssets[0];
  }

  return null;
}

export function parseGitHubReleasePayload(
  payload: unknown,
  currentVersion: string,
  platformOpts: {
    platform: NodeJS.Platform;
    arch: string;
    isPortableWin?: boolean;
  }
): UpdateCheckResult {
  if (!payload || typeof payload !== "object") {
    throw new Error("Dữ liệu phiên bản từ GitHub không hợp lệ.");
  }
  const obj = payload as Record<string, unknown>;
  const tagName = typeof obj.tag_name === "string" ? obj.tag_name.trim() : "";
  if (!tagName) {
    throw new Error("Không tìm thấy mã phiên bản (tag_name) trên GitHub Release.");
  }

  const rawAssets = Array.isArray(obj.assets) ? obj.assets : [];
  const assets: ReleaseAsset[] = rawAssets
    .filter((item): item is Record<string, unknown> => Boolean(item && typeof item === "object"))
    .map((item) => ({
      name: typeof item.name === "string" ? item.name : "",
      downloadUrl:
        typeof item.browser_download_url === "string" ? item.browser_download_url : "",
      size: typeof item.size === "number" ? item.size : 0,
    }))
    .filter((a) => a.name.length > 0 && a.downloadUrl.length > 0);

  const latestVersion = normalizeVersionString(tagName);
  const currentNorm = normalizeVersionString(currentVersion);
  const releaseUrl =
    typeof obj.html_url === "string" && obj.html_url.trim().length > 0
      ? obj.html_url
      : GITHUB_RELEASES_URL;
  const releaseNotes = typeof obj.body === "string" ? obj.body.trim() : "";
  const publishedAt = typeof obj.published_at === "string" ? obj.published_at : null;

  return {
    currentVersion: currentNorm,
    latestVersion,
    tagName,
    hasUpdate: isNewerVersion(latestVersion, currentNorm),
    releaseUrl,
    releaseNotes,
    publishedAt,
    recommendedAsset: selectBestAssetForPlatform(assets, platformOpts),
    assets,
  };
}

export async function checkForUpdates(opts: {
  currentVersion: string;
  platform?: NodeJS.Platform;
  arch?: string;
  isPortableWin?: boolean;
  timeoutMs?: number;
  fetchImpl?: typeof fetch;
}): Promise<UpdateCheckResult> {
  const fetchFn = opts.fetchImpl ?? globalThis.fetch;
  if (typeof fetchFn !== "function") {
    throw new Error("Môi trường hiện tại không hỗ trợ HTTP fetch.");
  }

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), opts.timeoutMs ?? 12000);

  let response: Response;
  try {
    response = await fetchFn(GITHUB_LATEST_API_URL, {
      headers: {
        "User-Agent": "DTMix-Desktop",
        Accept: "application/vnd.github+json",
      },
      signal: controller.signal,
    });
  } catch (err) {
    if (err instanceof Error && err.name === "AbortError") {
      throw new Error("Hết thời gian kết nối tới GitHub. Vui lòng thử lại.");
    }
    throw new Error("Không thể kết nối tới GitHub. Vui lòng kiểm tra kết nối Internet.");
  } finally {
    clearTimeout(timeout);
  }

  if (response.status === 404) {
    throw new Error("Chưa có bản phát hành nào trên GitHub.");
  }
  if (response.status === 403 || response.status === 429) {
    throw new Error("GitHub API đang tạm giới hạn truy cập, vui lòng thử lại sau ít phút.");
  }
  if (!response.ok) {
    throw new Error(`Máy chủ GitHub trả về lỗi HTTP ${response.status}.`);
  }

  const json = await response.json();
  return parseGitHubReleasePayload(json, opts.currentVersion, {
    platform: opts.platform ?? process.platform,
    arch: opts.arch ?? process.arch,
    isPortableWin: opts.isPortableWin,
  });
}

export async function downloadFileWithProgress(opts: {
  url: string;
  destinationPath: string;
  expectedSize?: number;
  onProgress?: (progress: { receivedBytes: number; totalBytes: number; percent: number }) => void;
  fetchImpl?: typeof fetch;
}): Promise<string> {
  const fetchFn = opts.fetchImpl ?? globalThis.fetch;
  if (typeof fetchFn !== "function") {
    throw new Error("Môi trường hiện tại không hỗ trợ HTTP fetch.");
  }

  const response = await fetchFn(opts.url, {
    headers: {
      "User-Agent": "DTMix-Desktop",
    },
    redirect: "follow",
  });

  if (!response.ok || !response.body) {
    throw new Error(`Không thể tải bản cập nhật (HTTP ${response.status}).`);
  }

  const headerLen = parseInt(response.headers.get("content-length") ?? "0", 10) || 0;
  const totalBytes = headerLen > 0 ? headerLen : opts.expectedSize ?? 0;

  await fs.promises.mkdir(path.dirname(opts.destinationPath), { recursive: true });
  const tempPartPath = `${opts.destinationPath}.part`;
  const writer = fs.createWriteStream(tempPartPath);

  let receivedBytes = 0;
  let lastReportedPercent = -1;

  try {
    const reader = response.body.getReader();
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value && value.byteLength > 0) {
        receivedBytes += value.byteLength;
        if (!writer.write(Buffer.from(value))) {
          await new Promise<void>((resolve) => writer.once("drain", resolve));
        }
        const percent =
          totalBytes > 0 ? Math.min(99, Math.floor((receivedBytes / totalBytes) * 100)) : 0;
        if (percent !== lastReportedPercent && opts.onProgress) {
          lastReportedPercent = percent;
          opts.onProgress({ receivedBytes, totalBytes, percent });
        }
      }
    }

    await new Promise<void>((resolve, reject) => {
      writer.on("error", reject);
      writer.end(() => resolve());
    });

    if (receivedBytes <= 0) {
      throw new Error("Tệp tải về rỗng, vui lòng thử lại.");
    }
    if (opts.expectedSize && opts.expectedSize > 0 && receivedBytes !== opts.expectedSize) {
      throw new Error(
        `Tệp tải về không khớp dung lượng (${receivedBytes}/${opts.expectedSize} bytes).`
      );
    }

    await fs.promises.rename(tempPartPath, opts.destinationPath);
    opts.onProgress?.({ receivedBytes, totalBytes: totalBytes || receivedBytes, percent: 100 });
    return opts.destinationPath;
  } catch (err) {
    writer.destroy();
    await fs.promises.rm(tempPartPath, { force: true }).catch(() => {});
    throw err;
  }
}
