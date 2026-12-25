/* RetroRevente : mouvements liés au défilement (accueil).
   Principe : les positions sont mesurées une fois (offsetTop, insensible aux transformations), puis une seule boucle
   suit le défilement avec un léger amorti. Rien ne tourne quand la page est immobile.
   On n'écrit que translate / scale / rotate / opacity, qui s'ajoutent aux transformations déjà en place. */
(function () {
  var d = document, html = d.documentElement;
  if (!html.classList.contains("mvt")) return;

  var $ = function (s, r) { return [].slice.call((r || d).querySelectorAll(s)); };
  var borne = function (v) { return v < 0 ? 0 : v > 1 ? 1 : v; };
  var part = function (p, a, b) { return borne((p - a) / (b - a)); };
  var doux = function (t) { return 1 - Math.pow(1 - t, 3); };
  var entre = function (t) { return t * t * (3 - 2 * t); };
  var mix = function (a, b, t) { return a + (b - a) * t; };
  var haut = function (e) { var y = 0; while (e) { y += e.offsetTop; e = e.offsetParent; } return y; };

  var H = innerHeight, L = innerWidth, pistes = [];
  /* f(progression) : « entree » va de 0 (le haut touche le bas de l'écran) à 1 (le haut est à « fin » de la hauteur) ;
     « traverse » va de 0 à 1 pendant toute la traversée de l'écran ; « sortie » de 0 à 1 quand l'élément quitte l'écran par le haut */
  function piste(el, mode, f, fin) { if (el) pistes.push({ el: el, mode: mode, f: f, fin: fin || .55, p: -1 }); }
  function mesure() {
    H = innerHeight; L = innerWidth;
    pistes.forEach(function (x) { x.y = haut(x.el); x.h = x.el.offsetHeight; x.p = -1; });
    mots.forEach(function (m) { m.y = haut(m.el); });
  }
  function progres(x, s) {
    if (x.mode === "entree") return borne((s + H - x.y) / (H * (1 - x.fin)));
    if (x.mode === "traverse") return borne((s + H - x.y) / (H + x.h));
    if (x.mode === "epingle") return borne((s - x.y) / Math.max(1, x.h - H));
    return borne((s - x.y) / x.h);
  }

  /* ---------- héros : le texte s'éloigne, le téléphone avance, les polaroïds s'écartent ---------- */
  var heros = d.querySelector(".heros"), scene = d.querySelector(".heros .scene");
  if (heros) {
    var tx = d.querySelector(".heros-txt"), pola = $(".pola", heros), VERS = [[-90, -60, -10], [90, -50, 12], [70, 60, 8]];
    piste(tx, "sortie", function (p) { tx.style.translate = "0 " + (p * 90).toFixed(1) + "px"; tx.style.opacity = (1 - part(p, .35, .95)).toFixed(3); });
    piste(scene, "sortie", function (p) {
      scene.style.scale = (1 + p * .14).toFixed(4); scene.style.translate = "0 " + (p * 50).toFixed(1) + "px";
      pola.forEach(function (e, i) { var v = VERS[i % 3]; e.style.translate = (v[0] * p).toFixed(1) + "px " + (v[1] * p).toFixed(1) + "px"; e.style.rotate = (v[2] * p).toFixed(2) + "deg"; });
    });
  }

  /* ---------- grands panneaux sombres : ils s'ouvrent jusqu'aux bords de l'écran ---------- */
  $(".temps, .photos, .film").forEach(function (s) {
    piste(s, "entree", function (p) { var r = 1 - entre(p); s.style.clipPath = r < .002 ? "none" : "inset(0 " + (r * 6).toFixed(2) + "vw round " + (r * 56).toFixed(1) + "px)"; }, .25);
  });

  /* ---------- cartes : elles montent et prennent leur taille en suivant le doigt ---------- */
  function monte(sel, dx, dy, ech, rot) {
    $(sel).forEach(function (e) {
      var rang = L > 860 ? [].indexOf.call(e.parentNode.children, e) % 4 : 0;
      piste(e, "entree", function (p) {
        var r = 1 - doux(p), kx = L > 820 ? 1 : .35;
        e.style.translate = r < .001 ? "none" : (dx * r * kx).toFixed(1) + "px " + ((dy + rang * 34) * r).toFixed(1) + "px";
        e.style.scale = r < .001 ? "none" : (1 - (1 - ech) * r).toFixed(4);
        if (rot) e.style.rotate = r < .001 ? "none" : (rot * r * kx).toFixed(2) + "deg";
      });
    });
  }
  monte(".etapes>li", 0, 70, .9, 0);
  monte(".duel>.main", -110, 40, .92, -4);
  monte(".duel>.rr", 110, 40, .92, 4);
  monte(".carton", 0, 40, .94, 0);
  monte(".cac.lbc", -90, 30, .94, -2);
  monte(".cac.rr", 90, 30, .94, 2);
  monte(".bento>.tuile", 0, 70, .92, 0);
  monte(".plan", 0, 80, .9, 0);
  monte(".faq>details", 0, 36, .96, 0);
  monte(".final .bloc", 0, 60, .86, 0);
  monte(".mo.m1", -120, 60, .86, -5);
  monte(".mos-txt", 0, -70, .92, 0);
  monte(".mo.m2", 0, 130, .86, -4);
  monte(".mo.m3", 40, 170, .86, 5);
  monte(".mo.m4", 130, 60, .86, 6);
  piste(d.querySelector(".cac-plus"), "entree", function (p) { var e = d.querySelector(".cac-plus"); e.style.rotate = (-270 * (1 - doux(p))).toFixed(1) + "deg"; e.style.scale = mix(.2, 1, doux(p)).toFixed(3); }, .45);

  /* ---------- photos en profondeur ---------- */
  $(".et-ph img, .mo img, .obj-ph img, .final-ph img").forEach(function (i) {
    i.classList.add("prof");
    piste(i.parentNode, "traverse", function (p) { i.style.translate = "0 " + ((p - .5) * 13).toFixed(2) + "%"; });
  });

  /* ---------- textes d'introduction : les mots s'éclairent au passage ---------- */
  var mots = [];
  $(".s-tete>p:not(.pixel)").forEach(function (t) {
    t.classList.add("lire");
    (function coupe(n) {
      [].slice.call(n.childNodes).forEach(function (c) {
        if (c.nodeType === 1) return coupe(c);
        if (c.nodeType !== 3) return;
        var f = d.createDocumentFragment();
        c.textContent.split(/(\s+)/).forEach(function (w) {
          if (!w) return;
          if (/^\s+$/.test(w)) return f.appendChild(d.createTextNode(w));
          var s = d.createElement("span"); s.className = "ml"; s.textContent = w; f.appendChild(s);
        });
        n.replaceChild(f, c);
      });
    })(t);
    mots.push({ el: t, l: $(".ml", t), n: 0 });
  });
  function eclaire(s) {
    mots.forEach(function (m) {
      var n = Math.round(part(s + H - m.y, H * .1, H * .36) * m.l.length);
      if (n === m.n) return;
      for (var i = Math.min(n, m.n); i < Math.max(n, m.n); i++) m.l[i].classList.toggle("lu", i < n);
      m.n = n;
    });
  }

  /* ---------- le film épinglé ---------- */
  var film = d.querySelector(".film");
  if (film) {
    var ph = film.querySelector(".film-photo"), ap = film.querySelector(".ap"), trait = ph.querySelector("i"), T = $(".film-t", film), V = $(".film-ventes li", film),
      px = film.querySelector(".film-prix"), pxn = px.querySelector("strong"), fin = film.querySelector(".film-fin"), PRIX = parseInt(pxn.textContent, 10),
      /* apparition et disparition de chaque phrase */
      TPS = [[-1, 0, .17, .22], [.23, .28, .42, .47], [.48, .53, .72, .77], [.78, .84, 2, 3]];
    piste(film, "epingle", function (p) {
      var petit = L <= 820, cote = ph.offsetWidth;
      T.forEach(function (t, i) { var a = part(p, TPS[i][0], TPS[i][1]), z = part(p, TPS[i][2], TPS[i][3]); t.style.opacity = (a * (1 - z)).toFixed(3); t.style.transform = "translateY(" + ((1 - doux(a)) * 50 - z * 50).toFixed(1) + "px) scale(" + mix(.94, 1, a).toFixed(3) + ")"; });
      /* 1. la photo remplit l'écran puis prend sa place */
      var z = entre(part(p, 0, .2)), plein = Math.max(L, H * 1.3) * 1.04 / cote;
      /* 3. elle se range sur le côté (ordinateur) ou remonte (téléphone) */
      var c = entre(part(p, .47, .6)), part4 = entre(part(p, .77, .86));
      var x = petit ? 0 : -c * Math.min(L * .23, 330), y = mix(-H * (petit ? .06 : .12), 0, z) - (petit ? c * H * (.1 - part4 * .06) : 0), e = mix(plein, 1, z) * (petit ? mix(1, .62 + part4 * .2, c) : 1);
      ph.style.transform = "perspective(1400px) translate3d(" + x.toFixed(1) + "px," + y.toFixed(1) + "px,0) scale(" + e.toFixed(4) + ") rotateY(" + (petit ? 0 : Math.sin(c * Math.PI) * -26 + c * 8).toFixed(2) + "deg) rotateZ(" + (c * -2).toFixed(2) + "deg)";
      ph.style.borderRadius = z < .02 ? "0" : ""; ph.style.setProperty("--voile", ((1 - z * z * z) * .58).toFixed(3));
      /* 2. le nettoyage balaie la photo */
      var b = entre(part(p, .25, .43)); ap.style.clipPath = "inset(0 " + ((1 - b) * 100).toFixed(2) + "% 0 0)"; trait.style.left = (b * 100).toFixed(2) + "%"; trait.style.opacity = b > .005 && b < .995 ? 1 : 0;
      /* les ventes arrivent une par une, puis le prix grimpe */
      V.forEach(function (li, i) { var a = doux(part(p, .54 + i * .035, .62 + i * .035)); li.style.opacity = (a * (1 - part4 * (petit ? 1 : 0))).toFixed(3); li.style.transform = "translate(" + ((1 - a) * (petit ? 60 : 160)).toFixed(1) + "px," + (petit ? -part4 * 20 : 0).toFixed(1) + "px) rotate(" + ((1 - a) * 5).toFixed(2) + "deg)"; });
      var q = part(p, .62, .75); px.style.opacity = part(p, .6, .65).toFixed(3); px.style.transform = "scale(" + (mix(.8, 1, doux(part(p, .6, .68))) + Math.sin(part(p, .73, .8) * Math.PI) * .05).toFixed(4) + ")"; pxn.textContent = Math.round(doux(q) * PRIX) + " €";
      var g = doux(part(p, .82, .92)); fin.style.opacity = g.toFixed(3); fin.style.visibility = g > .05 ? "visible" : "hidden"; fin.style.transform = "translateY(" + ((1 - g) * 40).toFixed(1) + "px)";
    });
  }

  /* ---------- la boucle ---------- */
  var s = scrollY, rq = 0, avant = 0;
  function dessine() {
    pistes.forEach(function (x) { var p = progres(x, s); if (Math.abs(p - x.p) > .0004 || ((p === 0 || p === 1) && p !== x.p)) { x.p = p; x.f(p); } });
    eclaire(s);
  }
  function tourne(t) {
    var dt = Math.min(50, t - avant || 16); avant = t;
    var y = scrollY, k = 1 - Math.exp(-dt / 70);
    s = Math.abs(y - s) < .4 || Math.abs(y - s) > H * 3 ? y : s + (y - s) * k;
    dessine();
    rq = s === y ? 0 : requestAnimationFrame(tourne);
  }
  function lance() { if (!rq) { avant = 0; rq = requestAnimationFrame(tourne); } }
  function refait() { mesure(); lance(); }
  mesure(); dessine();
  addEventListener("scroll", lance, { passive: true });
  /* sur téléphone, la barre d'adresse qui se replie change un peu la hauteur : on n'en tient pas compte, sinon tout sursaute */
  addEventListener("resize", function () { if (innerWidth !== L || Math.abs(innerHeight - H) > 140) refait(); });
  addEventListener("load", refait);
  if ("ResizeObserver" in window) new ResizeObserver(refait).observe(d.querySelector("main") || d.body);

  /* ---------- carrousel : il avance seul quand il est à l'écran, et s'arrête dès qu'on y touche ---------- */
  var caro = d.getElementById("caroObjets"), pts = d.querySelector(".caro-points");
  if (caro && pts) {
    var bas = d.createElement("div"), bt = d.createElement("button"), joue = true, visible = false, minut = 0;
    var ICO = { pause: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="5" width="4" height="14" rx="1.4"/><rect x="14" y="5" width="4" height="14" rx="1.4"/></svg>', lire: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5.6v12.8a1 1 0 0 0 1.5.9l10.4-6.4a1 1 0 0 0 0-1.8L9.5 4.7A1 1 0 0 0 8 5.6z"/></svg>' };
    bas.className = "caro-bas"; bt.type = "button"; bt.className = "caro-lecture";
    pts.parentNode.insertBefore(bas, pts); bas.appendChild(pts); bas.appendChild(bt);
    var suite = function () {
      var c = caro.querySelector(".obj"), pas = c.getBoundingClientRect().width + 18, max = caro.scrollWidth - caro.clientWidth;
      caro.scrollTo({ left: caro.scrollLeft > max - 6 ? 0 : caro.scrollLeft + pas, behavior: "smooth" });
    };
    var etat = function () {
      var on = joue && visible && !d.hidden;
      bas.classList.toggle("joue", on); clearInterval(minut); minut = on ? setInterval(suite, 4200) : 0;
      bt.innerHTML = joue ? ICO.pause : ICO.lire; bt.setAttribute("aria-label", joue ? "Mettre le défilement en pause" : "Reprendre le défilement");
    };
    var arrete = function () { if (joue) { joue = false; etat(); } };
    bt.addEventListener("click", function () { joue = !joue; etat(); });
    ["pointerdown", "keydown", "focusin"].forEach(function (n) { caro.addEventListener(n, arrete); });
    caro.addEventListener("wheel", function (e) { if (Math.abs(e.deltaX) > Math.abs(e.deltaY)) arrete(); }, { passive: true });
    $(".caro-bt").forEach(function (b) { b.addEventListener("click", arrete); });
    d.addEventListener("visibilitychange", etat);
    new IntersectionObserver(function (es) { visible = es[0].isIntersecting; etat(); }, { threshold: .5 }).observe(caro);
    etat();
  }
})();
