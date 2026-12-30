#!/usr/bin/env node
/**
 * Wires all 22 deduplicated event albums (25 evenly distributed photos per event)
 * into design/church-gallery.html with both category chips AND a clean Event Album filter.
 */
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const manifestPath = path.join(root, 'data', 'albums-manifest.json');
const galleryPath = path.join(root, 'design', 'church-gallery.html');

const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
let html = fs.readFileSync(galleryPath, 'utf8');

// Remove previous injected blocks for idempotency
html = html.replace(/\s*<!-- CURATED-MEDIA-START -->[\s\S]*?<!-- CURATED-MEDIA-END -->/g, '');
html = html.replace(/\s*<!-- ALBUMS-INDEX-START -->[\s\S]*?<!-- ALBUMS-INDEX-END -->/g, '');
html = html.replace(/\s*<!-- ALBUMS-PHOTOS-START -->[\s\S]*?<!-- ALBUMS-PHOTOS-END -->/g, '');
html = html.replace(/\s*<!-- ALBUMS-FILTER-JS-START -->[\s\S]*?<!-- ALBUMS-FILTER-JS-END -->/g, '');

// Ensure filter chips include fathers and history
if (!html.includes('data-gf="fathers"')) {
  html = html.replace(
    '<button class="chip" data-gf="talks" aria-pressed="false">المحاضرات</button>',
    '<button class="chip" data-gf="talks" aria-pressed="false">المحاضرات</button>\n\t\t\t\t\t\t\t\t\t\t\t<button class="chip" data-gf="fathers" aria-pressed="false">الآباء والزيارات</button>\n\t\t\t\t\t\t\t\t\t\t\t<button class="chip" data-gf="history" aria-pressed="false">تاريخ وبناء الكنيسة</button>'
  );
}

const events = manifest.events || [];

// Build clean Event Album selector right under category chips
const optionsHtml = events
  .map((ev) => `<option value="${ev.slug}">${ev.title} (${(ev.webHighlights || []).length} صورة)</option>`)
  .join('');

const albumSelectBar = `
<!-- ALBUMS-INDEX-START -->
<div class="album-bar" style="display:flex;flex-wrap:wrap;align-items:center;justify-content:center;gap:10px;margin:0 auto 24px;max-width:720px" data-rise>
  <label for="albumSelect" style="font-size:.92rem;opacity:.85">تصفية حسب الحدث:</label>
  <select id="albumSelect" style="font-family:inherit;font-size:.92rem;padding:8px 14px;border-radius:999px;border:1px solid rgba(255,255,255,.18);background:rgba(20,24,32,.78);color:inherit;max-width:100%">
    <option value="all">كل الأحداث (${events.length} حدثاً)</option>
    ${optionsHtml}
  </select>
</div>
<!-- ALBUMS-INDEX-END -->`;

html = html.replace('<div class="gfield">', `${albumSelectBar}\n\t\t\t\t\t\t<div class="gfield">`);

// Build all highlight buttons
const sizes = ['l', '', 's', '', '', 's'];
let photoIdx = 0;
const photoButtons = [];
for (const ev of events) {
  for (const ph of ev.webHighlights || []) {
    const sz = sizes[photoIdx % sizes.length];
    photoIdx++;
    const cap = ph.caption.replace(/"/g, '&quot;');
    const lbl = ev.title.replace(/"/g, '&quot;');
    photoButtons.push(
      `\t\t\t\t\t\t\t\t\t<button class="g ${sz}" data-c="${ev.category}" data-album="${ev.slug}" data-lb data-cap="${cap}" data-bub><span class="bi"><img width="${ph.width}" height="${ph.height}" src="${ph.designPath}" class="grade" alt="${cap}" loading="lazy" decoding="async" /><span class="cap">${cap}<small>${lbl}</small></span></span></button>`
    );
  }
}

const photosInjection = `\n\t\t\t\t\t\t\t\t\t<!-- ALBUMS-PHOTOS-START -->\n${photoButtons.join('\n')}\n\t\t\t\t\t\t\t\t\t<!-- ALBUMS-PHOTOS-END -->\n\t\t\t\t\t\t\t</div>`;
html = html.replace(/\s*<\/div>\s*<\/div>\s*<\/section>\s*<\/main>/, `${photosInjection}\n\t\t</div>\n\t</section>\n\n\t</main>`);

// Update total count in All chip
const totalButtons = (html.match(/<button class="g\b/g) || []).length;
html = html.replace(
  /<button class="chip" data-gf="all" aria-pressed="true">الكل <small>\(\d+\)<\/small><\/button>/,
  `<button class="chip" data-gf="all" aria-pressed="true">الكل <small>(${totalButtons})</small></button>`
);

// Small album-filter script before </body>
const albumJs = `
<!-- ALBUMS-FILTER-JS-START -->
<script>
(function(){
  var sel = document.getElementById('albumSelect');
  if (!sel) return;
  var cards = Array.prototype.slice.call(document.querySelectorAll('.gfield .g'));
  var chips = Array.prototype.slice.call(document.querySelectorAll('.gal-chips .chip'));
  sel.addEventListener('change', function(){
    var v = sel.value;
    if (v === 'all') {
      chips.forEach(function(c){ c.setAttribute('aria-pressed', c.getAttribute('data-gf') === 'all' ? 'true' : 'false'); });
      cards.forEach(function(el){ el.style.display = ''; });
      return;
    }
    chips.forEach(function(c){ c.setAttribute('aria-pressed', 'false'); });
    cards.forEach(function(el){
      el.style.display = (el.getAttribute('data-album') === v) ? '' : 'none';
    });
  });
  chips.forEach(function(c){
    c.addEventListener('click', function(){ sel.value = 'all'; });
  });
})();
</script>
<!-- ALBUMS-FILTER-JS-END -->`;

html = html.replace('</body>', `${albumJs}\n</body>`);

fs.writeFileSync(galleryPath, html, 'utf8');
console.log(`Updated design/church-gallery.html with ${events.length} event albums (${photoButtons.length} new photos, ${totalButtons} total photos)`);
