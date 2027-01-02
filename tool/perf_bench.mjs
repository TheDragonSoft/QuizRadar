#!/usr/bin/env node
/**
 * QuizRadar deterministic core benchmark runner (`agent-kit perf run`).
 * Ensures `.dart_tool/package_config.json` exists inside detached git worktrees,
 * then executes `dart run tool/perf_bench.dart --out <path>`.
 */
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const outIdx = process.argv.indexOf("--out");
const outPath = (outIdx !== -1 ? process.argv[outIdx + 1] : null) || process.env.PERF_OUT;
if (!outPath) {
  console.error("Usage: node tool/perf_bench.mjs --out <path> (or set PERF_OUT)");
  process.exit(1);
}

const repoRoot = process.cwd();
const flutterBin = path.join(homedir(), "flutter", "bin");
const env = {
  ...process.env,
  PATH: process.env.PATH?.includes(flutterBin)
    ? process.env.PATH
    : `${flutterBin}${path.delimiter}${process.env.PATH ?? ""}`,
  PERF_OUT: outPath,
};

function runOrThrow(cmd, args) {
  const res = spawnSync(cmd, args, { cwd: repoRoot, env, stdio: "inherit" });
  if (res.error) throw res.error;
  if (res.status !== 0) {
    process.exit(res.status ?? 1);
  }
}

const pkgConfig = path.join(repoRoot, ".dart_tool", "package_config.json");
if (!existsSync(pkgConfig)) {
  const offline = spawnSync("flutter", ["pub", "get", "--offline"], {
    cwd: repoRoot,
    env,
    stdio: "inherit",
  });
  if (offline.status !== 0) {
    runOrThrow("flutter", ["pub", "get"]);
  }
}

runOrThrow("dart", ["run", "tool/perf_bench.dart", "--out", outPath]);
