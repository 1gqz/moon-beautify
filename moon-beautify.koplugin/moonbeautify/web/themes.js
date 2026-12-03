/* 主题管理：工具栏上传 / 跳转主题站，表格列出已装主题，可预览封面、下载、删除。 */
(function () {
    var input = el('upfile');
    var pick = el('uppick');
    var list = el('list');
    var main = el('main');
    var coverOv = el('cover-ov');
    var coverImg = el('cover-img');
    var coverTitle = el('cover-title');
    var busy = false;
    var objectUrls = [];

    function mk(tag, cls, text) {
        var n = document.createElement(tag);
        if (cls) n.className = cls;
        if (text != null) n.textContent = text;
        return n;
    }

    function banner(text, kind) {
        var node = el('banner');
        if (!text) {
            node.hidden = true;
            node.textContent = '';
            node.className = 'th-banner';
            return;
        }
        node.hidden = false;
        node.textContent = text;
        node.className = 'th-banner' + (kind ? ' ' + kind : '');
    }

    function revokeCovers() {
        objectUrls.forEach(function (u) {
            try { URL.revokeObjectURL(u); } catch (e) {}
        });
        objectUrls = [];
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

    function letter(name) {
        var ph = mk('span', 'th-cover th-cover-empty', (name || '?').charAt(0));
        ph.setAttribute('translate', 'no');
        return ph;
    }

    function loadCover(img, name, onReady) {
        jfetch('/api/themes/preview', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: name }),
        }).then(function (d) {
            if (!d || !d.token) {
                img.replaceWith(letter(name));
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
                if (onReady) onReady(url);
            });
        }).catch(function () {
            img.replaceWith(letter(name));
        });
    }

    function emptyRow(title, sub, withUpload) {
        var tr = mk('tr');
        var td = mk('td', 'empty th-empty');
        td.colSpan = 4;
        td.appendChild(mk('strong', null, title));
        if (sub) td.appendChild(mk('span', null, sub));
        if (withUpload && !busy) {
            var b = mk('button', 'primary', t('上传主题'));
            b.type = 'button';
            b.onclick = function () { input.click(); };
            td.appendChild(b);
        }
        tr.appendChild(td);
        return tr;
    }

    function row(item) {
        var tr = mk('tr');
        tr.setAttribute('data-name', item.name);
        var tdIco = mk('td', 'ico');
        if (item.has_cover) {
            var img = mk('img', 'th-cover');
            img.alt = '';
            tdIco.appendChild(img);
        } else {
            tdIco.appendChild(letter(item.name));
        }
        tr.appendChild(tdIco);

        var tdN = mk('td', 'n');
        var title = mk('span', item.has_cover ? 'f-title link' : 'f-title', item.name);
        title.setAttribute('translate', 'no');
        var meta = mk('span', 'f-url', item.size ? fmt(item.size) : '');
        tdN.appendChild(title);
        if (item.size) tdN.appendChild(meta);
        tr.appendChild(tdN);

        var tdK = mk('td', 'meta');
        if (item.active) tdK.appendChild(mk('span', 'th-badge', t('应用中')));
        tr.appendChild(tdK);

        var ops = mk('td', 'ops');
        var dl = mk('button', 'btn-outline', t('下载'));
        dl.type = 'button';
        dl.onclick = function () { download(item); };
        var del = mk('button', 'btn-outline danger-text', t('删除'));
        del.type = 'button';
        del.onclick = function () { remove(item); };
        ops.appendChild(dl);
        ops.appendChild(del);
        tr.appendChild(ops);

        if (item.has_cover) {
            loadCover(tdIco.firstChild, item.name, function (url) {
                title.onclick = function () { showCover(item.name, url); };
            });
        }
        return tr;
    }

    function applyFilter() {
        var q = (el('q').value || '').trim().toLowerCase();
        var rows = list.querySelectorAll('tr[data-name]');
        var shown = 0;
        Array.prototype.forEach.call(rows, function (tr) {
            var ok = !q || tr.getAttribute('data-name').toLowerCase().indexOf(q) !== -1;
            tr.hidden = !ok;
            if (ok) shown++;
        });
        var miss = list.querySelector('tr.th-miss');
        if (miss) miss.remove();
        if (q && rows.length && shown === 0) {
            var tr = emptyRow(t('没有匹配的主题'), '', false);
            tr.className = 'th-miss';
            list.appendChild(tr);
        }
    }

    function load() {
        revokeCovers();
        hideCover();
        return jfetch('/api/themes/list').then(function (d) {
            list.textContent = '';
            var themes = d.themes || [];
            if (!themes.length) {
                list.appendChild(emptyRow(
                    t('还没有安装主题'),
                    t('选择或拖入月华美化主题 zip（含 theme.lua）。装好后在「外观 → 月华美化 → 主题」里应用。'),
                    true
                ));
                return;
            }
            themes.forEach(function (item) { list.appendChild(row(item)); });
            applyFilter();
        }).catch(function (err) {
            list.textContent = '';
            list.appendChild(emptyRow(t('加载失败: %1', err.message || String(err)), '', false));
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
            }).then(function () {
                banner('');
                return load();
            }).catch(function (err) {
                banner(t('删除失败: %1', err.message || String(err)), 'err');
            });
        });
    }

    function download(item) {
        banner(t('正在打包「%1」…', item.name));
        jfetch('/api/themes/export', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: item.name }),
        }).then(function () {
            banner('');
            window.location.href = '/api/themes/file';
        }).catch(function (err) {
            banner(t('下载失败: %1', err.message || String(err)), 'err');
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
                if (failed.length) banner(failed.join('\n'), 'err');
                else banner(t('已导入 %1 个主题 ✓', files.length), 'ok');
                return load();
            }
            var file = files[i++];
            banner(t('正在上传并导入 %1（%2）…', file.name, fmt(file.size)));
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
    el('q').oninput = applyFilter;
    main.addEventListener('dragover', function (event) {
        event.preventDefault();
        if (event.dataTransfer) event.dataTransfer.dropEffect = busy ? 'none' : 'copy';
        document.body.classList.add('th-drag');
    });
    main.addEventListener('dragleave', function (event) {
        if (event.target === main) document.body.classList.remove('th-drag');
    });
    main.addEventListener('drop', function (event) {
        event.preventDefault();
        document.body.classList.remove('th-drag');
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
