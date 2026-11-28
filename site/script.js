(function () {
  "use strict";
  var REPO = "joaolatczuk/essentials";
  var root = document.documentElement;
  var $ = function (s) { return document.querySelector(s); };

  document.getElementById("year").textContent = new Date().getFullYear();

  var reduce = matchMedia("(prefers-reduced-motion: reduce)");
  var sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };

  // Tema (mesma chave do portfólio). Onde há View Transitions, o tema novo
  // se abre num círculo a partir do botão.
  $("#theme").addEventListener("click", function (ev) {
    var light = root.dataset.theme !== "light";
    function apply() {
      if (light) root.dataset.theme = "light"; else delete root.dataset.theme;
      try { localStorage.setItem("theme", light ? "light" : "dark"); } catch (e) { }
    }
    if (!document.startViewTransition || reduce.matches) return apply();
    var b = ev.currentTarget.getBoundingClientRect();
    var x = b.left + b.width / 2, y = b.top + b.height / 2;
    var r = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
    document.startViewTransition(apply).ready.then(function () {
      root.animate(
        { clipPath: ["circle(0px at " + x + "px " + y + "px)", "circle(" + r + "px at " + x + "px " + y + "px)"] },
        { duration: 550, easing: "cubic-bezier(.77, 0, .175, 1)", pseudoElement: "::view-transition-new(root)" }
      );
    });
  });

  // Entrada ao rolar. O que aparece junto entra em cascata (60ms entre cada).
  var items = document.querySelectorAll(".reveal");
  if ("IntersectionObserver" in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.filter(function (e) { return e.isIntersecting; })
        .forEach(function (e, k) {
          e.target.style.setProperty("--d", Math.min(k, 6) * 60 + "ms");
          e.target.classList.add("in");
          io.unobserve(e.target);
        });
    }, { rootMargin: "0px 0px -8% 0px" });
    items.forEach(function (el) { io.observe(el); });
  } else {
    items.forEach(function (el) { el.classList.add("in"); });
  }

  // Rolagem: mesmo efeito do CSS (sd-rise/glow/exit) para quem não tem
  // animation-timeline. Calcula o progresso de cada elemento na tela a cada quadro de rolagem.
  if (!reduce.matches && !(window.CSS && CSS.supports("animation-timeline: view()"))) {
    root.classList.add("sd-js");
    var clamp = function (v) { return v < 0 ? 0 : v > 1 ? 1 : v; };
    var ticking = false;
    var paint = function () {
      ticking = false;
      var vh = innerHeight;
      // consulta a cada quadro: as caixas do catálogo são criadas depois
      document.querySelectorAll("[data-sd]").forEach(function (el) {
        var r = el.getBoundingClientRect(), s = el.style;
        var kind = el.dataset.sd;
        var out = clamp(-r.top / r.height);           // saída (range: exit)
        if (kind === "glow") {
          var g = clamp((vh - r.top) / (.45 * (vh + r.height)));
          s.opacity = g; s.scale = .6 + .4 * g;
          return;
        }
        // entrada (entry 0% → cover 32%); "exit" puro não tem entrada
        var p = kind === "exit" ? 1 : clamp((vh - r.top) / (.32 * (vh + r.height)));
        if (kind === "exit" && out === 0) {
          // fora da saída não mexe no estilo, para não atrapalhar o .reveal
          s.opacity = s.filter = s.translate = s.scale = "";
          return;
        }
        var side = innerWidth > 980 ? (kind === "left" ? -1 : kind === "right" ? 1 : 0) : 0;
        var x = side * 90 * (1 - p);
        var y = (side ? 0 : 70 * (1 - p)) - 48 * out;
        s.opacity = (.35 + .65 * p) * (1 - out);
        s.translate = x + "px " + y + "px";
        s.scale = (.94 + .06 * p) * (1 - .03 * out);
        s.filter = out ? "blur(" + 6 * out + "px)" : "";
      });
    };
    var onScroll = function () { if (!ticking) { ticking = true; requestAnimationFrame(paint); } };
    addEventListener("scroll", onScroll, { passive: true });
    addEventListener("resize", onScroll);
    paint();
  }

  if ("IntersectionObserver" in window) {
    var statsIo = new IntersectionObserver(function (e) {
      if (e[0].isIntersecting) { statsIo.disconnect(); countUp(e[0].target); }
    }, { rootMargin: "0px 0px -10% 0px" });
    statsIo.observe($(".stats"));
  }

  // Números contam até o valor quando a faixa aparece
  var catalogReady;
  var catalogLoaded = new Promise(function (r) { catalogReady = r; });
  function countUp(box) {
    if (reduce.matches) return;
    catalogLoaded.then(function () {
      box.querySelectorAll("strong").forEach(function (el) {
        var to = parseInt(el.textContent, 10);
        if (!to) return;
        var t0 = performance.now(), dur = 900;
        (function tick(now) {
          var p = Math.min(1, (now - t0) / dur);
          el.textContent = Math.round(to * (1 - Math.pow(1 - p, 3)));
          if (p < 1) requestAnimationFrame(tick);
        })(t0);
      });
    });
  }

  // Link direto para o instalador da última versão
  fetch("https://api.github.com/repos/" + REPO + "/releases/latest")
    .then(function (r) { return r.ok ? r.json() : Promise.reject(r.status); })
    .then(function (rel) {
      var asset = (rel.assets || []).find(function (a) { return /setup.*\.exe$/i.test(a.name); });
      if (!asset) return;
      document.querySelectorAll(".download-link").forEach(function (a) { a.href = asset.browser_download_url; });
      var mb = (asset.size / 1048576).toFixed(1).replace(".", ",");
      var date = new Date(rel.published_at).toLocaleDateString("pt-BR", { day: "2-digit", month: "short", year: "numeric" });
      var text = "Versão " + rel.tag_name.replace(/^v/, "") + " · " + mb + " MB · " + date;
      $("#release-meta").textContent = text;
      $(".release-meta-2").textContent = text;
    })
    .catch(function () { /* mantém o link para a página de releases */ });

  // Catálogo a partir do apps.json
  function load(urls) {
    return fetch(urls[0]).then(function (r) {
      if (!r.ok) throw r.status;
      return r.json();
    }).catch(function (e) {
      if (urls.length > 1) return load(urls.slice(1));
      throw e;
    });
  }

  var catalog = $("#catalog");
  var q = $("#q");
  var count = $("#count");
  var total = 0;

  load(["apps.json", "../apps.json", "https://raw.githubusercontent.com/" + REPO + "/main/apps.json"])
    .then(render)
    .catch(function (e) {
      console.error(e);
      catalog.innerHTML = '<p class="muted">Não deu para carregar a lista agora. Veja o <a href="https://github.com/' + REPO + '/blob/main/apps.json">apps.json no GitHub</a>.</p>';
    })
    .then(function () { catalogReady(); });

  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  }

  function render(data) {
    var cats = data.categorias || [];
    catalog.innerHTML = "";
    cats.forEach(function (c) {
      var box = el("div", "cat");
      box.dataset.sd = "exit";
      var h = el("h3", null, c.nome);
      h.appendChild(el("span", null, String(c.apps.length)));
      box.appendChild(h);
      var ul = el("ul");
      c.apps.forEach(function (a) {
        total++;
        var li = el("li");
        li.dataset.id = a.id || "";
        li.dataset.q = (a.nome + " " + (a.id || "")).toLowerCase();
        li.appendChild(document.createTextNode(a.nome));
        if (a.recomendado) li.appendChild(el("span", "star", "★"));
        if (a.source === "msstore") li.appendChild(el("span", "src", "Store"));
        ul.appendChild(li);
      });
      box.appendChild(ul);
      catBoxes.push(box);
    });
    layout();
    var cols = colCount();
    window.addEventListener("resize", function () {
      if (colCount() !== cols) { cols = colCount(); layout(); }
    });

    $("#n-apps").textContent = total;
    $("#n-cats").textContent = cats.length;
    count.textContent = total + " programas";

    var pbox = $("#profiles");
    (data.perfis || []).forEach(function (p) {
      var b = el("button", "profile");
      b.type = "button";
      b.setAttribute("aria-pressed", "false");
      b.appendChild(el("strong", null, p.nome));
      b.appendChild(el("span", null, p.descricao || ""));
      b.appendChild(el("small", null, p.apps.length + " programas"));
      b.addEventListener("click", function () {
        var on = b.getAttribute("aria-pressed") !== "true";
        pbox.querySelectorAll(".profile").forEach(function (x) { x.setAttribute("aria-pressed", "false"); });
        b.setAttribute("aria-pressed", String(on));
        q.value = "";
        highlight(on ? function (li) { return p.apps.indexOf(li.dataset.id) !== -1; } : null,
          on ? p.apps.length + " no perfil " + p.nome : null);
      });
      pbox.appendChild(b);
    });
  }

  // Distribui as categorias em colunas de altura parecida (cada uma vai para
  // a coluna mais curta) e estica a última caixa de cada coluna, para todas
  // terminarem na mesma linha.
  var catBoxes = [];
  function colCount() { return innerWidth >= 980 ? 3 : innerWidth >= 640 ? 2 : 1; }
  function layout() {
    var n = colCount();
    var cols = [], heights = [];
    for (var i = 0; i < n; i++) { cols.push(el("div", "cat-col")); heights.push(0); }
    catBoxes.forEach(function (box) {
      box.classList.remove("last");
      if (box.classList.contains("hidden")) return;
      var k = heights.indexOf(Math.min.apply(null, heights));
      cols[k].appendChild(box);
      heights[k] += box.querySelectorAll("li").length + 3; // +3 ≈ título e margens
    });
    catalog.innerHTML = "";
    cols.forEach(function (c) {
      if (c.lastChild) c.lastChild.classList.add("last");
      catalog.appendChild(c);
    });
  }

  function highlight(test, label) {
    var hits = 0;
    catBoxes.forEach(function (cat) {
      var any = false;
      cat.querySelectorAll("li").forEach(function (li) {
        var hit = !!test && test(li);
        li.classList.toggle("hit", hit);
        if (hit) { any = true; hits++; }
      });
      cat.classList.toggle("hidden", !!test && !any && q.value !== "" );
    });
    layout();
    catalog.classList.toggle("filtering", !!test);
    count.textContent = test ? (label || hits + " de " + total) : total + " programas";
  }

  q.addEventListener("input", function () {
    $("#profiles").querySelectorAll(".profile").forEach(function (x) { x.setAttribute("aria-pressed", "false"); });
    var s = q.value.trim().toLowerCase();
    highlight(s ? function (li) { return li.dataset.q.indexOf(s) !== -1; } : null);
  });

  // Dúvidas: abre e fecha deslizando. Anima a altura de um invólucro em volta
  // da resposta; se clicar de novo no meio, continua da altura atual.
  document.querySelectorAll(".faq details").forEach(function (d) {
    var summary = d.querySelector("summary");
    var body = el("div", "faq-body");
    while (summary.nextSibling) body.appendChild(summary.nextSibling);
    d.appendChild(body);
    var anim = null;

    summary.addEventListener("click", function (ev) {
      if (!body.animate || reduce.matches) return; // comportamento nativo
      ev.preventDefault();
      // fechado, o Chrome ainda mede o conteúdo oculto com altura cheia: parte de 0
      var from = d.open ? body.getBoundingClientRect().height : 0;
      if (anim) anim.cancel();
      var opening = !d.open || d.classList.contains("closing");
      d.classList.toggle("closing", !opening);
      d.open = true;
      var to = opening ? body.scrollHeight : 0;
      anim = body.animate(
        [{ height: from + "px", opacity: opening ? Math.min(1, from / (to || 1)) : 1 },
         { height: to + "px", opacity: opening ? 1 : 0 }],
        { duration: opening ? 320 : 240, easing: "cubic-bezier(.23, 1, .32, 1)" }
      );
      anim.onfinish = function () {
        anim = null;
        if (!opening) { d.open = false; d.classList.remove("closing"); }
      };
    });
  });

  // Janela de prévia: encena o uso real em loop. Escolhe o perfil Básico,
  // marca os programas, clica em Instalar e instala um por um.
  // Só roda com a janela na tela e a aba visível; com "menos movimento", fica parada.
  var win = $(".window");
  var onScreen = false;
  if ("IntersectionObserver" in window) {
    new IntersectionObserver(function (e) { onScreen = e[0].isIntersecting; }).observe(win);
  }
  function whenVisible() {
    return (onScreen && !document.hidden) ? Promise.resolve() : sleep(400).then(whenVisible);
  }
  function press(el) {
    el.classList.add("press");
    setTimeout(function () { el.classList.remove("press"); }, 140);
  }
  function status(st, cls, text) {
    st.className = "st" + (cls ? " " + cls : "");
    st.textContent = text;
    if (text && st.animate) {
      st.animate([{ opacity: 0, transform: "translateY(3px)" }, { opacity: 1, transform: "none" }],
        { duration: 220, easing: "cubic-bezier(.23, 1, .32, 1)" });
    }
  }

  async function demo() {
    var chip = $("#win-chip"), btn = $("#win-btn"), bar = $("#win-bar");
    var rows = Array.prototype.slice.call(document.querySelectorAll("#win-list [data-pick]"));
    await sleep(1800); // deixa a entrada do topo terminar
    for (;;) {
      await whenVisible();
      // recomeça do zero
      chip.classList.remove("on");
      rows.forEach(function (r) { r.querySelector(".ck").classList.remove("on"); status(r.querySelector(".st"), "", ""); });
      bar.style.transform = "scaleX(0)";
      btn.textContent = "Instalar 0";
      await sleep(900);

      press(chip); chip.classList.add("on");
      await sleep(260);
      for (var i = 0; i < rows.length; i++) {
        rows[i].querySelector(".ck").classList.add("on");
        btn.textContent = "Instalar " + (i + 1);
        await sleep(120);
      }
      await sleep(800);

      press(btn); btn.textContent = "Instalando";
      for (var k = 0; k < rows.length; k++) {
        var st = rows[k].querySelector(".st");
        rows[k].classList.add("busy");
        status(st, "run", "instalando");
        await sleep(850 + Math.random() * 500);
        rows[k].classList.remove("busy");
        status(st, "done", "✓ instalado");
        bar.style.transform = "scaleX(" + (k + 1) / rows.length + ")";
      }
      await sleep(400);
      btn.textContent = "Pronto ✓";
      await sleep(3200);
    }
  }
  if (!reduce.matches && win.animate) demo();
})();
