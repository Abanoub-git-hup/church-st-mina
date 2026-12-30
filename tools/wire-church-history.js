#!/usr/bin/env node
/**
 * Builds the grand 5-stage Church Building & Founding Chronicle + 23-video historical archive
 * inside design/church-history.html from data/history-stages.json.
 */
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const data = JSON.parse(fs.readFileSync(path.join(root, 'data', 'history-stages.json'), 'utf8'));
const htmlPath = path.join(root, 'design', 'church-history.html');

let html = fs.readFileSync(htmlPath, 'utf8');

// Remove previous injected chronicle block
html = html.replace(/\s*<!-- CURATED-HISTORY-START -->[\s\S]*?<!-- CURATED-HISTORY-END -->/g, '');
html = html.replace(/\s*<!-- HISTORY-TABS-JS-START -->[\s\S]*?<!-- HISTORY-TABS-JS-END -->/g, '');

const stages = data.stages || [];
const videos = data.videos || [];
const totalPhotos = data.totalPhotos || 0;

// Build interactive stage tabs
const tabsHtml = [
  `<button class="stage-tab" data-st="all" aria-pressed="true">كل المراحل <small>(${totalPhotos})</small></button>`,
  ...stages.map(
    (st) =>
      `<button class="stage-tab" data-st="${st.id}" aria-pressed="false">${st.badge}: ${st.year} <small>(${st.photos.length})</small></button>`
  ),
].join('\n\t\t\t\t');

