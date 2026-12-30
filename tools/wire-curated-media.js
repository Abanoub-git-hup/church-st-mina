#!/usr/bin/env node
/**
 * Wires the 48 approved curated photos (from data/curated-manifest.json)
 * into design/services.html, design/home.html, design/church-gallery.html,
 * and design/church-history.html cleanly and idempotently.
 */
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'data', 'curated-manifest.json'), 'utf8'));

function replaceCard(html, href, newSrc, newW, newH, newAlt, removeTemp = true, removePaper = false) {
  const re = new RegExp(`<a class="([^"]*)"([^>]*)href="${href}"([^>]*)>[\\s\\S]*?<\\/a>`, 'g');
  return html.replace(re, (block) => {
    let out = block;
    if (removeTemp) {
      out = out.replace(/class="([^"]*)\btemp\b([^"]*)"/, (_, a, b) => `class="${(a + ' ' + b).replace(/\s+/g, ' ').trim()}"`);
      out = out.replace(/<em class="tmp">صورة مؤقتة<\/em>\s*/g, '');
    }
    if (removePaper) {
      out = out.replace(/class="([^"]*)\bpaper\b([^"]*)"/, (_, a, b) => `class="${(a + ' ' + b).replace(/\s+/g, ' ').trim()}"`);
    }
    out = out.replace(
      /<img\b[^>]*>/,
      `<img width="${newW}" height="${newH}" src="${newSrc}" class="grade wp-post-image" alt="${newAlt}" loading="lazy" decoding="async" />`
    );
    return out;
  });
}

// 1) Update design/services.html
{
  const p = path.join(root, 'design', 'services.html');
  let html = fs.readFileSync(p, 'utf8');
  html = replaceCard(html, 'service-3.html', '../media/curated/service/prep-stage-01.jpg', 1280, 848, 'المرحلة الإعدادية', true, false);
  html = replaceCard(html, 'service-7.html', '../media/curated/service/people-meeting-01.jpg', 1280, 960, 'اجتماع الشعب', true, false);
  html = replaceCard(html, 'service-8.html', '../media/curated/service/ladies-meeting-01.jpg', 1280, 960, 'اجتماع السيدات', true, false);
  html = replaceCard(html, 'service-15.html', '../media/curated/service/nursery-02.jpg', 1280, 848, 'حضانة الكنيسة', true, true);
  // Also update #g-nursery index card
  html = html.replace(
    /<a class="gix paper" href="#g-nursery" data-bub>[\s\S]*?<\/a>/,
    `<a class="gix" href="#g-nursery" data-bub><span class="bi">\n\t\t\t\t\t<img width="1280" height="848" src="../media/curated/service/nursery-02.jpg" class="grade" alt="حضانة الكنيسة" loading="lazy" decoding="async" />\t\t\t\t\t<span class="gix-tx"><b>الحضانة</b><small>للأطفال الصغار</small></span>\n\t\t\t\t</span></a>`
  );
  fs.writeFileSync(p, html, 'utf8');
  console.log('Updated design/services.html');
}

// 2) Update design/home.html
{
  const p = path.join(root, 'design', 'home.html');
  let html = fs.readFileSync(p, 'utf8');
  html = replaceCard(html, 'service-3.html', '../media/curated/service/prep-stage-01.jpg', 1280, 848, 'المرحلة الإعدادية', true, false);
  html = replaceCard(html, 'service-7.html', '../media/curated/service/people-meeting-01.jpg', 1280, 960, 'اجتماع الشعب', true, false);
  html = replaceCard(html, 'service-8.html', '../media/curated/service/ladies-meeting-01.jpg', 1280, 960, 'اجتماع السيدات', true, false);
  html = replaceCard(html, 'service-15.html', '../media/curated/service/nursery-02.jpg', 1280, 848, 'حضانة الكنيسة', true, true);
  // Nursery bubble on homepage
  html = html.replace(
    /<button class="bub photo paper" data-f="nursery"[^>]*><span class="bi"><img[^>]*><\/span><\/button>/,
    `<button class="bub photo" data-f="nursery" aria-pressed="false" aria-label="الحضانة" data-bub><span class="bi"><img class="grade" src="../media/curated/service/nursery-02.jpg" alt="حضانة الكنيسة" loading="lazy"></span></button>`
  );
  // Church history discovery card on homepage (replace low-res unknown history-founder.jpg)
  html = html.replace(
    'src="../media/church/history-founder.jpg" alt=""',
    'src="../media/curated/church/building-history-01.jpg" alt="نشأة وبناء الكنيسة"'
  );
  fs.writeFileSync(p, html, 'utf8');
  console.log('Updated design/home.html');
}

