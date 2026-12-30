const fs = require('fs');
const p = 'c:/Users/HP/projects/church-st-mina/design/posts/service-11.html';
let html = fs.readFileSync(p, 'utf8');

html = html.replace(/\s*<!-- THEATER-PROMOS-START -->[\s\S]*?<!-- THEATER-PROMOS-END -->/g, '');

const promosSection = `
	<!-- THEATER-PROMOS-START -->
	<section class="sec deep" id="theater-promos" aria-labelledby="t-promos">
		<div class="wrap">
			<div class="more-head">
				<div>
					<span class="eyebrow" data-rise>أعمال الفريق على فيسبوك</span>
					<h2 class="title" id="t-promos" data-split>عروض وبروموهات <b>المسرح</b></h2>
				</div>
				<a class="link" href="https://www.facebook.com/profile.php?id=61555716387999&sk=reels_tab" target="_blank" rel="noopener" data-rise>كل الفيديوهات على فيسبوك <svg class="icon"><use href="#i-nw"/></svg></a>
			</div>
			<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(270px,1fr));gap:16px;margin-top:var(--s-6)">
				<a class="dcard" href="https://www.facebook.com/reel/938200892213510/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">عرض خاص · 4:01</small>
					<h3 style="margin-top:6px">عرض المسرح الأسود</h3>
					<p>عرض مميز بتقنية المسرح الأسود من تقديم أبناء الكنيسة.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/1866436227662777/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">برومو الحفل السنوي</small>
					<h3 style="margin-top:6px">مسرحية «أم للبيع»</h3>
					<p>وراء كل كلمة حكاية، ووراء كل مشهد رسالة — من أكبر عروض الفريق.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/803455736193108/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">كواليس وتدريبات</small>
					<h3 style="margin-top:6px">من كواليس «أم للبيع»</h3>
					<p>لقطات من التحضيرات والبروفات وتعب ومحبة فريق المسرح.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/776393811578064/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">أوبريت مسرحي</small>
					<h3 style="margin-top:6px">أوبريت «العيانين»</h3>
					<p>برومو تشويقي لأوبريت العيانين من أعمال فريق مسرح الأنبا موسى.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/2433052117186291/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">عرض مسرحي</small>
					<h3 style="margin-top:6px">«إلى من يهمه الأمر»</h3>
					<p>قد ينتهي العرض... لكن تبقى الرسالة حية في القلوب.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/2149773682525949/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">فيلم قصير توعوي</small>
					<h3 style="margin-top:6px">«حتى لا يطير الدخان»</h3>
					<p>عمل توعوي هادف من تقديم شباب الكنيسة ضد مخاطر التدخين.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/1433950798465181/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">حفلة اسمه يسوع</small>
					<h3 style="margin-top:6px">اسكتش «حضن الآب»</h3>
					<p>مقطع مؤثر من حفلة «اسمه يسوع» داخل الكنيسة.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/898622612764695/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">برومو الحفل</small>
					<h3 style="margin-top:6px">حفلة «اسمه يسوع»</h3>
					<p>دعوة وبرومو الحفل الكبير «اسم فوق كل اسم».</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/1102809405370614/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">مقتطفات وتكريم</small>
					<h3 style="margin-top:6px">إبداعات خدام المستقبل</h3>
					<p>أجمل لحظات العروض والتفاعل مع جمهور الكنيسة.</p>
				</a>
				<a class="dcard" href="https://www.facebook.com/reel/1436697127624917/" target="_blank" rel="noopener" data-rise style="min-height:auto;padding:22px">
					<span class="go"><svg class="icon"><use href="#i-play"/></svg></span>
					<small style="color:var(--gold-soft)">المسرح وكورال ترينتي</small>
					<h3 style="margin-top:6px">دعوة مشتركة مع كورال ترينتي</h3>
					<p>روح المحبة والخدمة المشتركة بين فريق المسرح وكورال ترينتي.</p>
				</a>
			</div>
		</div>
	</section>
	<!-- THEATER-PROMOS-END -->`;

html = html.replace('<!-- خدمات تانية في نفس المجموعة -->', `${promosSection}\n\n\t\t\t<!-- خدمات تانية في نفس المجموعة -->`);
fs.writeFileSync(p, html, 'utf8');
console.log('Injected theater promos section into service-11.html');