// Build each chronological stage block
const sizes = ['l', '', 's', '', '', 's'];
const stageBlocksHtml = stages
  .map((st) => {
    const cards = st.photos
      .map((ph, idx) => {
        const sz = sizes[idx % sizes.length];
        const cap = ph.caption.replace(/"/g, '&quot;');
        return `\t\t\t\t\t<button class="g ${sz}" data-lb data-cap="${cap}" data-bub><span class="bi"><img width="${ph.width}" height="${ph.height}" src="${ph.designPath}" class="grade" alt="${cap}" loading="lazy" decoding="async" /><span class="cap">${cap}<small>${st.badge} · ${st.year}</small></span></span></button>`;
      })
      .join('\n');

    return `
			<div class="stage-block" data-stage-block="${st.id}" data-rise>
				<div class="stage-block-head">
					<div>
						<span class="stage-pill">${st.badge} · ${st.year}</span>
						<h3>${st.title}</h3>
						<p>${st.desc}</p>
					</div>
					<span class="stage-count">${st.photos.length} لقطة مختارة</span>
				</div>
				<div class="gfield">
${cards}
				</div>
			</div>`;
  })
  .join('\n');

// Build historical building videos archive box (23 documented videos from 2007–2008)
const vidItemsHtml = videos
  .map(
    (v) =>
      `\t\t\t\t\t<div class="bvid-item"><b title="${v.name}">${v.name}</b><small>${v.date}</small></div>`
  )
  .join('\n');

const chronicleSection = `
	<!-- CURATED-HISTORY-START -->
	<section class="sec deep" id="building-stages" aria-labelledby="t-stages">
		<div class="wrap">
			<div class="chronicle-head">
				<span class="eyebrow" data-rise>التوثيق المصوّر لنشأة الكنيسة</span>
				<h2 class="title" id="t-stages" data-split>رحلة البناء <b>من الأرض الفارغة حتى بيت الله</b></h2>
				<p class="lead" data-rise style="margin-inline:auto">توثيق زمني نادر ومصوّر لجميع مراحل تأسيس وبناء وافتتاح كنيسة السيدة العذراء ومارمينا والبابا كيرلس السادس بالجبل الأصفر. اختر أي مرحلة أو اضغط على أي صورة لتكبيرها.</p>
			</div>

			<div class="chronicle-stats" data-rise>
				<div class="cstat"><b>5</b><span>مراحل تاريخية موثّقة</span></div>
				<div class="cstat"><b>${totalPhotos}</b><span>لقطة نادرة بدون تكرار</span></div>
				<div class="cstat"><b>${videos.length}</b><span>فيديو تاريخي للبناء</span></div>
				<div class="cstat"><b>2007</b><span>سنة البناء والافتتاح</span></div>
			</div>

			<div class="stage-tabs" role="group" aria-label="تصفية مراحل البناء" data-rise>
				${tabsHtml}
			</div>

			${stageBlocksHtml}

			<div class="bvid-box" id="building-videos" data-rise>
				<span class="eyebrow">أرشيف الفيديوهات التاريخية للبناء</span>
				<h3 class="title" style="font-size:1.75rem;margin-top:6px">فيديوهات <b>مراحل البناء (2007 – 2008)</b></h3>
				<p class="lead" style="font-size:.98rem;margin-top:8px">تم توثيق ${videos.length} مقطعاً مصوراً نادراً لأعمال الحفر والخرسانة وتنزيل الرمل وصب الأسقف خلال عامي 2007 و2008، وجارٍ رفعها على قناة الكنيسة الرسمية على يوتيوب لتكون متاحة للمشاهدة المباشرة هنا بجانب قداس الافتتاح الكامل.</p>
				<div class="bvid-grid">
${vidItemsHtml}
				</div>
			</div>
		</div>
	</section>
	<!-- CURATED-HISTORY-END -->`;

html = html.replace('<!-- شفعاء الكنيسة', `${chronicleSection}\n\n\t<!-- شفعاء الكنيسة`);

// Replace placeholder "0000" timeline entries with verified milestones (zero invented facts!)
html = html.replace(
  /<div class="timeline">[\s\S]*?<\/div>\s*<\/div>\s*<\/section>\s*<section class="sec pool" id="opening"/,
  `<div class="timeline">
					<div class="tl" data-rise>
						<span class="yr">1998</span>
						<h3>رسامة القمص كيرلس روماني</h3>
						<p>رُسم قسًا على الكنيسة في 16 نوفمبر 1998.</p>
					</div>
					<div class="tl" data-rise>
						<span class="yr">قبل 2007</span>
						<h3>أرض الكنيسة وبداية التأسيس</h3>
						<p>تجهيز أرض الكنيسة وبداية الإعداد لمشروع بناء بيت الله بالمنطقة. <a class="link" href="#building-stages">شاهد صور الأرض</a></p>
					</div>
					<div class="tl" data-rise>
						<span class="yr">2007</span>
						<h3>مراحل البناء والخرسانة والأسقف</h3>
						<p>عمل متواصل طوال عام 2007 من الحفر والأعمدة حتى صب الأسقف وبناء جدران الكنيسة. <a class="link" href="#building-stages">شاهد مراحل البناء</a></p>
					</div>
					<div class="tl" data-rise>
						<span class="yr">29 ديسمبر 2007</span>
						<h3>قداس افتتاح الكنيسة</h3>
						<p>أقيم قداس الافتتاح بصلوات أبونا كيرلس روماني وأبونا مقار ماهر وأبونا بطرس حليم. <a class="link" href="#opening">شاهد القداس كاملاً</a></p>
					</div>
					<div class="tl" data-rise>
						<span class="yr">2008 – 2011</span>
						<h3>استكمال المباني والتشطيبات</h3>
						<p>استمرار أعمال التشطيب والتوسعة وتجهيز صحن الكنيسة وحامل الأيقونات والهيكل. <a class="link" href="#building-stages">شاهد الصور</a></p>
					</div>
					<div class="tl" data-rise>
						<span class="yr">اليوم</span>
						<h3>كنيسة عامرة بالصلاة والخدمات</h3>
						<p>تضم الكنيسة اليوم ست مجموعات خدمة لكل الأعمار ومدارس أحد وكورال ومسرح وكشافة وعيادات ومشورة أسرية. <a class="link" href="services.html">تعرّف على الخدمات</a></p>
					</div>
				</div>
			</div>
		</section>
	
	<section class="sec pool" id="opening"`
);

// Add stage-tab filter script before </body>
const js = `
<!-- HISTORY-TABS-JS-START -->
<script>
(function(){
  var tabs = Array.prototype.slice.call(document.querySelectorAll('.stage-tab'));
  var blocks = Array.prototype.slice.call(document.querySelectorAll('[data-stage-block]'));
  if (!tabs.length || !blocks.length) return;
  tabs.forEach(function(tab){
    tab.addEventListener('click', function(){
      var target = tab.getAttribute('data-st');
      tabs.forEach(function(t){ t.setAttribute('aria-pressed', t === tab ? 'true' : 'false'); });
      blocks.forEach(function(b){
        b.style.display = (target === 'all' || b.getAttribute('data-stage-block') === target) ? '' : 'none';
      });
    });
  });
})();
</script>
<!-- HISTORY-TABS-JS-END -->`;

html = html.replace('</body>', `${js}\n</body>`);

fs.writeFileSync(htmlPath, html, 'utf8');
console.log(`Updated design/church-history.html with ${stages.length} stages (${totalPhotos} photos) + ${videos.length} building videos`);
