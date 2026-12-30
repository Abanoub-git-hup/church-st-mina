#!/usr/bin/env node
/**
 * Local Media Review Server (Read-Only on F:\)
 * Scans the media drive live on demand (supports rescan while files are still copying),
 * serves review.html, streams media files with Range support, and auto-saves selections
 * to data/media-selection.json inside the project (never modifies F:\).
 */

const http = require('http');
const fs = require('fs');
const path = require('path');
const { URL } = require('url');

const PORT = Number(process.env.REVIEW_PORT || process.argv[3] || 4321);
const MEDIA_ROOT = path.resolve(process.env.MEDIA_ROOT || process.argv[2] || 'F:\\');
const PROJECT_ROOT = path.resolve(__dirname, '..');
const HTML_PATH = path.join(__dirname, 'media-review', 'review.html');
const SELECTION_PATH = path.join(PROJECT_ROOT, 'data', 'media-selection.json');

const SYSTEM_SKIP = new Set([
  'system volume information',
  '$recycle.bin',
  'config.msi',
  'recovery',
  '.spotlight-v100',
  '.trashes',
]);

// Default excluded relative folder prefixes (normalized with forward slashes, lowercase)
const DEFAULT_EXCLUDED_FOLDERS = [
  'كل الصور/بيانات الشعب وصورهم',
  'كل الصور/الانتخابات صور',
  'رحلات ومؤتمرات/مؤتمر الحزب الوطنى',
  'كارنافال delete',
  '2015صور عيد القيامه',
].map((p) => p.replace(/\\/g, '/').toLowerCase());

const EXT_GROUPS = {
  image: new Set(['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.heic', '.heif', '.tif', '.tiff', '.svg', '.nef', '.cr2', '.arw', '.raw']),
  video: new Set(['.mp4', '.mov', '.mkv', '.avi', '.wmv', '.flv', '.webm', '.m4v', '.3gp', '.mpg', '.mpeg', '.mts', '.m2ts', '.ts', '.vob']),
  audio: new Set(['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.opus', '.flac', '.wma', '.amr']),
  doc: new Set(['.pdf', '.doc', '.docx', '.ppt', '.pptx', '.xls', '.xlsx', '.txt', '.rtf', '.epub']),
};

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.bmp': 'image/bmp',
  '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4',
  '.m4v': 'video/mp4',
  '.webm': 'video/webm',
  '.mov': 'video/quicktime',
  '.3gp': 'video/3gpp',
  '.mkv': 'video/x-matroska',
  '.avi': 'video/x-msvideo',
  '.wmv': 'video/x-ms-wmv',
  '.mpg': 'video/mpeg',
  '.mpeg': 'video/mpeg',
  '.mp3': 'audio/mpeg',
  '.wav': 'audio/wav',
  '.m4a': 'audio/mp4',
  '.ogg': 'audio/ogg',
  '.aac': 'audio/aac',
  '.flac': 'audio/flac',
  '.pdf': 'application/pdf',
};

function classifyExt(ext) {
  const e = ext.toLowerCase();
  if (EXT_GROUPS.image.has(e)) return 'image';
  if (EXT_GROUPS.video.has(e)) return 'video';
  if (EXT_GROUPS.audio.has(e)) return 'audio';
  if (EXT_GROUPS.doc.has(e)) return 'doc';
  return 'other';
}

function isExcludedRelPath(relSlash) {
  const lower = relSlash.toLowerCase();
  for (const prefix of DEFAULT_EXCLUDED_FOLDERS) {
    if (lower === prefix || lower.startsWith(prefix + '/')) {
      return true;
    }
  }
  return false;
}

let scanCache = null;

