// rdocpress: RDoc writes links relative to each page. The nav and sidebar
// stay on screen while Turbo swaps the page in the content frame, so their
// links are made absolute here, and the links in each page Turbo brings in
// are resolved against the page they came from.
(function () {
  'use strict';

  var meta = document.querySelector('meta[name="rdocpress-root"]');
  var root = new URL(meta ? meta.getAttribute('content') : './', window.location.href);

  window.RDOCPRESS_ROOT = root.href;

  // A path relative to the docs root, as a full URL.
  window.rdocpressUrl = function (path) {
    return new URL(path || '', root).href;
  };

  // The pathname a link or root-relative path points at.
  window.rdocpressPath = function (value, fromPage) {
    try {
      return new URL(value || '', fromPage ? window.location.href : root).pathname;
    } catch (error) {
      return value;
    }
  };

  function isRelative(value) {
    return value && value.charAt(0) !== '#' && !/^[a-z][a-z0-9+.-]*:/i.test(value) && value.indexOf('//') !== 0;
  }

  // A path from the site root for this site's pages, so the theme doesn't
  // mark them as external links; a full URL otherwise.
  function sameSitePath(url) {
    if (url.origin === window.location.origin && /^https?:$/.test(url.protocol)) {
      return url.pathname + url.search + url.hash;
    }
    return url.href;
  }

  function absolutize(scope, base) {
    scope.querySelectorAll('a[href], img[src], source[src], .copy-md-dropdown-item[data-url]').forEach(function (element) {
      ['href', 'src', 'data-url'].forEach(function (name) {
        var value = element.getAttribute(name);
        if (isRelative(value)) {
          element.setAttribute(name, sameSitePath(new URL(value, base)));
        }
      });
    });
    // The page's own address, which the theme compares with the sidebar's
    // links, is written from the docs root.
    var state = scope.querySelector('#vp-page-state');
    var url = state && state.getAttribute('data-url');
    if (url !== null && url !== undefined && isRelative(url || './')) {
      state.setAttribute('data-url', sameSitePath(new URL(url || './', root)));
    }
  }

  function absolutizeChrome() {
    // Icons and the manifest too: browsers fetch them again from the new
    // address when Turbo changes it. Not stylesheets: Turbo compares the
    // head's tags with the next page's as written, and appends any it doesn't
    // find, after the theme's colours.
    document.head.querySelectorAll('link[href]:not([rel~="stylesheet"]):not([rel~="preload"]):not([rel~="modulepreload"])').forEach(function (link) {
      if (isRelative(link.getAttribute('href'))) link.setAttribute('href', link.href);
    });
    ['vp-nav-bar', 'VPNavScreen', 'vp-sidebar'].forEach(function (id) {
      var element = document.getElementById(id);
      if (element) absolutize(element, window.location.href);
    });
    var frame = document.getElementById('vp-content-frame');
    if (frame) absolutize(frame, window.location.href);
    var search = document.getElementById('vp-search');
    var index = search && search.getAttribute('data-search-index-url');
    if (isRelative(index)) search.setAttribute('data-search-index-url', new URL(index, window.location.href).href);
  }

  // The theme fetches search.json and links each result by its url. rdocpress
  // writes those urls from the docs root, so they are made absolute here. A
  // browser opening the files from disk can't fetch, so there the same index
  // comes from search_index.js instead.
  var nativeFetch = window.fetch ? window.fetch.bind(window) : null;
  function searchIndexUrl() {
    var search = document.getElementById('vp-search');
    return search ? search.getAttribute('data-search-index-url') : null;
  }
  function loadIndexScript(url) {
    return new Promise(function (resolve, reject) {
      if (window.RDOCPRESS_SEARCH_INDEX) return resolve(window.RDOCPRESS_SEARCH_INDEX);
      var script = document.createElement('script');
      script.src = url.replace(/search\.json$/, 'search_index.js');
      script.onload = function () { resolve(window.RDOCPRESS_SEARCH_INDEX || []); };
      script.onerror = function () { reject(new Error('Search index load failed')); };
      document.head.appendChild(script);
    });
  }
  window.fetch = function (input, init) {
    var requested = typeof input === 'string' ? input : (input && input.url);
    var index = searchIndexUrl();
    if (!index || !requested || new URL(requested, window.location.href).href !== new URL(index, window.location.href).href) {
      return nativeFetch(input, init);
    }
    var items = window.location.protocol === 'file:'
      ? loadIndexScript(index)
      : nativeFetch(input, init).then(function (response) {
        if (!response.ok) throw new Error('Search index load failed');
        return response.json();
      });
    return items.then(function (list) {
      var absolute = list.map(function (item) {
        var copy = Object.assign({}, item);
        copy.url = sameSitePath(new URL(item.url || '', root));
        return copy;
      });
      return new Response(JSON.stringify(absolute), { headers: { 'Content-Type': 'application/json' } });
    });
  };

  // Turbo fetches pages, which browsers refuse for files opened from disk.
  // There the content frame is turned off and every link loads its page.
  if (window.location.protocol === 'file:') {
    var frame = document.getElementById('vp-content-frame');
    if (frame) frame.setAttribute('disabled', '');
    document.querySelectorAll('[data-turbo-frame]').forEach(function (link) {
      link.removeAttribute('data-turbo-frame');
      link.setAttribute('data-turbo', 'false');
    });
  }

  // This script is deferred ahead of the theme's, so it runs once the page is
  // parsed and before the theme reads any link.
  absolutizeChrome();

  // Says when a page Turbo brought in is ready, after the theme's own
  // frame-load work, for scripts and tests that wait on it.
  document.addEventListener('turbo:frame-load', function (event) {
    if (!event.target || event.target.id !== 'vp-content-frame') return;
    window.setTimeout(function () {
      var state = document.getElementById('vp-page-state');
      document.documentElement.setAttribute('data-rp-page', window.rdocpressPath(state ? state.getAttribute('data-url') : ''));
      document.dispatchEvent(new CustomEvent('rdocpress:page-load'));
    }, 0);
  });

  // Search results sit outside the content frame, and Turbo follows them
  // with a full Drive visit, which runs the theme's script a second time.
  // Open them in the frame instead, and keep their anchor.
  var pendingHash = null;

  document.addEventListener('click', function (event) {
    var link = event.target && event.target.closest ? event.target.closest('a.VPSearchResult') : null;
    if (!link || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    var frame = document.getElementById('vp-content-frame');
    if (!window.Turbo || !frame || frame.hasAttribute('disabled')) return;

    var url = new URL(link.href, window.location.href);
    event.preventDefault();
    event.stopPropagation();
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));

    if (url.pathname === window.location.pathname) {
      scrollToHash(url.hash);
      return;
    }
    pendingHash = url.hash || null;
    // Turbo frames drop or trip over anchors: visit the page, then scroll.
    window.Turbo.visit(url.origin + url.pathname + url.search, { frame: 'vp-content-frame', action: 'advance' });
  }, true);

  function scrollToHash(hash) {
    if (!hash) return;
    var target = document.getElementById(decodeURIComponent(hash.slice(1)));
    if (!target) return;
    if (window.location.hash !== hash) {
      window.history.replaceState(window.history.state, '', window.location.pathname + window.location.search + hash);
    }
    var offset = parseInt(document.body.getAttribute('data-vp-scroll-offset'), 10) || 134;
    window.scrollTo({ top: target.getBoundingClientRect().top + window.scrollY - offset + 24, behavior: 'auto' });
  }

  document.addEventListener('rdocpress:page-load', function () {
    var hash = pendingHash;
    pendingHash = null;
    scrollToHash(hash);
  });

  document.addEventListener('turbo:before-frame-render', function (event) {
    var frame = event.target;
    var source = frame && (frame.getAttribute('src') || frame.src);
    if (!source || !event.detail || !event.detail.newFrame) return;
    absolutize(event.detail.newFrame, new URL(source, window.location.href).href);
  });
})();
