/* Capsule du bouton clair / sombre, commune à tous les sites Titelive */
(function(){if(document.getElementById("ct-js"))return;var b=(document.currentScript&&document.currentScript.src||"").replace(/[^\/]*$/,"");var s=document.createElement("script");s.id="ct-js";s.src=b+"capsule-theme.js?v=3";s.defer=true;(document.head||document.documentElement).appendChild(s)})();
/* RetroRevente : thème clair/sombre, barre de lecture, retour en haut, apparitions et micro-interactions. */
(function () {
  var d = document, html = d.documentElement, calme = matchMedia("(prefers-reduced-motion: reduce)").matches || html.classList.contains("sans-anim");
  var sys = matchMedia("(prefers-color-scheme: dark)");
  function lu() { try { return localStorage.getItem("rr-theme"); } catch (e) { return null; } }
  function applique(t) { html.setAttribute("data-theme", t); var m = d.querySelector('meta[name="theme-color"]'); if (m) m.content = t === "dark" ? "#141414" : "#1F1235"; }
  applique(lu() || (sys.matches ? "dark" : "light"));
  sys.addEventListener && sys.addEventListener("change", function (e) { if (!lu()) applique(e.matches ? "dark" : "light"); });

  function pret(f) { d.readyState === "loading" ? d.addEventListener("DOMContentLoaded", f) : f(); }
  pret(function () {
    var b = d.body;

    /* sélecteur d'apparence : Automatique / Clair / Sombre, trois icônes */
    var MODES = [["auto", "Apparence automatique (suit le système)", '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="12" rx="2.5"/><path d="M8 20h8M12 16v4"/></svg>'],
      ["light", "Apparence claire", '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M5.3 18.7l1.6-1.6M17.1 6.9l1.6-1.6"/></svg>'],
      ["dark", "Apparence sombre", '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M20.2 14.6A8.4 8.4 0 0 1 9.4 3.8a8.4 8.4 0 1 0 10.8 10.8z"/></svg>']];
    var tb = d.createElement("div");
    tb.className = "theme-bt"; tb.setAttribute("role", "radiogroup"); tb.setAttribute("aria-label", "Apparence");
    tb.innerHTML = '<span class="curseur-theme" aria-hidden="true"></span>' + MODES.map(function (m) { return '<button type="button" role="radio" data-mode="' + m[0] + '" aria-label="' + m[1] + '" title="' + m[1] + '">' + m[2] + '</button>'; }).join("");
    function etiq() { var m = lu() || "auto", i = 0; tb.querySelectorAll("button").forEach(function (x, k) { var on = x.dataset.mode === m; if (on) i = k; x.setAttribute("aria-checked", String(on)); x.tabIndex = on ? 0 : -1; }); tb.style.setProperty("--i", i); }
    window.rrTheme = function (m) {
      if (!calme) { html.classList.add("theme-anim"); setTimeout(function () { html.classList.remove("theme-anim"); }, 500); }
      try { m === "auto" ? localStorage.removeItem("rr-theme") : localStorage.setItem("rr-theme", m); } catch (e) {}
      applique(m === "auto" ? (sys.matches ? "dark" : "light") : m); etiq();
    };
    etiq();
    tb.addEventListener("click", function (e) { var x = e.target.closest("button"); if (x) window.rrTheme(x.dataset.mode); });
    tb.addEventListener("keydown", function (e) {
      var l = [].slice.call(tb.querySelectorAll("button")), i = l.indexOf(d.activeElement), n = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
      if (!n || i < 0) return; e.preventDefault(); var c = l[(i + n + 3) % 3]; c.focus(); window.rrTheme(c.dataset.mode);
    });
    var place = d.querySelector("[data-theme-ici]");
    if (place) place.parentNode.insertBefore(tb, place);
    else { var hd = d.querySelector(".ed-menu .wrap, .barre .wrap"); if (hd) { var dern = hd.querySelector(":scope > .btn"); dern ? hd.insertBefore(tb, dern) : hd.appendChild(tb); } }

    /* recherche ⌘K (site public ; l'appli a sa propre recherche) */
    rrRecherche(tb);

    /* menu : burger, fond au défilement, page courante */
    var nav = d.getElementById("nav");
    if (nav) {
      var bg = nav.querySelector(".burger");
      function ferme() { nav.classList.remove("ouvert"); html.classList.remove("menu-ouvert"); bg && bg.setAttribute("aria-expanded", "false"); bg && bg.setAttribute("aria-label", "Ouvrir le menu"); }
      bg && bg.addEventListener("click", function () { var o = !nav.classList.contains("ouvert"); nav.classList.toggle("ouvert", o); html.classList.toggle("menu-ouvert", o); bg.setAttribute("aria-expanded", String(o)); bg.setAttribute("aria-label", o ? "Fermer le menu" : "Ouvrir le menu"); });
      nav.querySelectorAll(".nav-liens a").forEach(function (a) { a.addEventListener("click", ferme); var h = a.getAttribute("href"); if (h && h.charAt(0) === "/" && h.indexOf("#") < 0 && h.length > 1 && location.pathname.indexOf(h) === 0) a.setAttribute("aria-current", "page"); });
      d.addEventListener("keydown", function (e) { if (e.key === "Escape") ferme(); });
      addEventListener("resize", function () { if (innerWidth > 1180) ferme(); });
      if (nav.classList.contains("flottant")) { var colle = function () { nav.classList.toggle("colle", scrollY > 20); }; colle(); addEventListener("scroll", colle, { passive: true }); }
    }

    /* connecté : le lien « Connexion » devient le pseudo (et l'avatar) */
    var lienCx = d.querySelector('.nav-liens a[href="/app/"]:not(.nav-co)');
    if (lienCx) lienCx.classList.add("nav-compte");
    window.rrMoi = function (m) {
      if (!m) return;
      // la formule change l'habillage (badge, touches dorées ou holographiques) : voir « Habillage selon la formule » dans rr.css
      var fid = (m.formule && m.formule.id) || "gratuit"; d.documentElement.setAttribute("data-formule", fid); try { localStorage.setItem("rr-formule", fid); } catch (e) {}
      // Collectionneur : couleur du site choisie dans Mon compte (vide = l'or de la formule)
      var te = fid === "collectionneur" && /^(anis|menthe|lilas)$/.test(m.teinte || "") ? m.teinte : "";
      if (te) d.documentElement.setAttribute("data-teinte", te); else d.documentElement.removeAttribute("data-teinte");
      try { te ? localStorage.setItem("rr-teinte", te) : localStorage.removeItem("rr-teinte"); } catch (e) {}
      if (!lienCx) return;
      var nom = m.nom || "Mon compte", av = d.createElement("span");
      av.className = "av-mini"; av.setAttribute("aria-hidden", "true");
      if (m.avatar) av.style.backgroundImage = "url(" + m.avatar + ")"; else av.textContent = nom.charAt(0).toUpperCase(); if (window.RR_NIV) av.dataset.niv = window.RR_NIV;
      lienCx.innerHTML = ""; lienCx.appendChild(av); var t = d.createElement("span"); t.textContent = nom; lienCx.appendChild(t);
      if (fid !== "gratuit") { var bd = d.createElement("span"); bd.className = "badge-formule"; bd.textContent = { vendeur: "Vendeur", collectionneur: "Collectionneur", pass: "Pass" }[fid] || ""; lienCx.appendChild(bd); }
      lienCx.classList.add("nav-moi"); lienCx.href = "/app/?compte"; lienCx.title = "Mon compte";
      var cta = d.querySelectorAll(".nav-cta, .nav-cta-court");
      cta.forEach(function (c) { c.href = "/app/"; var s = c.querySelector("span"); if (s) s.textContent = "Mes articles"; else c.lastChild.textContent = "Mes articles"; });
    };
    if (/(?:^|;\s*)rr_co=1/.test(d.cookie) && !d.getElementById("app-rr")) {
      fetch("/api/moi", { credentials: "same-origin", cache: "no-store" }).then(function (r) { return r.ok ? r.json() : null; }).then(window.rrMoi).catch(function () {});
    }

    /* listes déroulantes au design du site (la liste native reste en dessous pour la valeur et les événements) */
    var esc = function (t) { return String(t).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); };
    var VAL = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value"), IDX = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "selectedIndex");
    function habille(sel) {
      if (sel.dataset.habille || sel.multiple) return; sel.dataset.habille = "1";
      var w = d.createElement("div"); w.className = "choix"; sel.parentNode.insertBefore(w, sel); w.appendChild(sel); sel.classList.add("choix-natif"); sel.tabIndex = -1;
      var lab = sel.closest("label"), nom = lab ? lab.firstChild.textContent.trim() : (sel.getAttribute("aria-label") || "Choisir");
      var b = d.createElement("button"); b.type = "button"; b.className = "choix-bt"; b.setAttribute("aria-haspopup", "listbox"); b.setAttribute("aria-expanded", "false");
      var ul = d.createElement("ul"); ul.className = "choix-liste"; ul.setAttribute("role", "listbox"); ul.setAttribute("aria-label", nom); ul.tabIndex = -1;
      w.appendChild(b); w.appendChild(ul);
      function lib() { var o = sel.options[IDX.get.call(sel)]; b.innerHTML = '<span>' + esc(o ? o.text : "") + '</span><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>'; b.setAttribute("aria-label", nom + " : " + (o ? o.text : "")); }
      function items() { return [].slice.call(ul.children); }
      function ouvre() {
        var cur = IDX.get.call(sel);
        ul.innerHTML = [].map.call(sel.options, function (o, i) { return '<li role="option" tabindex="-1" data-i="' + i + '" aria-selected="' + (i === cur) + '">' + esc(o.text) + '</li>'; }).join("");
        var r = b.getBoundingClientRect(); w.classList.toggle("haut", innerHeight - r.bottom < 280 && r.top > innerHeight - r.bottom);
        w.classList.add("ouvert"); b.setAttribute("aria-expanded", "true");
        var li = ul.children[Math.max(0, cur)]; li && li.focus({ preventScroll: true }); li && li.scrollIntoView({ block: "nearest" });
      }
      function ferme(f) { w.classList.remove("ouvert"); b.setAttribute("aria-expanded", "false"); if (f) b.focus(); }
      function choisit(i) { if (IDX.get.call(sel) !== i) { IDX.set.call(sel, i); sel.dispatchEvent(new Event("input", { bubbles: true })); sel.dispatchEvent(new Event("change", { bubbles: true })); } lib(); ferme(true); }
      b.addEventListener("click", function () { w.classList.contains("ouvert") ? ferme(false) : ouvre(); });
      b.addEventListener("keydown", function (e) { if (["ArrowDown", "ArrowUp", "Enter", " "].indexOf(e.key) >= 0) { e.preventDefault(); ouvre(); } });
      ul.addEventListener("click", function (e) { var li = e.target.closest("li"); if (li) choisit(+li.dataset.i); });
      ul.addEventListener("keydown", function (e) {
        var l = items(), i = l.indexOf(d.activeElement);
        if (e.key === "ArrowDown") { e.preventDefault(); (l[i + 1] || l[i]).focus(); }
        else if (e.key === "ArrowUp") { e.preventDefault(); (l[i - 1] || l[i]).focus(); }
        else if (e.key === "Home") { e.preventDefault(); l[0].focus(); } else if (e.key === "End") { e.preventDefault(); l[l.length - 1].focus(); }
        else if (e.key === "Enter" || e.key === " ") { e.preventDefault(); if (i >= 0) choisit(i); }
        else if (e.key === "Escape") { e.preventDefault(); ferme(true); } else if (e.key === "Tab") ferme(false);
        else if (e.key.length === 1) { var k = e.key.toLowerCase(), t = l.filter(function (x) { return x.textContent.trim().toLowerCase().indexOf(k) === 0; })[0]; t && t.focus(); }
      });
      d.addEventListener("pointerdown", function (e) { if (!w.contains(e.target)) ferme(false); });
      Object.defineProperty(sel, "value", { configurable: true, get: function () { return VAL.get.call(sel); }, set: function (v) { VAL.set.call(sel, v); lib(); } });
      Object.defineProperty(sel, "selectedIndex", { configurable: true, get: function () { return IDX.get.call(sel); }, set: function (v) { IDX.set.call(sel, v); lib(); } });
      lib();
    }
    d.querySelectorAll("select").forEach(habille);

    /* barre de lecture + retour en haut */
    var barre = d.createElement("div"); barre.className = "lecture"; barre.setAttribute("aria-hidden", "true"); b.appendChild(barre);
    var haut = d.createElement("button"); haut.type = "button"; haut.className = "vers-haut"; haut.setAttribute("aria-label", "Revenir en haut de la page");
    haut.innerHTML = '<svg class="anneau" viewBox="0 0 54 54" aria-hidden="true"><circle cx="27" cy="27" r="25" pathLength="100" stroke-dasharray="100" stroke-dashoffset="100"/></svg><svg class="fleche" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 19V5M5.5 11.5L12 5l6.5 6.5"/></svg>';
    b.appendChild(haut);
    var anneau = haut.querySelector("circle");
    haut.addEventListener("click", function () { scrollTo({ top: 0, behavior: calme ? "auto" : "smooth" }); });
    var att = false;
    function maj() {
      att = false;
      var max = html.scrollHeight - innerHeight, p = max > 0 ? Math.min(1, scrollY / max) : 0;
      barre.style.transform = "scaleX(" + p + ")";
      anneau.setAttribute("stroke-dashoffset", String(100 - p * 100));
      haut.classList.toggle("on", scrollY > innerHeight * .8);
    }
    addEventListener("scroll", function () { if (!att) { att = true; requestAnimationFrame(maj); } }, { passive: true });
    addEventListener("resize", maj); maj();

    /* apparitions : pages éditoriales automatiquement */
    d.querySelectorAll("article.ed > *:not(.fil), .liste-g > li, .legal > *").forEach(function (e) { if (!e.classList.contains("rv")) e.classList.add("rv"); });
    /* titres mot à mot */
    d.querySelectorAll("[data-mots]").forEach(function (h) {
      var i = 0;
      (function decoupe(n) {
        [].slice.call(n.childNodes).forEach(function (c) {
          if (c.nodeType === 3) {
            var f = d.createDocumentFragment();
            c.textContent.split(/(\s+)/).forEach(function (w) {
              if (!w) return;
              if (/^\s+$/.test(w)) { f.appendChild(d.createTextNode(w)); return; }
              var s = d.createElement("span"); s.className = "m"; s.textContent = w; s.style.transitionDelay = (i++ * 70) + "ms"; f.appendChild(s);
            });
            n.replaceChild(f, c);
          } else if (c.nodeType === 1) decoupe(c);
        });
      })(h);
      h.classList.add("mots");
    });
    var els = d.querySelectorAll(".rv, .mots");
    if ("IntersectionObserver" in window && !calme) {
      var io = new IntersectionObserver(function (es) {
        es.forEach(function (e) { if (e.isIntersecting) { e.target.classList.add("vu"); io.unobserve(e.target); } });
      }, { rootMargin: "0px 0px -8% 0px" });
      var prec = null, k = 0;
      els.forEach(function (e) { if (e.parentNode === prec) k++; else { k = 0; prec = e.parentNode; } if (!e.style.transitionDelay) e.style.transitionDelay = Math.min(k, 5) * 80 + "ms"; io.observe(e); });
    } else els.forEach(function (e) { e.classList.add("vu"); });

    /* compteurs */
    d.querySelectorAll("[data-compte]").forEach(function (el) {
      var fin = parseFloat(el.getAttribute("data-compte")), suf = el.getAttribute("data-suffixe") || "";
      if (calme || !("IntersectionObserver" in window)) return;
      var n = el.firstChild; if (!n || n.nodeType !== 3) return;
      n.textContent = "0";
      var o = new IntersectionObserver(function (es) {
        if (!es[0].isIntersecting) return; o.disconnect();
        var t0 = performance.now(), dur = 1200;
        (function pas(t) { var p = Math.min(1, (t - t0) / dur), e = 1 - Math.pow(1 - p, 3); n.textContent = Math.round(fin * e) + suf; if (p < 1) requestAnimationFrame(pas); })(t0);
      }, { threshold: .6 });
      o.observe(el);
    });

    if (calme) return;
    var fin = matchMedia("(hover: hover) and (pointer: fine)").matches;

    /* onde au clic sur les boutons */
    d.addEventListener("pointerdown", function (e) {
      var bt = e.target.closest && e.target.closest(".btn"); if (!bt || bt.disabled) return;
      var r = bt.getBoundingClientRect(), t = Math.max(r.width, r.height) * 2.2, o = d.createElement("span");
      o.className = "onde"; o.style.width = o.style.height = t + "px"; o.style.left = (e.clientX - r.left - t / 2) + "px"; o.style.top = (e.clientY - r.top - t / 2) + "px";
      bt.appendChild(o); setTimeout(function () { o.remove(); }, 650);
    });
    if (!fin) return;

    /* lueur qui suit la souris */
    d.querySelectorAll(".lueur").forEach(function (c) {
      c.addEventListener("pointermove", function (e) { var r = c.getBoundingClientRect(); c.style.setProperty("--mx", (e.clientX - r.left) + "px"); c.style.setProperty("--my", (e.clientY - r.top) + "px"); });
    });
    /* inclinaison 3D légère */
    d.querySelectorAll(".incline").forEach(function (c) {
      // le cadre est mesuré une seule fois à l'entrée : la carte inclinée ne doit pas « fuir » sous la souris (sinon le survol clignote)
      var r = null, raf = 0, px = 0, py = 0;
      c.addEventListener("pointerenter", function () { c.style.transform = ""; r = c.getBoundingClientRect(); c.style.transition = "transform .25s ease-out"; });
      c.addEventListener("pointermove", function (e) {
        if (!r) r = c.getBoundingClientRect(); px = (e.clientX - r.left) / r.width - .5; py = (e.clientY - r.top) / r.height - .5;
        if (!raf) raf = requestAnimationFrame(function () { raf = 0; c.style.transform = "perspective(1200px) rotateX(" + (-py * 3) + "deg) rotateY(" + (px * 4) + "deg)"; });
      });
      c.addEventListener("pointerleave", function () { r = null; if (raf) { cancelAnimationFrame(raf); raf = 0; } c.style.transition = "transform .6s cubic-bezier(.2,.8,.2,1)"; c.style.transform = ""; });
    });
    /* boutons aimantés */
    d.querySelectorAll(".aimant").forEach(function (bt) {
      bt.addEventListener("pointermove", function (e) { var r = bt.getBoundingClientRect(); bt.style.transform = "translate(" + ((e.clientX - r.left - r.width / 2) * .18) + "px," + ((e.clientY - r.top - r.height / 2) * .28) + "px)"; });
      bt.addEventListener("pointerleave", function () { bt.style.transform = ""; });
    });
  });

  // lueurs vertes en fond : ajoutées aux grandes sections et au pied de page
  (function(){// accueil : une couche par grande section (toute la largeur) ; autres pages et appli : une seule couche fixe derrière la page, sans bord visible
    if(!document.querySelector(".heros")){if(document.querySelector("body > .lueurs"))return;var f=document.createElement("div");f.className="lueurs fixe";f.setAttribute("aria-hidden","true");f.innerHTML="<i></i><i></i><i></i>";
      if(document.documentElement.getAttribute("data-theme")!=="dark")f.classList.add("clair-f");document.body.insertBefore(f,document.body.firstChild);return}
    var hotes=document.querySelectorAll("main > section, main > .s, .pied-site");
    hotes.forEach(function(h){if(h.querySelector(":scope > .lueurs"))return;var cs=getComputedStyle(h);if(cs.position==="static")h.style.position="relative";h.classList.add("a-lueurs");
      var m=(cs.backgroundColor||"").match(/[\d.]+/g),opaque=m&&(m[3]===undefined||+m[3]>.5);if(opaque?(+m[0]+ +m[1]+ +m[2])>480:document.documentElement.getAttribute("data-theme")!=="dark")h.classList.add("clair-l");
      var l=document.createElement("div");l.className="lueurs";l.setAttribute("aria-hidden","true");l.innerHTML="<i></i><i></i><i></i>";h.insertBefore(l,h.firstChild)})})();

  // Mise en gras automatique des mots importants d'un texte (prix, états, contenu, méthode…) : le texte est échappé d'abord.
  window.rrGras = function (t) {
    var e = String(t || "").replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; });
    var mots = "jeu en loose|en loose|loose|complet en boîte|complet|CIB|en boîte|sans notice|avec notice|boîte et notice|PAL(?: EUR| FRA| française)?|NTSC(?:-[JU])?|médiane|moyenne|ventes? conclues?|dernières ventes|testée?s?|fonctionne(?: parfaitement)?|sauvegarde OK|très bon état|bon état|état neuf|comme neuf|étiquette (?:propre|nette|lisible)|rayures?|défauts?|remise en main propre|envoi soigné|négociation";
    e = e.replace(/(\d[\d\s\u202f.,]*\s?(?:€|\$|%))/g, "<strong>$1</strong>");
    e = e.replace(new RegExp("(^|[^\\wÀ-ÿ>])(" + mots + ")(?![\\wÀ-ÿ])", "gi"), "$1<strong>$2</strong>");
    return e;
  };

  /* ---------- palette de recherche ⌘K ---------- */
  function rrRecherche(apres) {
    var mac = /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent), raccourci = mac ? "⌘K" : "Ctrl K";
    var loupe = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/></svg>';
    var bt = d.createElement("button"); bt.type = "button"; bt.className = "nav-cherche"; bt.setAttribute("aria-label", "Rechercher (" + raccourci + ")"); bt.title = "Rechercher (" + raccourci + ")";
    bt.innerHTML = loupe + '<span>Rechercher</span><kbd>' + raccourci + '</kbd>';
    if (apres && apres.parentNode) apres.parentNode.insertBefore(bt, apres);
    var dlg = d.createElement("div"); dlg.className = "cmdk"; dlg.hidden = true;
    dlg.innerHTML = '<div class="cmdk-fond" data-ferme></div><div class="cmdk-boite" role="dialog" aria-modal="true" aria-label="Rechercher sur le site"><label class="cmdk-champ">' + loupe + '<input type="search" placeholder="' + (d.getElementById("app-rr") ? "Rechercher un article, une rubrique…" : "Rechercher une page, une question, un tarif…") + '" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="true" aria-controls="cmdkListe" aria-autocomplete="list"><kbd>Échap</kbd></label><ul class="cmdk-liste" id="cmdkListe" role="listbox"></ul><p class="cmdk-pied"><span><kbd>↑</kbd><kbd>↓</kbd> naviguer</span><span><kbd>Entrée</kbd> ouvrir</span><span><kbd>' + raccourci + '</kbd> ouvrir ou fermer</span></p></div>';
    d.body.appendChild(dlg);
    var champ = dlg.querySelector("input"), liste = dlg.querySelector("ul"), sel = 0, res = [], dernier = null;
    var norm = function (t) { return String(t || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, ""); };
    var ICO = { page: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4"/>', section: '<path d="M4 6h16M4 12h16M4 18h10"/>', question: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9a2.6 2.6 0 0 1 5 1c0 1.8-2.5 2-2.5 3.5M12 17h.01"/>', action: '<path d="M13 3 5 13.5h6L10 21l8-10.5h-6z"/>' };
    function index() {
      var L = [], vus = {};
      function aj(t, g, type, f, mots) { t = (t || "").replace(/\s+/g, " ").trim(); if (!t || vus[t + g]) return; vus[t + g] = 1; L.push({ t: t, g: g, type: type, f: f, n: norm(t + " " + (mots || "")) }); }
      if (window.rrRechercheExtra) try { window.rrRechercheExtra().forEach(function (x) { aj(x.t, x.g, x.type || "page", x.f, x.mots); }); } catch (e) {}
      if (d.getElementById("app-rr")) return L;
      d.querySelectorAll("main section[id], main section[aria-labelledby]").forEach(function (s) { var h = s.querySelector("h2"); if (h) aj(h.textContent, "Sur cette page", "section", function () { s.scrollIntoView({ behavior: calme ? "auto" : "smooth" }); }, (s.querySelector(".pixel") || {}).textContent); });
      d.querySelectorAll("main details > summary").forEach(function (q) { aj(q.textContent, "Questions fréquentes", "question", function () { var de = q.parentNode; de.open = true; de.scrollIntoView({ behavior: calme ? "auto" : "smooth", block: "center" }); q.focus({ preventScroll: true }); }, q.nextElementSibling && q.nextElementSibling.textContent); });
      d.querySelectorAll(".liste-g a, article.ed h2").forEach(function (a) { if (a.href) aj(a.querySelector("b") ? a.querySelector("b").textContent : a.textContent, "Guides", "page", function () { location.href = a.href; }); else aj(a.textContent, "Sur cette page", "section", function () { a.scrollIntoView({ behavior: calme ? "auto" : "smooth" }); }); });
      [["Accueil", "/"], ["Comment ça marche", "/#comment"], ["Tout ce qu'on peut revendre", "/#objets"], ["Gratuit et Pro", "/#tarifs", "prix tarifs abonnement vendeur collectionneur pass gratuit pro bientot"], ["Questions fréquentes", "/#faq", "faq aide"], ["Guides", "/guides/", "conseils"], ["Vendre ses jeux vidéo sur Le Bon Coin", "/guides/vendre-jeux-video-leboncoin/", "guide leboncoin"], ["Connexion", "/app/", "compte se connecter"], ["Créer un compte gratuit", "/app/?inscription", "inscription essayer"], ["Mentions légales", "/mentions-legales/"], ["Conditions générales de vente", "/cgv/", "cgv"], ["Confidentialité", "/confidentialite/", "données rgpd cookies"]].forEach(function (x) { aj(x[0], "Pages", "page", function () { location.href = x[1]; }, x[2]); });
      [["Apparence automatique", "auto"], ["Apparence claire", "light"], ["Apparence sombre", "dark"]].forEach(function (x) { aj(x[0], "Actions", "action", function () { window.rrTheme && window.rrTheme(x[1]); }, "theme mode nuit jour"); });
      return L;
    }
    var TOUT = null;
    function rendu() {
      var q = norm(champ.value).split(/\s+/).filter(Boolean);
      res = (TOUT = TOUT || index()).filter(function (e) { return q.every(function (m) { return e.n.indexOf(m) >= 0; }); });
      if (!q.length) res = res.filter(function (e) { return e.type !== "question"; });
      res = res.slice(0, 40); sel = Math.min(sel, Math.max(0, res.length - 1));
      var h = "", g = null;
      res.forEach(function (e, i) {
        if (e.g !== g) { g = e.g; h += '<li class="cmdk-groupe" role="presentation">' + g + '</li>'; }
        h += '<li role="option" id="cmdk' + i + '" data-i="' + i + '" aria-selected="' + (i === sel) + '"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + ICO[e.type] + '</svg><span></span><kbd aria-hidden="true">↵</kbd></li>';
      });
      liste.innerHTML = h || '<li class="cmdk-vide" role="presentation">Rien trouvé pour <b></b>. Essaie « <b>tarifs</b> » ou « <b>photo</b> ».</li>';
      if (!res.length) liste.querySelector("b").textContent = champ.value;
      liste.querySelectorAll("li[data-i]").forEach(function (li) { li.querySelector("span").textContent = res[+li.dataset.i].t; });
      marque();
    }
    function marque() { liste.querySelectorAll("li[data-i]").forEach(function (li) { var on = +li.dataset.i === sel; li.setAttribute("aria-selected", String(on)); if (on) { li.scrollIntoView({ block: "nearest" }); champ.setAttribute("aria-activedescendant", li.id); } }); }
    function ouvre() { if (!dlg.hidden) { champ.focus(); champ.select(); return; } TOUT = null; dernier = d.activeElement; dlg.hidden = false; html.classList.add("cmdk-ouvert"); champ.value = ""; sel = 0; rendu(); requestAnimationFrame(function () { dlg.classList.add("on"); champ.focus(); }); }
    function ferme() { if (dlg.hidden) return; dlg.classList.remove("on"); html.classList.remove("cmdk-ouvert"); setTimeout(function () { dlg.hidden = true; }, calme ? 0 : 200); if (dernier && dernier.focus) dernier.focus(); }
    function va(i) { var e = res[i]; if (!e) return; ferme(); setTimeout(e.f, 30); }
    window.rrRecherche = ouvre;
    bt.addEventListener("click", ouvre);
    d.addEventListener("keydown", function (e) { if ((e.metaKey || e.ctrlKey) && !e.altKey && (e.key === "k" || e.key === "K")) { e.preventDefault(); dlg.hidden ? ouvre() : ferme(); } });
    dlg.addEventListener("click", function (e) { if (e.target.hasAttribute("data-ferme")) ferme(); var li = e.target.closest("li[data-i]"); if (li) va(+li.dataset.i); });
    liste.addEventListener("pointermove", function (e) { var li = e.target.closest("li[data-i]"); if (li && +li.dataset.i !== sel) { sel = +li.dataset.i; marque(); } });
    champ.addEventListener("input", function () { sel = 0; rendu(); });
    champ.addEventListener("keydown", function (e) {
      if (e.key === "ArrowDown") { e.preventDefault(); sel = Math.min(res.length - 1, sel + 1); marque(); }
      else if (e.key === "ArrowUp") { e.preventDefault(); sel = Math.max(0, sel - 1); marque(); }
      else if (e.key === "Enter") { e.preventDefault(); va(sel); }
      else if (e.key === "Escape") { e.preventDefault(); ferme(); }
    });
    dlg.addEventListener("keydown", function (e) { if (e.key === "Tab") { e.preventDefault(); champ.focus(); } });
  }
})();