function scanDrive() {
  const startedAt = Date.now();
  const files = [];
  const folderMap = new Map();
  const summary = {
    totalFiles: 0,
    totalBytes: 0,
    activeFiles: 0,
    activeBytes: 0,
    excludedFiles: 0,
    excludedBytes: 0,
    byType: { image: 0, video: 0, audio: 0, doc: 0, other: 0 },
    byTypeActive: { image: 0, video: 0, audio: 0, doc: 0, other: 0 },
  };

  function ensureFolder(folderRel, excluded) {
    if (!folderMap.has(folderRel)) {
      const topFolder = folderRel ? folderRel.split('/')[0] : '(جذر القرص)';
      folderMap.set(folderRel, {
        path: folderRel,
        label: folderRel || '(ملفات مباشرة في جذر القرص)',
        topFolder,
        excluded,
        count: 0,
        bytes: 0,
        image: 0,
        video: 0,
        audio: 0,
        doc: 0,
        other: 0,
      });
    }
    return folderMap.get(folderRel);
  }

  function walk(absDir, relDir) {
    let entries;
    try {
      entries = fs.readdirSync(absDir, { withFileTypes: true });
    } catch {
      return;
    }

    for (const entry of entries) {
      const name = entry.name;
      if (!relDir && SYSTEM_SKIP.has(name.toLowerCase())) continue;

      const absPath = path.join(absDir, name);
      const relPath = relDir ? `${relDir}/${name}` : name;

      if (entry.isDirectory()) {
        walk(absPath, relPath);
      } else if (entry.isFile()) {
        let stat;
        try {
          stat = fs.statSync(absPath);
        } catch {
          continue;
        }
        const ext = path.extname(name).toLowerCase();
        const type = classifyExt(ext);
        const excluded = isExcludedRelPath(relDir || relPath);
        const folderRel = relDir || '';

        const item = {
          relPath,
          name,
          folder: folderRel,
          ext,
          type,
          size: stat.size,
          mtime: stat.mtimeMs,
          excluded,
          browserPlayable:
            type === 'image'
              ? ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.svg'].includes(ext)
              : type === 'video'
                ? ['.mp4', '.webm', '.m4v', '.mov'].includes(ext)
                : type === 'audio'
                  ? ['.mp3', '.wav', '.m4a', '.ogg', '.aac'].includes(ext)
                  : false,
        };

        files.push(item);

        summary.totalFiles++;
        summary.totalBytes += stat.size;
        summary.byType[type]++;
        if (excluded) {
          summary.excludedFiles++;
          summary.excludedBytes += stat.size;
        } else {
          summary.activeFiles++;
          summary.activeBytes += stat.size;
          summary.byTypeActive[type]++;
        }

        const fInfo = ensureFolder(folderRel, excluded);
        fInfo.count++;
        fInfo.bytes += stat.size;
        fInfo[type]++;
      }
    }
  }

  if (fs.existsSync(MEDIA_ROOT)) {
    walk(MEDIA_ROOT, '');
  }

  const folders = Array.from(folderMap.values()).sort((a, b) => {
    if (a.excluded !== b.excluded) return a.excluded ? 1 : -1;
    return a.path.localeCompare(b.path, 'ar');
  });

  scanCache = {
    root: MEDIA_ROOT,
    scannedAt: new Date().toISOString(),
    durationMs: Date.now() - startedAt,
    summary,
    folders,
    files,
  };
  return scanCache;
}

function readSelection() {
  try {
    if (fs.existsSync(SELECTION_PATH)) {
      const raw = fs.readFileSync(SELECTION_PATH, 'utf8').replace(/^\uFEFF/, '');
      return JSON.parse(raw);
    }
  } catch {
    // ignore corrupt file, return empty
  }
  return {
    version: 1,
    mediaRoot: MEDIA_ROOT,
    updatedAt: null,
    items: {},
  };
}

function writeSelection(data) {
  const dir = path.dirname(SELECTION_PATH);
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  const payload = {
    version: 1,
    mediaRoot: MEDIA_ROOT,
    updatedAt: new Date().toISOString(),
    items: data && typeof data.items === 'object' ? data.items : {},
  };
  const tmp = SELECTION_PATH + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(payload, null, 2), 'utf8');
  fs.renameSync(tmp, SELECTION_PATH);
  return payload;
}

