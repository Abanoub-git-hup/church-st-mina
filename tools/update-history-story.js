const fs = require('fs');
const p = 'c:/Users/HP/projects/church-st-mina/design/church-history.html';
let html = fs.readFileSync(p, 'utf8');

const replacement = `<h2 class="title" id="t-story" data-split style="margin-top:0">كيف <b>بدأت</b></h2>

<p class="wp-block-paragraph">بدأت رحلة كنيسة السيدة العذراء ومارمينا والبابا كيرلس السادس بالجبل الأصفر بالصلاة والصبر والإيمان؛ إذ ظلّت أرض الكنيسة موقوفة سبع سنوات كاملة من عام 2000 حتى فبراير 2007 لا يستطيع أحد أن يضع فيها طوبة واحدة، وفي تلك الفترة لم يكن يتوفر مكان يكفي لخدمة الشعب، فكانت خدمة مدارس الأحد تُقام ساعتين فقط في الأسبوع وتُنقل الأسر بالأتوبيسات إلى أقرب كنيسة.</p>

<p class="wp-block-paragraph">رغم طول الانتظار وكثرة التحديات، أصرّ القمص كيرلس روماني — بمعونة الله وإرشاد الآباء ومشاركة المعلم عجايبي استفانوس — أن يتم البناء بشكل رسمي كامل وفي النور وبالقانون، إيمانًا بأن «إن لم يبنِ الرب البيت فباطلاً تعب البنّاؤون». وفي فبراير 2007 جاءت الموافقة الرسمية، وبدأت أعمال الحفر والخرسانة والبناء وفق الرسومات الهندسية التي أعدّها الأستاذ الدكتور عادل فريد، وبإشراف الأستاذ الدكتور جورج أنور على أعمال الكهرباء، وبمحبة وتعاون الخدام والأراخنة وأبناء القرية جميعًا.</p>

<figure class="wp-block-image size-large"><img fetchpriority="high" decoding="async" width="1280" height="960" src="../media/curated/church/building-history-01.jpg" alt="الآباء ولجنة البناء أثناء إنشاء الكنيسة 2007" class="wp-image-59" sizes="(max-width: 768px) 100vw, 768px" /><figcaption class="wp-element-caption">من أيام تأسيس وبناء الكنيسة عام 2007</figcaption></figure>

<p class="wp-block-paragraph">وفي يوم 29 ديسمبر 2007، توّج الرب تعب السنين بإقامة قداس افتتاح الكنيسة وسط فرحة غامرة للشعب والآباء الكهنة، لتصبح الكنيسة اليوم بيتًا عامرًا بالصلاة والقداسات وخدمات مدارس الأحد والشباب والخدام والألحان والمسرح والكورال والكشافة والأسرة والمجتمع.</p>

<blockquote class="wp-block-quote is-layout-flow wp-block-quote-is-layout-flow">
<p class="wp-block-paragraph">«في هذا اليوم العظيم الذي صار بحق عيدًا لنا، حقق الرب وعده لنا وبنى له بيتًا في وسطنا ليكون بواسطته لنا فرحًا بحلول الرب الدائم في وسطنا على مذبحه المقدس... معجزة أن نبدأ، ومعجزة أن نكمل ونصل إلى ما قد وصلنا إليه. إنها يد الرب القوية التي نختبر أنه قادر على كل شيء... وحدثت المعجزة وجاءت الموافقة الرسمية، وفي أول صبة خرسانة وضع لي المعلم عجايبي كرسيًا وسط الخرسانة وقال لي: اقعد يا أبونا، مش ده اليوم اللي كنت بتحلم بيه! بالتعب والإيمان والصبر والإصرار أخذنا ما نرجوه من الله أولاً، وحينما يريد الله من يمنعه! أرجو من الله أن يعطينا النجاح، ونحن عبيده نقوم ونبني، ولإلهنا المجد الدائم الآن وكل أوان وإلى دهر الدهور، آمين.»</p>
<cite>— من كلمة القمص كيرلس روماني في قداس افتتاح الكنيسة (29 ديسمبر 2007)</cite></blockquote>

<blockquote class="wp-block-quote is-layout-flow wp-block-quote-is-layout-flow">
<p class="wp-block-paragraph">«مَا أَرْهَبَ هذَا ٱلْمَكَانَ! مَا هذَا إِلاَّ بَيْتُ ٱللهِ، وَهذَا بَابُ ٱلسَّمَاءِ»</p>
<cite>(تكوين 28: 17)</cite></blockquote>`;

const re = /<h2 class="title" id="t-story"[\s\S]*?<cite>\(تكوين 28: 17\)<\/cite><\/blockquote>/;
if (!re.test(html)) {
  console.error('TARGET NOT FOUND');
  process.exit(1);
}
html = html.replace(re, replacement);
fs.writeFileSync(p, html, 'utf8');
console.log('Updated design/church-history.html with Fr. Kyrillos Romany opening story');
