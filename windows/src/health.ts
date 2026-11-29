// Machine health (memory/disk) — the Windows-native counterpart of the macOS
// MAC HEALTH section. Rust probes directly with sysinfo (no daemon), so the
// webview just polls `get_resource_health` and caches the last snapshot in
// localStorage for instant paint, same pattern as limits.ts.

import { invoke } from "@tauri-apps/api/core";
import { t } from "./i18n";

export interface MemoryHealth {
  tier: string;
  free_pct: number;
  used_gb: number;
  total_gb: number;
  swap_used_gb: number;
  swap_total_gb: number;
}
export interface DiskHealth {
  tier: string;
  free_gb: number;
  total_gb: number;
  mount: string;
}
export interface CleanupCandidate {
  id: string;
  label: string;
  size_mb: number;
  detail: string;
}
export interface ResourceHealth {
  memory: MemoryHealth;
  disk: DiskHealth;
  top: { mb: number; name: string }[];
  cleanup: CleanupCandidate[];
  ts: number;
}

const CACHE_KEY = "ap_health";
export const POLL_MS = 60_000;

export function cached(): ResourceHealth | null {
  try {
    const v = JSON.parse(localStorage.getItem(CACHE_KEY) || "null");
    return v && v.memory ? v : null;
  } catch { return null; }
}

export async function refresh(): Promise<ResourceHealth | null> {
  let found: ResourceHealth | null = null;
  try { found = await invoke<ResourceHealth>("get_resource_health"); } catch { found = null; }
  if (found) localStorage.setItem(CACHE_KEY, JSON.stringify(found));
  return found;
}

export async function refreshIfStale(maxAgeMs = 30_000): Promise<ResourceHealth | null> {
  const c = cached();
  if (c && Date.now() / 1000 - c.ts < maxAgeMs / 1000) return c;
  return refresh();
}

/// Tier colour, mirrors the macOS tierColor mapping (GREEN/YELLOW/RED/FATAL).
export function tierColor(tier: string): string {
  if (tier === "FATAL" || tier === "RED") return "#e5534b";
  if (tier === "YELLOW") return "#d29922";
  return "#3fb950";
}

function escH(s: string): string {
  return s.replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c] || c));
}

function bar(usedFrac: number, color: string): string {
  const pct = Math.min(100, Math.max(0, usedFrac * 100));
  return `<div class="limit-bar"><div style="width:${pct.toFixed(1)}%;background:${color}"></div></div>`;
}

/// Memory + disk rows in the same visual language as the LIMITS bars.
export function rowsHtml(h: ResourceHealth): string {
  const memUsed = h.memory.total_gb > 0 ? 1 - h.memory.free_pct / 100 : 0;
  const memColor = tierColor(h.memory.tier);
  const swap = h.memory.swap_total_gb > 0
    ? ` · ${t("swap")} ${h.memory.swap_used_gb.toFixed(1)}G` : "";
  const memPct = `${Math.round(100 - h.memory.free_pct)}%`;
  const diskUsed = h.disk.total_gb > 0 ? 1 - h.disk.free_gb / h.disk.total_gb : 0;
  const diskColor = tierColor(h.disk.tier);
  const diskTxt = t("%dG free").replace("%d", h.disk.free_gb.toFixed(0));
  return `<div class="limit-row">
      <div class="limit-head"><span class="lbl">${escH(t("Memory"))}</span>
        <span class="pct" style="color:${memColor}">${memPct}${escH(swap)}</span></div>
      ${bar(memUsed, memColor)}
    </div>
    <div class="limit-row">
      <div class="limit-head"><span class="lbl">${escH(t("Disk"))}</span>
        <span class="pct" style="color:${diskColor}">${escH(diskTxt)}</span></div>
      ${bar(diskUsed, diskColor)}
    </div>`;
}

/// One line per cleanup candidate with a checkbox; empty string when nothing to clean.
export function cleanupHtml(h: ResourceHealth): string {
  if (!h.cleanup.length) return "";
  const rows = h.cleanup.map((c) => {
    const size = c.size_mb >= 1024 ? `${(c.size_mb / 1024).toFixed(1)}G` : `${Math.round(c.size_mb)}M`;
    return `<label class="pop-row health-clean-row">
      <input type="checkbox" class="health-clean-check" data-id="${escH(c.id)}" />
      <span class="pop-label">${escH(t(c.label))}</span>
      <span class="cap">${size}</span>
    </label>`;
  }).join("");
  return `<div class="pop-sec"><span class="pop-sec-label">${escH(t("Cleanup"))}</span>
    <button class="linklike" id="health-clean-go">${escH(t("Free disk"))}</button></div>${rows}`;
}

export async function applyCleanup(ids: string[]): Promise<number> {
  try { return await invoke<number>("apply_resource_cleanup", { ids }); } catch { return 0; }
}
