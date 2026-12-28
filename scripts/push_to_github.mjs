#!/usr/bin/env node
// 通过 GitHub Git Data API 把本地工程目录整体推送到仓库（无需安装 git）
// 用法（PowerShell）：
//   $env:GITHUB_TOKEN = "<fine-grained PAT>"; node scripts/push_to_github.mjs
// 可选环境变量：GITHUB_REPO（默认 wye48064-arch/Kiok）、GITHUB_BRANCH（默认 main）、GITHUB_COMMIT_MESSAGE

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const token = process.env.GITHUB_TOKEN;
const repo = process.env.GITHUB_REPO || 'wye48064-arch/Kiok';
const branch = process.env.GITHUB_BRANCH || 'main';
const message = process.env.GITHUB_COMMIT_MESSAGE || 'feat: Kiok v1.0 本地漫画阅读器（SwiftUI）';
const API = 'https://api.github.com';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(process.argv[2] || path.join(scriptDir, '..'));

const IGNORED_DIRS = new Set(['.git', 'Kiok.xcodeproj', 'build', 'DerivedData', '.swiftpm', 'xcuserdata', 'node_modules']);
const IGNORED_FILES = new Set(['.DS_Store', 'Package.resolved']);

if (!token) {
  console.error('缺少环境变量 GITHUB_TOKEN');
  process.exit(1);
}

async function gh(method, urlPath, body) {
  const res = await fetch(API + urlPath, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'kiok-push-script',
      ...(body ? { 'Content-Type': 'application/json' } : {})
    },
    body: body ? JSON.stringify(body) : undefined
  });
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!res.ok) {
    const err = new Error(`${method} ${urlPath} -> HTTP ${res.status}`);
    err.data = data;
    throw err;
  }
  return data;
}

function collect(dir, relBase = '') {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const rel = relBase ? `${relBase}/${entry.name}` : entry.name;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (IGNORED_DIRS.has(entry.name)) continue;
      out.push(...collect(full, rel));
    } else if (entry.isFile()) {
      if (IGNORED_FILES.has(entry.name) || entry.name.startsWith('.DS_Store')) continue;
      out.push({ rel, full });
    }
  }
  return out;
}

async function mapLimit(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (true) {
      const i = next++;
      if (i >= items.length) return;
      results[i] = await fn(items[i], i);
    }
  });
  await Promise.all(workers);
  return results;
}

// 空仓库（还没有任何 commit）时 Git Data API 会返回 409，此时改用 Contents API 逐个写入
async function pushViaContents(files) {
  console.log('[push] 仓库为空，改用 Contents API 初始化…');
  for (const file of files) {
    const buf = fs.readFileSync(file.full);
    const encodedPath = file.rel.split('/').map(encodeURIComponent).join('/');
    let existingSha = null;
    try {
      const existing = await gh('GET', `/repos/${repo}/contents/${encodedPath}?ref=${encodeURIComponent(branch)}`);
      if (existing && existing.sha) existingSha = existing.sha;
    } catch (e) {
      if (!String(e.message).includes('404')) throw e;
    }
    const body = { message: `${message} · ${file.rel}`, content: buf.toString('base64'), branch };
    if (existingSha) body.sha = existingSha;
    const data = await gh('PUT', `/repos/${repo}/contents/${encodedPath}`, body);
    console.log(`  put ${file.rel} -> ${data.commit?.sha?.slice(0, 10)}`);
  }
  console.log('[push] Contents API 初始化完成');
}

async function main() {
  const files = collect(rootDir).sort((a, b) => a.rel.localeCompare(b.rel));
  console.log(`[push] 目录: ${rootDir}`);
  console.log(`[push] 仓库: ${repo}  分支: ${branch}  文件数: ${files.length}`);

  let blobs;
  try {
    blobs = await mapLimit(files, 4, async (file) => {
      const buf = fs.readFileSync(file.full);
      const data = await gh('POST', `/repos/${repo}/git/blobs`, {
        content: buf.toString('base64'),
        encoding: 'base64'
      });
      console.log(`  blob ${file.rel} (${buf.length} bytes) -> ${data.sha.slice(0, 10)}`);
      return { path: file.rel, mode: '100644', type: 'blob', sha: data.sha };
    });
  } catch (e) {
    if (e.data && (e.data.status === 409 || /empty/i.test(String(e.data.message || '')))) {
      await pushViaContents(files);
      return;
    }
    throw e;
  }

  const tree = await gh('POST', `/repos/${repo}/git/trees`, { tree: blobs });
  console.log(`[push] tree: ${tree.sha}`);

  let parentSha = null;
  try {
    const ref = await gh('GET', `/repos/${repo}/git/ref/heads/${branch}`);
    parentSha = ref.object.sha;
  } catch (e) {
    if (!String(e.message).includes('404')) throw e;
  }

  const commitBody = { message, tree: tree.sha };
  if (parentSha) commitBody.parents = [parentSha];
  const commit = await gh('POST', `/repos/${repo}/git/commits`, commitBody);
  console.log(`[push] commit: ${commit.sha}`);

  if (parentSha) {
    await gh('PATCH', `/repos/${repo}/git/refs/heads/${branch}`, { sha: commit.sha, force: false });
  } else {
    await gh('POST', `/repos/${repo}/git/refs`, { ref: `refs/heads/${branch}`, sha: commit.sha });
  }
  console.log(`[push] 已更新 refs/heads/${branch}`);
}

main().catch((e) => {
  console.error('[push] 失败:', e.message);
  if (e.data) console.error(JSON.stringify(e.data, null, 2));
  process.exit(1);
});