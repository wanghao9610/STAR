(function () {
  "use strict";
  var reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  /* ---------- scroll reveal (with stagger for grouped items) ---------- */
  var revealEls = document.querySelectorAll(".reveal");
  var bento = document.querySelector(".bento");
  if (bento) {
    Array.prototype.forEach.call(bento.children, function (card, i) {
      card.setAttribute("data-stagger", i * 70);
    });
  }
  if ("IntersectionObserver" in window && !reduced) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) {
          var el = e.target;
          var d = parseInt(el.getAttribute("data-stagger") || "0", 10);
          if (d > 0) {
            el.style.transitionDelay = d + "ms";
            setTimeout(function () { el.style.transitionDelay = ""; }, d + 800);
          }
          el.classList.add("visible");
          io.unobserve(el);
        }
      });
    }, { threshold: 0.12 });
    revealEls.forEach(function (el) { io.observe(el); });
  } else {
    revealEls.forEach(function (el) { el.classList.add("visible"); });
  }

  /* ---------- nav: scroll progress, condensed state, active section ---------- */
  var nav = document.querySelector("nav");
  var progress = document.querySelector(".nav-progress");
  function onScroll() {
    var st = window.scrollY || document.documentElement.scrollTop;
    var max = document.documentElement.scrollHeight - window.innerHeight;
    if (progress) progress.style.transform = "scaleX(" + (max > 0 ? Math.min(st / max, 1) : 0) + ")";
    if (nav) nav.classList.toggle("scrolled", st > 24);
  }
  window.addEventListener("scroll", onScroll, { passive: true });
  onScroll();

  var navLinks = document.querySelectorAll(".nav-links a");
  if ("IntersectionObserver" in window && navLinks.length) {
    var secObs = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) {
          navLinks.forEach(function (a) {
            a.classList.toggle("active", a.getAttribute("href") === "#" + e.target.id);
          });
        }
      });
    }, { rootMargin: "-40% 0px -55% 0px" });
    document.querySelectorAll("section[id]").forEach(function (s) { secObs.observe(s); });
  }

  /* ---------- hero stats count-up ---------- */
  if (!reduced) {
    document.querySelectorAll(".hero-stats .stat b").forEach(function (el) {
      var end = parseInt(el.textContent, 10);
      if (isNaN(end)) return;
      var t0 = null, dur = 1100;
      el.textContent = "0";
      requestAnimationFrame(function tick(t) {
        if (t0 === null) t0 = t;
        var p = Math.min((t - t0) / dur, 1);
        el.textContent = String(Math.round(end * (1 - Math.pow(1 - p, 3))));
        if (p < 1) requestAnimationFrame(tick);
      });
    });
  }

  /* ---------- card spotlight ---------- */
  if (!reduced && window.matchMedia("(pointer: fine)").matches) {
    document.querySelectorAll(".card").forEach(function (card) {
      card.addEventListener("mousemove", function (e) {
        var r = card.getBoundingClientRect();
        card.style.setProperty("--mx", (e.clientX - r.left) + "px");
        card.style.setProperty("--my", (e.clientY - r.top) + "px");
      });
    });
  }

  /* ---------- starfield + constellation ---------- */
  var canvas = document.getElementById("sky");
  var ctx = canvas.getContext("2d");
  var stars = [], meteors = [], W = 0, H = 0;
  var dpr = Math.min(window.devicePixelRatio || 1, 2);
  var running = true;

  function resize() {
    W = window.innerWidth;
    H = window.innerHeight;
    canvas.width = W * dpr;
    canvas.height = H * dpr;
    canvas.style.width = W + "px";
    canvas.style.height = H + "px";
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    seed();
    if (!running) requestAnimationFrame(function (t) { frame(t, true); });
  }

  function seed() {
    stars = [];
    var n = Math.min(260, Math.floor((W * H) / 6500));
    for (var i = 0; i < n; i++) {
      stars.push({
        x: Math.random() * W,
        y: Math.random() * H,
        r: Math.random() * 1.3 + 0.25,
        base: Math.random() * 0.5 + 0.25,
        phase: Math.random() * Math.PI * 2,
        speed: Math.random() * 0.9 + 0.35,
        hue: Math.random() < 0.16 ? "255,216,107" : (Math.random() < 0.5 ? "165,180,252" : "226,232,255")
      });
      var sd = stars[stars.length - 1];
      sd.hueDay = sd.hue === "255,216,107" ? "196,128,24" : (sd.hue === "165,180,252" ? "96,104,200" : "84,96,148");
    }
  }

  function spawnMeteor() {
    if (meteors.length > 2) return;
    meteors.push({
      x: Math.random() * W * 0.8 + W * 0.1,
      y: Math.random() * H * 0.35,
      vx: -(4 + Math.random() * 4),
      vy: 2 + Math.random() * 2,
      life: 1
    });
  }

  /* constellation: connect nearby stars with faint lines */
  function drawLinks(light) {
    var linkDist = 110;
    ctx.lineWidth = 0.5;
    for (var i = 0; i < stars.length; i++) {
      var a = stars[i];
      if (a.y > H * 0.85) continue;
      for (var j = i + 1; j < i + 6 && j < stars.length; j++) {
        var b = stars[j];
        var dx = a.x - b.x, dy = a.y - b.y;
        var d2 = dx * dx + dy * dy;
        if (d2 < linkDist * linkDist) {
          var alpha = (1 - Math.sqrt(d2) / linkDist) * 0.14;
          ctx.strokeStyle = (light ? "rgba(84,96,160," : "rgba(148,163,216,") + alpha.toFixed(3) + ")";
          ctx.beginPath();
          ctx.moveTo(a.x, a.y);
          ctx.lineTo(b.x, b.y);
          ctx.stroke();
        }
      }
    }
  }

  var last = 0;
  function frame(t, force) {
    if (running && !force) requestAnimationFrame(frame);
    if (!force && t - last < 1000 / 45) return; /* cap ~45fps */
    last = t;
    var time = t / 1000;
    var light = document.documentElement.getAttribute("data-theme") === "light";

    /* deep-space gradient backdrop (a pale morning sky in the light theme) */
    var g = ctx.createLinearGradient(0, 0, 0, H);
    g.addColorStop(0, light ? "#f5f6fb" : "#04060f");
    g.addColorStop(0.5, light ? "#eef1fa" : "#070b1a");
    g.addColorStop(1, light ? "#f5f6fb" : "#04060f");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, H);

    /* soft violet nebula glow */
    var neb = ctx.createRadialGradient(W * 0.5, H * 0.32, 0, W * 0.5, H * 0.32, Math.max(W, H) * 0.5);
    neb.addColorStop(0, light ? "rgba(255,196,92,0.12)" : "rgba(99,102,241,0.075)");
    neb.addColorStop(0.5, light ? "rgba(120,140,255,0.05)" : "rgba(76,195,255,0.03)");
    neb.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = neb;
    ctx.fillRect(0, 0, W, H);

    drawLinks(light);

    for (var i = 0; i < stars.length; i++) {
      var s = stars[i];
      var tw = reduced ? 1 : (0.55 + 0.45 * Math.sin(time * s.speed + s.phase));
      var alpha = s.base * tw * (light ? 0.7 : 1);
      var hue = light ? s.hueDay : s.hue;
      ctx.beginPath();
      ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2);
      ctx.fillStyle = "rgba(" + hue + "," + alpha.toFixed(3) + ")";
      ctx.fill();
      if (s.r > 1.15) { /* bright stars get a cross flare */
        ctx.strokeStyle = "rgba(" + hue + "," + (alpha * 0.35).toFixed(3) + ")";
        ctx.lineWidth = 0.5;
        ctx.beginPath();
        ctx.moveTo(s.x - s.r * 3.2, s.y); ctx.lineTo(s.x + s.r * 3.2, s.y);
        ctx.moveTo(s.x, s.y - s.r * 3.2); ctx.lineTo(s.x, s.y + s.r * 3.2);
        ctx.stroke();
      }
    }

    /* meteors */
    if (!reduced && Math.random() < 0.0035) spawnMeteor();
    for (var m = meteors.length - 1; m >= 0; m--) {
      var mt = meteors[m];
      mt.x += mt.vx; mt.y += mt.vy; mt.life -= 0.012;
      if (mt.life <= 0) { meteors.splice(m, 1); continue; }
      var grad = ctx.createLinearGradient(mt.x, mt.y, mt.x - mt.vx * 14, mt.y - mt.vy * 14);
      var mc = light ? "196,128,24," : "255,240,200,";
      grad.addColorStop(0, "rgba(" + mc + (0.85 * mt.life).toFixed(3) + ")");
      grad.addColorStop(1, "rgba(" + mc + "0)");
      ctx.strokeStyle = grad;
      ctx.lineWidth = 1.4;
      ctx.beginPath();
      ctx.moveTo(mt.x, mt.y);
      ctx.lineTo(mt.x - mt.vx * 14, mt.y - mt.vy * 14);
      ctx.stroke();
    }
  }

  /* ---------- theme toggle ---------- */
  var root = document.documentElement;
  var themeBtn = document.querySelector(".theme-toggle");
  var themeLabels = themeBtn
    ? [
        themeBtn.getAttribute("data-label-light") || "Switch to the light theme",
        themeBtn.getAttribute("data-label-dark") || "Switch to the dark theme"
      ]
    : ["Switch to the light theme", "Switch to the dark theme"];
  function syncThemeBtn() {
    var label = themeLabels[root.getAttribute("data-theme") === "light" ? 1 : 0];
    themeBtn.setAttribute("aria-label", label);
    themeBtn.setAttribute("title", label);
  }
  if (themeBtn) {
    syncThemeBtn();
    themeBtn.addEventListener("click", function () {
      var light = root.getAttribute("data-theme") !== "light";
      if (light) root.setAttribute("data-theme", "light"); else root.removeAttribute("data-theme");
      try { localStorage.setItem("star-family-theme", light ? "light" : "dark"); } catch (e) {}
      syncThemeBtn();
      /* the static (reduced-motion) sky has no loop, so repaint it once */
      if (!running) requestAnimationFrame(function (t) { frame(t, true); });
    });
  }

  document.addEventListener("visibilitychange", function () {
    var wasRunning = running;
    running = !document.hidden && !reduced;
    if (running && !wasRunning) requestAnimationFrame(frame);
  });

  window.addEventListener("resize", resize);
  resize();
  if (reduced) {
    /* static render: a single frame, no animation loop */
    running = false;
    requestAnimationFrame(function (t) { frame(t, true); });
  } else {
    requestAnimationFrame(frame);
  }
})();