function sendJson(res, status, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function safeResolveMedia(relPath) {
  if (!relPath || relPath.includes('\0')) return null;
  const normalized = relPath.replace(/\//g, path.sep);
  const full = path.resolve(MEDIA_ROOT, normalized);
  const rootWithSep = MEDIA_ROOT.endsWith(path.sep) ? MEDIA_ROOT : MEDIA_ROOT + path.sep;
  if (!full.toLowerCase().startsWith(rootWithSep.toLowerCase())) {
    return null;
  }
  return full;
}

function serveMediaFile(req, res, relPath) {
  const full = safeResolveMedia(relPath);
  if (!full) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }
  let stat;
  try {
    stat = fs.statSync(full);
    if (!stat.isFile()) {
      res.writeHead(404);
      res.end('Not found');
      return;
    }
  } catch {
    res.writeHead(404);
    res.end('Not found');
    return;
  }

  const ext = path.extname(full).toLowerCase();
  const contentType = MIME_TYPES[ext] || 'application/octet-stream';
  const range = req.headers.range;

  if (range) {
    const match = /bytes=(\d+)-(\d*)/.exec(range);
    if (match) {
      const start = parseInt(match[1], 10);
      const end = match[2] ? Math.min(parseInt(match[2], 10), stat.size - 1) : stat.size - 1;
      if (start >= stat.size || start > end) {
        res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
        res.end();
        return;
      }
      res.writeHead(206, {
        'Content-Range': `bytes ${start}-${end}/${stat.size}`,
        'Accept-Ranges': 'bytes',
        'Content-Length': end - start + 1,
        'Content-Type': contentType,
        'Cache-Control': 'private, max-age=300',
      });
      const stream = fs.createReadStream(full, { start, end });
      stream.on('error', () => {
        if (!res.headersSent) res.writeHead(500);
        res.end();
      });
      stream.pipe(res);
      return;
    }
  }

  res.writeHead(200, {
    'Content-Length': stat.size,
    'Content-Type': contentType,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'private, max-age=300',
  });
  const stream = fs.createReadStream(full);
  stream.on('error', () => {
    if (!res.headersSent) res.writeHead(500);
    res.end();
  });
  stream.pipe(res);
}

const server = http.createServer((req, res) => {
  const parsed = new URL(req.url, `http://127.0.0.1:${PORT}`);
  const pathname = parsed.pathname;

  if (req.method === 'GET' && (pathname === '/' || pathname === '/review.html')) {
    try {
      const html = fs.readFileSync(HTML_PATH, 'utf8');
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(html);
    } catch (err) {
      res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Failed to load review.html: ' + err.message);
    }
    return;
  }

  if (req.method === 'GET' && pathname === '/api/scan') {
    const fresh = parsed.searchParams.get('fresh') === '1';
    const data = fresh || !scanCache ? scanDrive() : scanCache;
    sendJson(res, 200, {
      root: data.root,
      scannedAt: data.scannedAt,
      durationMs: data.durationMs,
      summary: data.summary,
      folders: data.folders,
    });
    return;
  }

  if (req.method === 'GET' && pathname === '/api/files') {
    const data = scanCache || scanDrive();
    const folder = parsed.searchParams.get('folder'); // null = all, '' = root files, or exact folder relPath
    const prefix = parsed.searchParams.get('prefix'); // optional folder prefix
    const includeExcluded = parsed.searchParams.get('includeExcluded') === '1';
    const type = parsed.searchParams.get('type') || 'all';
    const search = (parsed.searchParams.get('search') || '').trim().toLowerCase();
    const status = parsed.searchParams.get('status') || 'all';
    const target = parsed.searchParams.get('target') || 'all';
    const page = Math.max(1, parseInt(parsed.searchParams.get('page') || '1', 10));
    const limit = Math.min(200, Math.max(12, parseInt(parsed.searchParams.get('limit') || '60', 10)));

    const selection = readSelection();
    const selItems = selection.items || {};

    const filtered = data.files.filter((f) => {
      if (!includeExcluded && f.excluded) return false;
      if (folder !== null && folder !== '__ALL__') {
        if (f.folder !== folder) return false;
      } else if (prefix) {
        if (f.folder !== prefix && !f.folder.startsWith(prefix + '/')) return false;
      }
      if (type !== 'all' && f.type !== type) return false;
      if (search && !f.name.toLowerCase().includes(search) && !f.folder.toLowerCase().includes(search)) return false;

      const s = selItems[f.relPath];
      if (status === 'unassigned' && s) return false;
      if (status === 'assigned' && !s) return false;
      if (status === 'website' && (!s || s.decision !== 'website')) return false;
      if (status === 'archive' && (!s || s.decision !== 'archive')) return false;
      if (status === 'skip' && (!s || s.decision !== 'skip')) return false;
      if (target !== 'all' && (!s || s.target !== target)) return false;

      return true;
    });

    const total = filtered.length;
    const totalPages = Math.max(1, Math.ceil(total / limit));
    const safePage = Math.min(page, totalPages);
    const start = (safePage - 1) * limit;
    const items = filtered.slice(start, start + limit);

    sendJson(res, 200, {
      total,
      page: safePage,
      limit,
      totalPages,
      items,
    });
    return;
  }

  if (req.method === 'GET' && pathname === '/api/media') {
    const relPath = parsed.searchParams.get('path') || '';
    serveMediaFile(req, res, relPath);
    return;
  }

  if (req.method === 'GET' && pathname === '/api/selection') {
    sendJson(res, 200, readSelection());
    return;
  }

  if (req.method === 'POST' && pathname === '/api/selection') {
    let body = '';
    req.on('data', (chunk) => {
      body += chunk;
      if (body.length > 25 * 1024 * 1024) {
        res.writeHead(413);
        res.end('Payload too large');
        req.destroy();
      }
    });
    req.on('end', () => {
      try {
        const parsedBody = JSON.parse(body || '{}');
        const saved = writeSelection(parsedBody);
        sendJson(res, 200, { ok: true, updatedAt: saved.updatedAt, count: Object.keys(saved.items).length });
      } catch (err) {
        sendJson(res, 400, { ok: false, error: err.message });
      }
    });
    return;
  }

  if (req.method === 'GET' && pathname === '/api/export') {
    const sel = readSelection();
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Content-Disposition': 'attachment; filename="selection.json"',
    });
    res.end(JSON.stringify(sel, null, 2));
    return;
  }

  res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end('Not found');
});

// Perform initial scan on startup
scanDrive();

server.listen(PORT, '127.0.0.1', () => {
  console.log(`Media Review Server running at http://localhost:${PORT}`);
  console.log(`Scanning drive (READ-ONLY): ${MEDIA_ROOT}`);
  console.log(`Auto-saving selections to: ${SELECTION_PATH}`);
});