// 3) Update design/church-gallery.html (add curated 46 zero-duplicate photos + 2 new filter chips)
{
  const p = path.join(root, 'design', 'church-gallery.html');
  let html = fs.readFileSync(p, 'utf8');

  // Remove any previously injected curated block for idempotency
  html = html.replace(/\s*<!-- CURATED-MEDIA-START -->[\s\S]*?<!-- CURATED-MEDIA-END -->/g, '');

  // Ensure new chips exist
  if (!html.includes('data-gf="history"')) {
    html = html.replace(
      '<button class="chip" data-gf="talks" aria-pressed="false">المحاضرات</button>',
      '<button class="chip" data-gf="talks" aria-pressed="false">المحاضرات</button>\n\t\t\t\t\t\t\t\t\t\t\t<button class="chip" data-gf="fathers" aria-pressed="false">الآباء والزيارات</button>\n\t\t\t\t\t\t\t\t\t\t\t<button class="chip" data-gf="history" aria-pressed="false">تاريخ وبناء الكنيسة</button>'
    );
  }

  const galleryItems = manifest.filter((m) => m.target !== 'church:brand-logo');
  const mapCat = (m) => {
    if (m.target === 'church:building-history') return { cat: 'history', label: 'تاريخ وبناء الكنيسة' };
    if (m.group === 'priest') return { cat: 'fathers', label: 'الآباء والزيارات' };
    if (m.target === 'church:nave' || m.target === 'album:liturgy-feasts' || m.target === 'service:hymns') return { cat: 'worship', label: 'العبادة' };
    if (m.target === 'service:nursery' || m.target === 'service:prep-stage' || (m.target === 'service:other' && m.caption.includes('ابتدائي'))) return { cat: 'sunday', label: 'مدارس الأحد' };
    if (m.target === 'service:other') return { cat: 'teams', label: 'الفرق والأنشطة' };
    return { cat: 'youth', label: 'من حياة الكنيسة' };
  };

  const sizes = ['l', '', 's', '', '', 's'];
  const buttons = galleryItems.map((m, i) => {
    const { cat, label } = mapCat(m);
    const sz = sizes[i % sizes.length];
    const cap = m.caption.replace(/"/g, '&quot;');
    return `\t\t\t\t\t\t\t\t\t<button class="g ${sz}" data-c="${cat}" data-lb data-cap="${cap}" data-bub><span class="bi"><img width="${m.width}" height="${m.height}" src="${m.designPath}" class="grade" alt="${cap}" loading="lazy" decoding="async" /><span class="cap">${cap}<small>${label}</small></span></span></button>`;
  }).join('\n');

  const injection = `\n\t\t\t\t\t\t\t\t\t<!-- CURATED-MEDIA-START -->\n${buttons}\n\t\t\t\t\t\t\t\t\t<!-- CURATED-MEDIA-END -->\n\t\t\t\t\t\t\t</div>`;
  html = html.replace(/\s*<\/div>\s*<\/div>\s*<\/section>\s*<\/main>/, `${injection}\n\t\t</div>\n\t</section>\n\n\t</main>`);

  // Update total count in All chip
  const totalButtons = (html.match(/<button class="g\b/g) || []).length;
  html = html.replace(/<button class="chip" data-gf="all" aria-pressed="true">الكل <small>\(\d+\)<\/small><\/button>/, `<button class="chip" data-gf="all" aria-pressed="true">الكل <small>(${totalButtons})</small></button>`);

  fs.writeFileSync(p, html, 'utf8');
  console.log(`Updated design/church-gallery.html (${totalButtons} total photos)`);
}

// 4) Update design/church-history.html (add chronological building & opening gallery 2007-2008)
{
  const p = path.join(root, 'design', 'church-history.html');
  let html = fs.readFileSync(p, 'utf8');
  html = html.replace(/\s*<!-- CURATED-HISTORY-START -->[\s\S]*?<!-- CURATED-HISTORY-END -->/g, '');

  const order = [
    'building-history-05.jpg', // Jan 2007
    'building-history-03.jpg', // Feb 2007
    'building-history-02.jpg', // May 2007
    'building-history-04.jpg', // Aug 2007
    'building-history-01.jpg', // Priests & committee 2007
    'building-history-06.jpg', // First prayers Dec 2007
    'building-history-07.jpg', // Opening liturgies 2008
  ];
  const histPhotos = order
    .map((fn) => manifest.find((m) => m.webPath.endsWith(fn)))
    .filter(Boolean);

  const histGrid = histPhotos.map((m, i) => {
    const sz = i === 0 || i === 4 ? 'l' : (i === 5 ? 's' : '');
    const cap = m.caption.replace(/"/g, '&quot;');
    return `\t\t\t\t<button class="g ${sz}" data-lb data-cap="${cap}" data-bub><span class="bi"><img width="${m.width}" height="${m.height}" src="${m.designPath}" class="grade" alt="${cap}" loading="lazy" decoding="async" /><span class="cap">${cap}<small>تاريخ الكنيسة</small></span></span></button>`;
  }).join('\n');

  const section = `
	<!-- CURATED-HISTORY-START -->
	<section class="sec deep" id="building-stages" aria-labelledby="t-stages">
		<div class="wrap">
			<span class="eyebrow" data-rise>أرشيف الصور التاريخية</span>
			<h2 class="title" id="t-stages" data-split>مراحل بناء <b>وافتتاح الكنيسة</b></h2>
			<p class="lead" data-rise>لقطات حقيقية من تأسيس المبنى وأعمال البناء وأول صلوات وافتتاح الكنيسة (2007 – 2008). اضغط على أي صورة لتكبيرها.</p>
			<div class="gfield" style="margin-top:var(--s-8)">
${histGrid}
			</div>
		</div>
	</section>
	<!-- CURATED-HISTORY-END -->`;

  html = html.replace('<!-- شفعاء الكنيسة', `${section}\n\n\t<!-- شفعاء الكنيسة`);
  fs.writeFileSync(p, html, 'utf8');
  console.log(`Updated design/church-history.html (${histPhotos.length} building history photos)`);
}
