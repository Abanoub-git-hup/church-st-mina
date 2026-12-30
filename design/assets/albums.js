// نظام الألبومات السريع: يبني بطاقات الأحداث فقط عند التحميل، ويحمّل صور كل حدث عند فتحه فقط
(() => {
  const albums = window.STMINA_ALBUMS || [];
  const defaultDrive = window.STMINA_DRIVE_ARCHIVE || 'https://drive.google.com/drive/folders/1mHIA7lQf5avxRXDSwb0jqyxDcdQpUI_D';
  if (!albums.length) return;

  // اكتشاف بادئة المسار تلقائيًا (../ في design/ وفارغة في dist/)
  const iconHref = (document.querySelector('link[rel="icon"]') || {}).getAttribute?.('href') || '';
  const mediaPrefix = iconHref.startsWith('../') ? '../' : '';
  const resolveSrc = p => (p && !/^https?:|^\.\.\/|^\//.test(p) ? mediaPrefix + p : p);
  const bySlug = Object.fromEntries(albums.map(a => [a.slug, a]));

  // إنشاء نافذة عرض الألبوم مرة واحدة فقط في الصفحة
  let modal = document.getElementById('albumModal');
  if (!modal) {
    modal = document.createElement('dialog');
    modal.id = 'albumModal';
    modal.className = 'album-modal';
    modal.setAttribute('aria-label', 'ألبوم صور الحدث');
    modal.innerHTML = `
      <div class="am-head">
        <div class="am-head-info">
          <span class="am-cat" id="amCat"></span>
          <h2 class="am-title" id="amTitle"></h2>
          <p class="am-stats" id="amStats"></p>
        </div>
        <div class="am-actions">
          <a class="am-drive-btn" id="amDriveTop" href="${defaultDrive}" target="_blank" rel="noopener">
            <span>أرشيف جوجل درايف</span>
            <svg class="icon" aria-hidden="true"><use href="#i-nw"/></svg>
          </a>
          <button type="button" class="am-close" id="amClose" aria-label="إغلاق الألبوم">
            <svg class="icon" aria-hidden="true"><use href="#i-x"/></svg>
          </button>
        </div>
      </div>
      <div class="am-body" id="amBody">
        <div class="am-photos" id="amPhotos"></div>
        <div class="am-foot">
          <div>
            <h3>باقي صور الحدث بجودتها الأصلية</h3>
            <p id="amFootDesc">يمكنك تصفح وتحميل جميع صور الحدث كاملة من أرشيف الكنيسة على جوجل درايف.</p>
          </div>
          <a class="am-drive-btn" id="amDriveFoot" href="${defaultDrive}" target="_blank" rel="noopener">
            <span>فتح الأرشيف الكامل على درايف</span>
            <svg class="icon" aria-hidden="true"><use href="#i-nw"/></svg>
          </a>
        </div>
      </div>
    `;
    document.body.appendChild(modal);
  }

  const amCat = modal.querySelector('#amCat');
  const amTitle = modal.querySelector('#amTitle');
  const amStats = modal.querySelector('#amStats');
  const amPhotos = modal.querySelector('#amPhotos');
  const amDriveTop = modal.querySelector('#amDriveTop');
  const amDriveFoot = modal.querySelector('#amDriveFoot');
  const amFootDesc = modal.querySelector('#amFootDesc');
  const amClose = modal.querySelector('#amClose');
  const amBody = modal.querySelector('#amBody');

  // ربط عارض الصور المكبّر (Lightbox) بصور الألبوم المفتوح
  const lb = document.getElementById('lightbox');
  const lbImg = document.getElementById('lbImg');
  const lbCap = document.getElementById('lbCap');
  let activeAlbumPhotos = [];
  let lbIndex = 0;
  let lbFromAlbum = false;

  const showLbPhoto = idx => {
    if (!lb || !activeAlbumPhotos.length) return;
    lbIndex = (idx + activeAlbumPhotos.length) % activeAlbumPhotos.length;
    const item = activeAlbumPhotos[lbIndex];
    lbImg.src = resolveSrc(item.src);
    lbImg.alt = item.cap || '';
    lbCap.textContent = `${item.cap || ''} (${lbIndex + 1} / ${activeAlbumPhotos.length})`;
  };

  if (lb) {
    const prevBtn = document.getElementById('lbPrev');
    const nextBtn = document.getElementById('lbNext');
    if (prevBtn) prevBtn.addEventListener('click', e => { if (lbFromAlbum) { e.stopImmediatePropagation(); showLbPhoto(lbIndex - 1); } }, true);
    if (nextBtn) nextBtn.addEventListener('click', e => { if (lbFromAlbum) { e.stopImmediatePropagation(); showLbPhoto(lbIndex + 1); } }, true);
    lb.addEventListener('keydown', e => {
      if (!lbFromAlbum) return;
      if (e.key === 'ArrowLeft') { e.stopImmediatePropagation(); showLbPhoto(lbIndex + 1); }
      if (e.key === 'ArrowRight') { e.stopImmediatePropagation(); showLbPhoto(lbIndex - 1); }
    }, true);
    lb.addEventListener('close', () => { lbFromAlbum = false; });
  }

  const openAlbum = slug => {
    const album = bySlug[slug];
    if (!album) return;
    const driveUrl = album.driveUrl || defaultDrive;
    amCat.textContent = `${album.categoryLabel} · ${album.year}`;
    amTitle.textContent = album.title;
    const extraCount = Math.max(0, (album.driveCount || album.webCount) - album.webCount);
    amStats.textContent = extraCount > 0
      ? `عرض ${album.webCount} صورة مختارة داخل الموقع · ${album.driveCount} صورة في الأرشيف الكامل`
      : `${album.webCount} صورة مختارة من الحدث`;
    amFootDesc.textContent = extraCount > 0
      ? `يوجد ${extraCount} صورة إضافية من هذا الحدث محفوظة بجودتها الأصلية على أرشيف الكنيسة.`
      : `جميع صور الحدث محفوظة بجودتها الأصلية على أرشيف الكنيسة على جوجل درايف.`;
    amDriveTop.href = driveUrl;
    amDriveFoot.href = driveUrl;

    // تحميل صور هذا الألبوم فقط عند الفتح (Lazy rendering)
    activeAlbumPhotos = album.photos || [];
    amPhotos.innerHTML = '';
    const frag = document.createDocumentFragment();
    activeAlbumPhotos.forEach((p, i) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'am-photo';
      btn.setAttribute('aria-label', p.cap || `صورة ${i + 1}`);
      const img = document.createElement('img');
      img.src = resolveSrc(p.src);
      img.alt = p.cap || '';
      img.loading = 'lazy';
      img.decoding = 'async';
      if (p.w) img.width = p.w;
      if (p.h) img.height = p.h;
      btn.appendChild(img);
      btn.addEventListener('click', () => {
        if (!lb) return;
        lbFromAlbum = true;
        showLbPhoto(i);
        lb.showModal();
      });
      frag.appendChild(btn);
    });
    amPhotos.appendChild(frag);
    amBody.scrollTop = 0;
    if (!modal.open) modal.showModal();
  };

  amClose.addEventListener('click', () => modal.close());
  modal.addEventListener('click', e => { if (e.target === modal) modal.close(); });

  // دالة بناء بطاقة حدث دائرية (أيقونة فقاعة)
  const buildCard = album => {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'album-card';
    btn.dataset.c = album.category;
    btn.dataset.openAlbum = album.slug;
    const countText = album.driveCount > album.webCount
      ? `${album.webCount} صورة · ${album.driveCount} بالأرشيف`
      : `${album.webCount} صورة`;
    btn.innerHTML = `
      <span class="album-orb">
        <img src="${resolveSrc(album.cover)}" alt="${album.title}" loading="lazy" decoding="async">
        <span class="album-badge">${album.year}</span>
      </span>
      <span class="album-meta">
        <span class="album-cat">${album.categoryLabel}</span>
        <h3 class="album-title">${album.title}</h3>
        <span class="album-sub">${countText}</span>
      </span>
    `;
    return btn;
  };

  // ملء أي حاوية ألبومات تلقائيًا (في صفحة الصور أو صفحات الخدمات)
  document.querySelectorAll('[data-albums-container]').forEach(container => {
    const scope = container.dataset.albumsScope;
    const cat = container.dataset.albumsCategory;
    const slugs = container.dataset.albumsSlugs ? container.dataset.albumsSlugs.split(',').map(s => s.trim()) : null;
    const list = albums.filter(a => {
      if (slugs) return slugs.includes(a.slug);
      if (scope && a.scope !== scope) return false;
      if (cat && a.category !== cat) return false;
      return true;
    });
    const frag = document.createDocumentFragment();
    list.forEach(a => frag.appendChild(buildCard(a)));
    container.appendChild(frag);
  });

  // تفعيل أزرار الفلترة في صفحة الصور العامة
  const filterBtns = [...document.querySelectorAll('.chip[data-af]')];
  if (filterBtns.length) {
    const cards = () => [...document.querySelectorAll('.album-card[data-c]')];
    filterBtns.forEach(b => b.addEventListener('click', () => {
      const val = b.dataset.af;
      filterBtns.forEach(x => x.setAttribute('aria-pressed', x === b));
      cards().forEach(c => c.classList.toggle('hide', val !== 'all' && c.dataset.c !== val));
    }));
  }

  // تفويض النقر لأي عنصر يحمل data-open-album في أي صفحة
  document.addEventListener('click', e => {
    const trigger = e.target.closest('[data-open-album]');
    if (!trigger) return;
    e.preventDefault();
    openAlbum(trigger.dataset.openAlbum);
  });

  // دعم فتح الألبوم مباشرة من الرابط #album=<slug>
  const checkHash = () => {
    const m = location.hash.match(/^#album=([a-z0-9-]+)$/i);
    if (m && bySlug[m[1]]) openAlbum(m[1]);
  };
  checkHash();
  window.addEventListener('hashchange', checkHash);
  window.StMinaAlbums = { open: openAlbum, list: albums };
})();
