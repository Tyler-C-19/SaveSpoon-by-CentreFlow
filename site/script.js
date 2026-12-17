// Theme, phone menu, end-of-service notice, section indicators, scroll reveal and the footer year.
// No cookies or network calls.
(function () {
  var root = document.documentElement;
  root.classList.add('js');
  if (!('CSSViewTransitionRule' in window)) root.classList.add('no-vt');

  var reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  var year = document.getElementById('year');
  if (year) year.textContent = new Date().getFullYear();

  // savespoon.com was registered on 9 November 2026 for one year and will not be renewed.
  // From this date the notice stays at the top of every page and the download buttons
  // are switched off. Adding ?ended=1 to the address shows this early, for checking,
  // and keeps it on while that tab is open; ?ended=0 turns it off again.
  var SERVICE_ENDS = new Date('2027-11-09T00:00:00+08:00');
  var ended = document.getElementById('ended');
  var preview = /[?&]ended=1/.test(location.search);
  try {
    // ?ended=0 switches the preview off again.
    if (/[?&]ended=0/.test(location.search)) sessionStorage.removeItem('savespoon-ended-preview');
    else if (preview) sessionStorage.setItem('savespoon-ended-preview', '1');
    else preview = sessionStorage.getItem('savespoon-ended-preview') === '1';
  } catch (e) {}

  if (ended && (new Date() >= SERVICE_ENDS || preview)) {
    ended.hidden = false;
    // The header and the page list sit below the notice, whatever its height.
    // Rounded down, so the header tucks under the notice with no gap between them.
    var fitNotice = function () {
      root.style.setProperty('--ended', Math.floor(ended.getBoundingClientRect().height) + 'px');
    };
    fitNotice();
    window.addEventListener('resize', fitNotice);
    window.addEventListener('load', fitNotice);

    // The domain may belong to someone else by now, so the email address and other
    // mentions of it come off the page.
    document.querySelectorAll('[data-ended="remove"]').forEach(function (item) {
      item.parentNode.removeChild(item);
    });
    document.querySelectorAll('[data-ended-text]').forEach(function (item) {
      item.textContent = item.getAttribute('data-ended-text');
    });

    // The download buttons stop working too.
    document.querySelectorAll('a[href*="/releases"]').forEach(function (link) {
      link.removeAttribute('href');
      link.setAttribute('aria-disabled', 'true');
      link.classList.add('is-off');
      link.childNodes.forEach(function (node) {
        if (node.nodeType === 3 && node.textContent.trim()) node.textContent = ' Download Unavailable ';
      });
    });
  }

  // Links to other websites open in a new tab; screen readers are told so.
  document.querySelectorAll('a[target="_blank"][href]').forEach(function (link) {
    var hint = document.createElement('span');
    hint.className = 'sr-only';
    hint.textContent = ' (opens in a new tab)';
    link.appendChild(hint);
  });

  // Phone menu: the button opens the list of links. A link, Escape or a tap
  // outside the header closes it.
  var header = document.querySelector('.site-header');
  var menuButton = document.querySelector('.nav-toggle');
  if (header && menuButton) {
    var setMenu = function (open) {
      header.classList.toggle('nav-open', open);
      menuButton.setAttribute('aria-expanded', String(open));
    };
    menuButton.addEventListener('click', function () {
      setMenu(!header.classList.contains('nav-open'));
    });
    // A link to a section of this page closes the menu. A link to another page
    // leaves it to the page change below.
    header.querySelectorAll('.nav-links a[href^="#"]').forEach(function (link) {
      link.addEventListener('click', function () { setMenu(false); });
    });
    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && header.classList.contains('nav-open')) {
        setMenu(false);
        menuButton.focus();
      }
    });
    document.addEventListener('click', function (event) {
      if (!header.contains(event.target)) setMenu(false);
    });
  }

  // The Terms / Privacy switch stays out of the page change whenever it cannot be seen
  // (scrolled away, or under the header and the open menu), so it does not fly in.
  var legalSwitch = document.querySelector('.switch');
  function placeSwitch() {
    if (!legalSwitch) return;
    var box = legalSwitch.getBoundingClientRect();
    var top = header ? header.getBoundingClientRect().bottom : 0;
    root.classList.toggle('switch-away', box.bottom < top || box.top > window.innerHeight);
  }
  if (legalSwitch) {
    window.addEventListener('scroll', placeSwitch, { passive: true });
    placeSwitch();
  }

  // Leaving the page: the open menu shuts at once, so the next page starts from a
  // closed header instead of the menu sliding away over it.
  window.addEventListener('pageswap', function () {
    placeSwitch();
    if (!header || !menuButton) return;
    header.classList.add('nav-snap');
    header.classList.remove('nav-open');
    menuButton.setAttribute('aria-expanded', 'false');
  });
  window.addEventListener('pageshow', function () {
    if (!header || !menuButton) return;
    header.classList.remove('nav-open');
    menuButton.setAttribute('aria-expanded', 'false');
    setTimeout(function () { header.classList.remove('nav-snap'); }, 50);
    placeSwitch();
  });

  // The page follows the device's light or dark setting. The button overrides it,
  // and that choice is kept in this browser only.
  var KEY = 'savespoon-theme';
  var systemDark = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
  var toggle = document.querySelector('.theme-toggle');

  function systemTheme() {
    return systemDark && systemDark.matches ? 'dark' : 'light';
  }

  function savedTheme() {
    try {
      var saved = localStorage.getItem(KEY);
      return saved === 'dark' || saved === 'light' ? saved : null;
    } catch (e) {
      return null;
    }
  }

  var barColour = document.querySelector('meta[name="theme-color"]');

  function showTheme(theme) {
    root.setAttribute('data-theme', theme);
    if (barColour) barColour.setAttribute('content', theme === 'dark' ? '#0C1410' : '#FBF8F1');
    if (!toggle) return;
    var dark = theme === 'dark';
    toggle.setAttribute('aria-pressed', String(dark));
    toggle.setAttribute('aria-label', dark ? 'Switch to light mode' : 'Switch to dark mode');
  }

  // Fades between light and dark by easing the colours. No picture of the page is taken,
  // so the top bar, the Terms / Privacy switch and the phone's own bars stay in place.
  var fadeTimer;
  function changeTheme(theme) {
    if (reduced) {
      showTheme(theme);
      return;
    }
    root.classList.add('theme-fade');
    showTheme(theme);
    clearTimeout(fadeTimer);
    fadeTimer = setTimeout(function () { root.classList.remove('theme-fade'); }, 500);
  }

  showTheme(savedTheme() || systemTheme());

  if (toggle) {
    toggle.addEventListener('animationend', function () {
      toggle.classList.remove('is-tilting');
    });
    toggle.addEventListener('click', function () {
      // Restarts the tap tilt, even on quick repeated taps.
      toggle.classList.remove('is-tilting');
      void toggle.offsetWidth;
      toggle.classList.add('is-tilting');
      var next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
      changeTheme(next);
      try {
        // Choosing the same as the device goes back to following the device.
        if (next === systemTheme()) localStorage.removeItem(KEY);
        else localStorage.setItem(KEY, next);
      } catch (e) {}
    });
  }

  if (systemDark && systemDark.addEventListener) {
    systemDark.addEventListener('change', function () {
      if (!savedTheme()) changeTheme(systemTheme());
    });
  }

  // Marks the link of the section being read, in the top bar and the "On this page" list.
  var spyLinks = [];
  document.querySelectorAll('.nav-links a[href^="#"], .toc a[href^="#"]').forEach(function (link) {
    var target = document.getElementById(link.getAttribute('href').slice(1));
    if (target) spyLinks.push({ link: link, target: target });
  });

  function markSection() {
    var line = window.innerHeight * 0.35;
    var current = null;
    spyLinks.forEach(function (item) {
      if (item.target.getBoundingClientRect().top <= line) current = item.target;
    });
    var atEnd = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4;
    if (atEnd && spyLinks.length && document.querySelector('.toc')) {
      current = spyLinks[spyLinks.length - 1].target;
    }
    spyLinks.forEach(function (item) {
      var on = item.target === current;
      item.link.classList.toggle('is-current', on);
      if (on) item.link.setAttribute('aria-current', 'location');
      else item.link.removeAttribute('aria-current');
    });
  }

  if (spyLinks.length) {
    window.addEventListener('scroll', markSection, { passive: true });
    window.addEventListener('resize', markSection);
    markSection();
  }

  // FAQ answers open and close with a short slide and fade. Without script.js they
  // still open, just at once. The space under an answer shrinks with it, so a
  // closing answer folds all the way up instead of stopping short and snapping.
  function openAnswer(item, open, instant) {
    var answer = item.querySelector('.faq-answer');
    if (item.open === open && !item.classList.contains('is-closing')) return;
    if (instant || reduced || !answer || !answer.animate) {
      if (item.running) item.running.cancel();
      item.classList.remove('is-closing');
      item.open = open;
      return;
    }
    var box = answer.getBoundingClientRect();
    var style = getComputedStyle(answer);
    var from = item.open ? { height: box.height + 'px', paddingBottom: style.paddingBottom, opacity: style.opacity }
      : { height: '0px', paddingBottom: '0px', opacity: 0 };
    if (item.running) item.running.cancel();
    item.open = true;
    item.classList.toggle('is-closing', !open);
    var to = open
      ? { height: answer.scrollHeight + 'px', paddingBottom: getComputedStyle(answer).paddingBottom, opacity: 1 }
      : { height: '0px', paddingBottom: '0px', opacity: 0 };
    answer.style.overflow = 'hidden';
    item.running = answer.animate([from, to], { duration: 320, easing: 'cubic-bezier(0.2, 0.7, 0.2, 1)' });
    item.running.onfinish = function () {
      item.running = null;
      answer.style.overflow = '';
      item.classList.remove('is-closing');
      if (!open) item.open = false;
    };
  }

  var faqItems = document.querySelectorAll('.faq-item');
  faqItems.forEach(function (item) {
    item.querySelector('summary').addEventListener('click', function (event) {
      event.preventDefault();
      openAnswer(item, !item.open || item.classList.contains('is-closing'));
    });
  });

  // A link to a question, from the list beside it or from another page, opens that answer.
  function openFromHash() {
    var target = location.hash && document.getElementById(location.hash.slice(1));
    if (target && target.classList.contains('faq-item')) openAnswer(target, true);
  }
  if (faqItems.length) {
    openFromHash();
    window.addEventListener('hashchange', openFromHash);
    // From the list of questions the chosen answer opens and comes into view just under
    // the top bar. Other open answers stay as they are, so nothing moves under the reader.
    document.querySelectorAll('.toc a[href^="#"]').forEach(function (link) {
      link.addEventListener('click', function (event) {
        var target = document.getElementById(link.getAttribute('href').slice(1));
        if (!target || !target.classList.contains('faq-item')) return;
        event.preventDefault();
        if (history.pushState) history.pushState(null, '', '#' + target.id);
        openAnswer(target, true);
        var bar = header ? header.getBoundingClientRect().bottom : 0;
        window.scrollTo({
          top: window.scrollY + target.getBoundingClientRect().top - bar - 16,
          behavior: reduced ? 'auto' : 'smooth'
        });
      });
    });
  }

  // The green highlight moves from one goal to the next every few seconds. Each time the
  // goals come into view it starts again from the first one. It waits while the pointer or
  // keyboard focus is on the goals, or the tab is in the background.
  var goals = document.querySelectorAll('.goal');
  if (goals.length > 1 && !reduced && 'IntersectionObserver' in window) {
    var lit = 0;
    var held = false;
    var goalTimer = null;
    var goalRow = goals[0].parentNode;
    var lightGoal = function (next) {
      goals[lit].classList.remove('goal-green');
      lit = next;
      goals[lit].classList.add('goal-green');
    };
    goalRow.addEventListener('mouseenter', function () { held = true; });
    goalRow.addEventListener('mouseleave', function () { held = false; });
    goalRow.addEventListener('focusin', function () { held = true; });
    goalRow.addEventListener('focusout', function () { held = false; });
    new IntersectionObserver(function (entries) {
      var seen = entries[entries.length - 1].isIntersecting;
      clearInterval(goalTimer);
      goalTimer = null;
      if (!seen) {
        lightGoal(0);
        return;
      }
      goalTimer = setInterval(function () {
        if (held || document.hidden) return;
        lightGoal((lit + 1) % goals.length);
      }, 2800);
    }, { threshold: 0.25 }).observe(goalRow);
  }

  // Customer / Vendor switch: shows the phone as either side of the app.
  var phoneSwitch = document.querySelector('.phone-switch');
  if (phoneSwitch) {
    var showcasePhone = phoneSwitch.parentNode;
    var phone = showcasePhone.querySelector('.phone');
    var showView = function (view) {
      showcasePhone.classList.toggle('is-vendor', view === 'vendor');
      phoneSwitch.querySelectorAll('button').forEach(function (button) {
        button.setAttribute('aria-pressed', String(button.dataset.view === view));
      });
      phone.querySelectorAll('.phone-view').forEach(function (screen) {
        screen.classList.toggle('is-shown', screen.dataset.view === view);
      });
      phone.setAttribute('aria-label', phone.getAttribute('data-label-' + view));
    };
    phoneSwitch.addEventListener('click', function (event) {
      var button = event.target.closest('button');
      if (button) showView(button.dataset.view);
    });
  }

  // Scroll reveal. Once an item has appeared, its reveal classes come off so they
  // no longer slow down or cut short its hover effect.
  var items = document.querySelectorAll('.reveal');
  var revealClasses = ['reveal', 'is-visible', 'delay-1', 'delay-2', 'delay-3', 'delay-4'];

  if (reduced || !('IntersectionObserver' in window)) {
    items.forEach(function (item) { item.classList.remove.apply(item.classList, revealClasses); });
    return;
  }

  var observer = new IntersectionObserver(function (entries) {
    entries.forEach(function (entry) {
      if (!entry.isIntersecting) return;
      var item = entry.target;
      item.classList.add('is-visible');
      observer.unobserve(item);
      setTimeout(function () { item.classList.remove.apply(item.classList, revealClasses); }, 1400);
    });
  }, { threshold: 0.12 });

  items.forEach(function (item) { observer.observe(item); });
})();
