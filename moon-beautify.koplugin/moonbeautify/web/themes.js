/* 主题管理：上传 / 列表（带封面预览）/ 下载 / 交给市场 / 删除。交给市场由设备拿个人令牌直接上传。 */
(function () {
    var panel = el('themeup');
    var input = el('upfile');
    var pick = el('uppick');
    var upState = el('upstate');
    var listState = el('liststate');
    var listBox = el('theme-list');
    var coverOv = el('cover-ov');
    var coverImg = el('cover-img');
    var coverTitle = el('cover-title');
    var busy = false;
    var objectUrls = [];

    function revokeCovers() {
        objectUrls.forEach(function (u) {
            try { URL.revokeObjectURL(u); } catch (e) {}
        });
        objectUrls = [];
    }

    function placeholder() {
        var ph = document.createElement('div');
        ph.className = 'theme-thumb theme-thumb-empty';
        ph.textContent = t('无封面');
        return ph;
    }

    function hideCover() {
        if (!coverOv) return;
        coverOv.hidden = true;
        coverOv.className = 'overlay';
        if (coverImg) coverImg.removeAttribute('src');
    }

    function showCover(name, url) {
        if (!coverOv || !coverImg) return;
        coverTitle.textContent = name || '';
        coverImg.src = url;
        coverImg.alt = name || '';
        coverOv.hidden = false;
        coverOv.className = 'overlay on';
    }

    function loadCover(img, name) {
        jfetch('/api/themes/preview', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: name }),
        }).then(function (d) {
            if (!d || !d.token) {
                img.replaceWith(placeholder());
                return;
            }
            return fetch('/api/themes/cover_' + d.token).then(function (r) {
                if (!r.ok) throw new Error('cover');
                return r.blob();
            }).then(function (blob) {
                var url = URL.createObjectURL(blob);
                objectUrls.push(url);
                img.src = url;
                img.alt = name;
                img.onclick = function (e) {
                    e.stopPropagation();
                    showCover(name, url);
                };
            });
        }).catch(function () {
            img.replaceWith(placeholder());
        });
    }

    function row(item) {
        var r = document.createElement('div');
        r.className = 'setting-row theme-row';

        if (item.has_cover) {
            var img = document.createElement('img');
            img.className = 'theme-thumb';
            img.alt = '';
            img.loading = 'lazy';
            r.appendChild(img);
            loadCover(img, item.name);
        } else {
            r.appendChild(placeholder());
        }

        var tx = document.createElement('span');
        tx.className = 'row-text';
        var title = document.createElement('span');
        title.className = 'row-title';
        title.textContent = item.name;
        var subs = [];
        if (item.size) subs.push(fmt(item.size));
        if (item.active) subs.push(t('应用中'));
        var sub = document.createElement('span');
        sub.className = 'row-sub';
        sub.textContent = subs.join(' · ');
        tx.appendChild(title);
        tx.appendChild(sub);
        r.appendChild(tx);

        var actions = document.createElement('span');
        actions.className = 'theme-actions';

        var dl = document.createElement('button');
        dl.type = 'button';
        dl.className = 'btn-outline';
        dl.textContent = t('下载');
        dl.onclick = function () { download(item); };
        actions.appendChild(dl);

        var share = document.createElement('button');
        share.type = 'button';
        share.className = 'btn-outline';
        share.textContent = t('分享');
        share.onclick = function () { shareTheme(item); };
        actions.appendChild(share);

        var del = document.createElement('button');
        del.type = 'button';
        del.className = 'btn-outline danger-text';
        del.textContent = t('删除');
        del.onclick = function () { remove(item); };
        actions.appendChild(del);

        r.appendChild(actions);
        return r;
    }

    function load() {
        revokeCovers();
        hideCover();
        return jfetch('/api/themes/list').then(function (d) {
            listBox.textContent = '';
            var themes = d.themes || [];
            themes.forEach(function (item) { listBox.appendChild(row(item)); });
            setState(listState, themes.length ? '' : t('还没有安装主题'));
        }).catch(function (err) {
            setState(listState, t('加载失败: %1', err.message || String(err)), 'err');
        });
    }

    function remove(item) {
        var msg = item.active ? t('这是当前应用中的主题，删除前请先在阅读器里换一套。') : '';
        dialog({ title: t('删除主题「%1」？', item.name), msg: msg, ok: t('删除'), danger: true }).then(function (yes) {
            if (!yes) return;
            jfetch('/api/themes/remove', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ name: item.name }),
            }).then(load).catch(function (err) {
                setState(listState, t('删除失败: %1', err.message || String(err)), 'err');
            });
        });
    }

    function shareTheme(item) {
        dialog({
            title: t('交给市场'),
            msg: t('把「%1」交给 moon-store？审核通过后才会上架，阅读器里的主题不会删。', item.name),
            ok: t('分享'),
        }).then(function (yes) {
            if (!yes) return;
            setState(listState, t('正在交给市场…'));
            jfetch('/api/themes/share', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ name: item.name }),
            }).then(function () {
                setState(listState, t('已交给市场，审核通过后才会上架'), 'ok');
            }).catch(function (err) {
                setState(listState, t('分享失败: %1', err.message || String(err)), 'err');
            });
        });
    }

    function download(item) {
        setState(listState, t('正在打包「%1」…', item.name));
        jfetch('/api/themes/export', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: item.name }),
        }).then(function () {
            setState(listState, '');
            window.location.href = '/api/themes/file';
        }).catch(function (err) {
            setState(listState, t('下载失败: %1', err.message || String(err)), 'err');
        });
    }

    function upload(files) {
        if (busy || !files.length) return;
        busy = true;
        pick.disabled = true;
        var failed = [];
        var i = 0;
        function next() {
            if (i >= files.length) {
                busy = false;
                pick.disabled = false;
                if (failed.length) setState(upState, failed.join('\n'), 'err');
                else setState(upState, t('已导入 %1 个主题 ✓', files.length), 'ok');
                return load();
            }
            var file = files[i++];
            setState(upState, t('正在上传并导入 %1（%2）…', file.name, fmt(file.size)));
            return jfetch('/api/themes/upload?name=' + encodeURIComponent(file.name), { method: 'POST', body: file })
                .catch(function (err) { failed.push(file.name + ': ' + (err.message || String(err))); })
                .then(next);
        }
        next();
    }

    pick.onclick = function () { if (!busy) input.click(); };
    input.onchange = function () {
        upload(Array.prototype.slice.call(input.files));
        input.value = '';
    };
    panel.addEventListener('dragover', function (event) {
        event.preventDefault();
        if (event.dataTransfer) event.dataTransfer.dropEffect = busy ? 'none' : 'copy';
    });
    panel.addEventListener('drop', function (event) {
        event.preventDefault();
        upload(Array.prototype.slice.call((event.dataTransfer && event.dataTransfer.files) || []));
    });

    if (coverOv) {
        coverOv.onclick = function (e) {
            if (e.target === coverOv || e.target.id === 'cover-close') hideCover();
        };
        document.addEventListener('keydown', function (e) {
            if (e.key === 'Escape' && coverOv && !coverOv.hidden) hideCover();
        });
    }
    window.addEventListener('pagehide', revokeCovers);

    load();
})();
