/* Capsule du bouton clair / sombre, commune à tous les sites Titelive (règle du 15/12/2026).
 *
 * Le bouton de thème est toujours dans une capsule en verre « icône | chevron » : un clic sur l'icône
 * bascule clair ↔ sombre, le chevron ouvre le menu Automatique / Clair / Sombre. Fine bordure, rien d'autre.
 * Les couleurs viennent du bouton lui-même (currentColor) : la capsule s'accorde au design de chaque site.
 *
 * Utilisation : charger ce script (defer). Il trouve tout seul les boutons de thème connus (liste SEL),
 * ou ceux marqués data-capsule-theme (bouton simple, ou groupe Automatique / Clair / Sombre).
 * Le site garde sa propre logique de thème : la capsule ne fait que cliquer sur ses boutons.
 */
(function () {
  "use strict";
  var IC = {
    auto: '<circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 1 0 17z" fill="currentColor" stroke="none"/>',
    clair: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M5.3 18.7l1.6-1.6M17.1 6.9l1.6-1.6"/>',
    sombre: '<path d="M20.5 14.2A8.5 8.5 0 1 1 9.8 3.5a6.8 6.8 0 0 0 10.7 10.7z"/>',
    chevron: '<path d="M7 10l5 5 5-5"/>',
    coche: '<path d="M5 12.5l4.5 4.5L19 7.5"/>'
  };
  function svg(n, t) {
    return '<svg viewBox="0 0 24 24" width="' + (t || 18) + '" height="' + (t || 18) + '" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + IC[n] + "</svg>";
  }
  var CSS =
    ".ct-capsule{position:relative;display:inline-flex;width:max-content!important;max-width:none!important;align-items:center;flex:none;height:40px;padding:0 4px 0 3px;border-radius:999px;vertical-align:middle;" +
    "background:color-mix(in srgb,currentColor 9%,transparent);box-shadow:inset 0 0 0 1px color-mix(in srgb,currentColor 24%,transparent),inset 0 1px 0 color-mix(in srgb,currentColor 10%,transparent),0 6px 18px -10px rgba(0,0,0,.45);" +
    "-webkit-backdrop-filter:blur(14px) saturate(1.4);backdrop-filter:blur(14px) saturate(1.4);font:inherit;line-height:1;isolation:isolate}" +
    ".ct-capsule .ct-trait{width:1px;height:18px;margin:0 2px;border-radius:1px;background:color-mix(in srgb,currentColor 32%,transparent);flex:none}" +
    ".ct-capsule .ct-btn{display:grid;place-items:center;height:34px;min-width:34px;padding:0;border:0;border-radius:999px;background:none;color:inherit;cursor:pointer;transition:background-color .2s,transform .2s}" +
    ".ct-capsule.ct-accorde svg{stroke-width:var(--ct-trait)}.ct-capsule .ct-btn:not(.ct-chev) svg{color:var(--ct-icone,currentColor)}.ct-capsule.ct-accorde-taille .ct-btn:not(.ct-chev) svg{width:var(--ct-taille);height:var(--ct-taille)}" +
    ".ct-capsule.ct-flottante{position:fixed!important;top:max(14px,env(safe-area-inset-top,0px));right:max(14px,env(safe-area-inset-right,0px));z-index:2147482000;margin:0!important}" +
    ".ct-capsule .ct-chev{min-width:30px}.ct-capsule .ct-chev svg{transition:transform .25s}" +
    ".ct-capsule.ct-ouvert .ct-chev svg{transform:rotate(180deg)}" +
    ".ct-capsule .ct-btn:hover{background:color-mix(in srgb,currentColor 10%,transparent)}" +
    ".ct-capsule .ct-btn:active{transform:scale(.92)}" +
    ".ct-capsule .ct-btn:focus-visible{outline:2px solid currentColor;outline-offset:1px}" +
    ".ct-menu{position:fixed;top:0;left:0;z-index:2147483000;min-width:178px;padding:6px;border-radius:16px;" +
    "box-shadow:inset 0 0 0 1px color-mix(in srgb,currentColor 18%,transparent),0 18px 40px -16px rgba(0,0,0,.5);-webkit-backdrop-filter:blur(18px);backdrop-filter:blur(18px);opacity:0;transform:translateY(-6px) scale(.97);transform-origin:top right;pointer-events:none;transition:opacity .18s,transform .18s}" +
    ".ct-menu.ct-ouvert{opacity:1;transform:none;pointer-events:auto}" +
    ".ct-menu button{display:flex;align-items:center;gap:10px;width:100%;padding:9px 10px;border:0;border-radius:11px;background:none;color:inherit;font:600 14px/1.2 system-ui,-apple-system,sans-serif;text-align:left;cursor:pointer;white-space:nowrap}" +
    ".ct-menu button:hover,.ct-menu button:focus-visible{background:color-mix(in srgb,currentColor 10%,transparent);outline:0}" +
    ".ct-menu button .ct-ok{margin-left:auto;opacity:0}.ct-menu button[aria-checked=true] .ct-ok{opacity:1}" +
    "@media (max-width:520px){.ct-capsule{height:36px}.ct-capsule .ct-btn{height:30px;min-width:30px}.ct-capsule .ct-chev{min-width:26px}}" +
    "@media (prefers-reduced-motion:reduce){.ct-capsule *,.ct-menu{transition:none!important}}";

  function lum(c) {
    var m = String(c).match(/[\d.]+/g);
    if (!m || m.length < 3 || (m.length > 3 && +m[3] === 0)) return null;
    var r = +m[0], g = +m[1], b = +m[2];
    if (/color\(srgb/.test(c)) { r *= 255; g *= 255; b *= 255; }
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
  }
  function opaque(c) { var m = String(c).match(/[\d.]+/g); return m && m.length >= 3 && (m.length === 3 || +m[m.length - 1] >= 0.5) && !/color\(srgb [\d.]+ [\d.]+ [\d.]+ \/ 0?\.[0-4]/.test(c); }
  /** Fond réel de la page (premier fond opaque en remontant depuis el). */
  function fond(el) {
    for (var n = el; n && n.nodeType === 1; n = n.parentElement) {
      var c = getComputedStyle(n).backgroundColor;
      if (lum(c) !== null && opaque(c)) return c;
    }
    var b = getComputedStyle(document.body).backgroundColor;
    if (lum(b) !== null) return b;
    var h = getComputedStyle(document.documentElement).backgroundColor;
    return lum(h) !== null ? h : (matchMedia("(prefers-color-scheme: dark)").matches ? "#111" : "#fff");
  }
  function pageSombre() {
    var r = document.documentElement, t = r.getAttribute("data-theme") || r.getAttribute("data-mode");
    if (t === "dark" || t === "sombre") return true;
    if (t === "light" || t === "clair") return false;
    var l = lum(fond(document.body));
    return l === null ? matchMedia("(prefers-color-scheme: dark)").matches : l < 0.5;
  }
  /** Choix mémorisé par le site ? (clé de localStorage qui parle de thème, valeur claire ou sombre) */
  var VAL = /^(light|dark|clair|sombre)$/i, CLE = /th[eè]me|mode|apparence|scheme/i;
  function choixMemorise() {
    try {
      for (var i = 0; i < localStorage.length; i++) {
        var k = localStorage.key(i), v = localStorage.getItem(k);
        if (CLE.test(k) && VAL.test(v || "")) return /light|clair/i.test(v) ? "clair" : "sombre";
      }
    } catch (e) {}
    var a = document.documentElement.getAttribute("data-theme");
    return a === "light" || a === "clair" ? "clair" : a === "dark" || a === "sombre" ? "sombre" : "auto";
  }
  function oublierChoix() {
    try {
      for (var i = localStorage.length - 1; i >= 0; i--) {
        var k = localStorage.key(i), v = localStorage.getItem(k);
        if (CLE.test(k) && VAL.test(v || "")) localStorage.removeItem(k);
      }
    } catch (e) {}
  }
  function quoi(b) {
    var s = [b.getAttribute("data-theme"), b.getAttribute("data-mode"), b.getAttribute("data-m"), b.getAttribute("data-t"), b.getAttribute("data-th"), b.getAttribute("data-v"), b.getAttribute("aria-label"), b.title, b.textContent].join(" ");
    return /auto|syst/i.test(s) ? "auto" : /sombre|dark|nuit/i.test(s) ? "sombre" : /clair|light|jour/i.test(s) ? "clair" : null;
  }

  function monter(cible) {
    if (cible._ct) return;
    cible._ct = 1;
    var groupe = !/^(BUTTON|A)$/.test(cible.tagName) && cible.querySelectorAll("button").length >= 2;
    var cs = getComputedStyle(cible);
    var cap = document.createElement("span");
    cap.className = "ct-capsule";
    cap.style.color = cs.color;
    if (cs.order && cs.order !== "0") cap.style.order = cs.order;
    var hauteur = Math.max(36, Math.min(44, Math.round(cible.getBoundingClientRect().height) || 40));
    cap.style.height = hauteur + "px";
    cible.parentNode.insertBefore(cap, cible);

    var principal, choix = {};
    if (groupe) {
      // Groupe Automatique / Clair / Sombre : caché, la capsule s'en sert comme télécommande.
      [].forEach.call(cible.querySelectorAll("button:not([aria-haspopup])"), function (b) { var q = quoi(b); if (q && !choix[q]) choix[q] = b; });
      cible.hidden = true;
      cible.style.setProperty("display", "none", "important");
      cap.appendChild(cible);
      principal = document.createElement("button");
      principal.type = "button";
      principal.className = "ct-btn";
      cap.appendChild(principal);
      principal.addEventListener("click", function () {
        var b = choix[pageSombre() ? "clair" : "sombre"];
        if (b) b.click();
        setTimeout(maj, 60);
      });
    } else {
      // Bouton simple : on garde le sien (icône, animation, logique), sans son propre habillage.
      principal = cible;
      cap.appendChild(cible);
      ["background", "background-image", "box-shadow", "border", "outline"].forEach(function (p) { cible.style.setProperty(p, p === "border" ? "0" : "none", "important"); });
      ["margin", "margin-left", "margin-right"].forEach(function (p) { cible.style.setProperty(p, "0", "important"); });
      cible.style.setProperty("border-radius", "999px", "important");
      cible.style.setProperty("order", "0", "important");
      cible.style.setProperty("color", "inherit", "important");
      cible.style.setProperty("min-width", (hauteur - 6) + "px", "important");
      cible.style.setProperty("height", (hauteur - 6) + "px", "important");
      cible.classList.add("ct-btn", "ct-cible");
    }
    var trait = document.createElement("span");
    trait.className = "ct-trait";
    trait.setAttribute("aria-hidden", "true");
    cap.appendChild(trait);
    var chev = document.createElement("button");
    chev.type = "button";
    chev.className = "ct-btn ct-chev";
    chev.setAttribute("aria-haspopup", "menu");
    chev.setAttribute("aria-expanded", "false");
    chev.setAttribute("aria-label", "Apparence : Automatique, Clair ou Sombre");
    chev.title = "Apparence";
    chev.innerHTML = svg("chevron", 15);
    cap.appendChild(chev);

    var menu = document.createElement("div");
    menu.className = "ct-menu";
    menu.setAttribute("role", "menu");
    menu.setAttribute("aria-label", "Apparence");
    [["auto", "Automatique"], ["clair", "Clair"], ["sombre", "Sombre"]].forEach(function (o) {
      var b = document.createElement("button");
      b.type = "button";
      b.setAttribute("role", "menuitemradio");
      b.dataset.ct = o[0];
      b.innerHTML = svg(o[0]) + "<span>" + o[1] + "</span>" + '<span class="ct-ok">' + svg("coche", 16) + "</span>";
      b.addEventListener("click", function () { choisir(o[0]); fermer(); chev.focus(); });
      menu.appendChild(b);
    });
    document.body.appendChild(menu);

    function maj() {
      var c = groupe ? (function () {
        for (var k in choix) { var b = choix[k]; if (b.getAttribute("aria-pressed") === "true" || b.getAttribute("aria-checked") === "true" || b.classList.contains("on") || b.classList.contains("active")) return k; }
        return choixMemorise();
      })() : choixMemorise();
      [].forEach.call(menu.children, function (b) { b.setAttribute("aria-checked", b.dataset.ct === c ? "true" : "false"); });
      if (groupe) {
        principal.innerHTML = svg(c === "auto" ? "auto" : pageSombre() ? "sombre" : "clair", 19);
        principal.setAttribute("aria-label", "Basculer en mode " + (pageSombre() ? "clair" : "sombre"));
        principal.title = principal.getAttribute("aria-label");
      }
      if (groupe) {
        // Encre des boutons du groupe (celle que le site a choisie pour son fond), sinon celle du parent
        var e = null;
        for (var k in choix) if (choix[k].getAttribute("aria-pressed") !== "true" && choix[k].getAttribute("aria-checked") !== "true") { e = choix[k]; break; }
        cap.style.color = getComputedStyle(e || cap.parentNode).color;
      }
      // Couleur lisible sur le fond réel (un bouton qui avait son propre fond peut avoir une encre trop proche)
      var lf = lum(fond(cap.parentNode)), lc = lum(cap.style.color || getComputedStyle(cap).color);
      if (!groupe && !cap._teinte && lf !== null && lc !== null && Math.abs(lf - lc) < 0.4) cap.style.color = lf < 0.5 ? "#fff" : "#14141a";
      menu.style.background = fond(cap.parentNode);
    }
    function choisir(c) {
      if (groupe) { if (choix[c]) choix[c].click(); setTimeout(maj, 60); return; }
      if (c === "auto") {
        if (choixMemorise() === "auto") return;
        oublierChoix();
        document.documentElement.removeAttribute("data-theme");
        document.documentElement.removeAttribute("data-mode");
        location.reload();
        return;
      }
      for (var i = 0; i < 3 && (c === "sombre") !== pageSombre(); i++) cible.click();
      setTimeout(maj, 80);
    }
    /* sous la capsule ; si la place manque en bas (capsule au pied d'une barre latérale), à sa droite ou au-dessus */
    function placer() { var r = cap.getBoundingClientRect(), h = menu.offsetHeight, w = menu.offsetWidth, t, l;
      if (r.bottom + 8 + h <= innerHeight - 8) { t = r.bottom + 8; l = r.right - w; }
      else if (r.left < 160) { t = r.bottom - h; l = r.right + 10; }
      else { t = r.top - 8 - h; l = r.right - w; }
      menu.style.top = Math.round(Math.max(8, t)) + "px"; menu.style.left = Math.round(Math.max(8, l)) + "px"; }
    function ouvrir() { maj(); menu.style.color = getComputedStyle(cap).color; placer(); cap.classList.add("ct-ouvert"); menu.classList.add("ct-ouvert"); chev.setAttribute("aria-expanded", "true"); var b = menu.querySelector('[aria-checked="true"]') || menu.firstChild; b.focus({ preventScroll: true }); }
    function fermer() { cap.classList.remove("ct-ouvert"); menu.classList.remove("ct-ouvert"); chev.setAttribute("aria-expanded", "false"); }
    chev.addEventListener("click", function (e) { e.stopPropagation(); cap.classList.contains("ct-ouvert") ? fermer() : ouvrir(); });
    menu.addEventListener("keydown", function (e) {
      var l = [].slice.call(menu.children), i = l.indexOf(document.activeElement);
      if (e.key === "ArrowDown") { e.preventDefault(); l[(i + 1) % l.length].focus(); }
      else if (e.key === "ArrowUp") { e.preventDefault(); l[(i + l.length - 1) % l.length].focus(); }
      else if (e.key === "Escape") { fermer(); chev.focus(); }
    });
    document.addEventListener("click", function (e) { if (!cap.contains(e.target) && !menu.contains(e.target)) fermer(); });
    addEventListener("scroll", function () { if (cap.classList.contains("ct-ouvert")) placer(); }, { passive: true });
    addEventListener("resize", function () { if (cap.classList.contains("ct-ouvert")) placer(); });
    if (!groupe) {
      cible.addEventListener("click", function () { setTimeout(maj, 80); });
      // Le site masque parfois son bouton (fenêtre plein écran, visionneuse…) : la capsule disparaît avec lui,
      // sinon il reste une bulle vide avec juste le trait et le chevron (Netfrix, fenêtre « Mon TOP », 29/12/2026).
      var visible = function () { cap.style.display = getComputedStyle(cible).display === "none" ? "none" : ""; };
      new MutationObserver(visible).observe(document.body, { attributes: true, attributeFilter: ["class", "hidden", "style"] });
      new MutationObserver(visible).observe(document.documentElement, { attributes: true, attributeFilter: ["class", "data-theme", "data-mode"] });
      new MutationObserver(visible).observe(cible, { attributes: true, attributeFilter: ["class", "hidden", "style"] });
      addEventListener("resize", visible);
      visible();
    }
    new MutationObserver(function () { setTimeout(maj, 30); }).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-mode", "class"] });
    matchMedia("(prefers-color-scheme: dark)").addEventListener("change", function () { setTimeout(maj, 30); });
    maj();
    enHautADroite(cap);
    accorderIcones(cap, cible, groupe);
  }

  /* ===== Toujours en haut à droite (règle du 31/12/2026) =====
   * 1. La capsule est dans une barre du haut (en-tête) : elle passe en DERNIER, au bout à droite de la barre.
   * 2. Pas de barre du haut (menu latéral, pied de page…) : elle flotte en haut à droite de la fenêtre.
   * Un site peut garder la main : data-capsule-coin sur son propre conteneur en haut à droite
   * (la capsule y reste), ou data-capsule-place="libre" sur le bouton (rien ne bouge). */
  function vu(el) { var r = el.getBoundingClientRect(), s = getComputedStyle(el); return r.width > 0 && r.height > 0 && s.visibility !== "hidden" && +s.opacity !== 0; }
  function fixe(el) { for (var n = el; n && n.nodeType === 1; n = n.parentElement) { var p = getComputedStyle(n).position; if (p === "fixed" || p === "sticky") return true; } return false; }
  function barreDuHaut(cap) {
    for (var n = cap.parentElement; n && n !== document.body && n !== document.documentElement; n = n.parentElement) {
      var r = n.getBoundingClientRect(), haut = r.top + (fixe(n) ? 0 : scrollY);
      if (r.height > 200 || haut > 140) return null; // menu latéral, colonne, pied de page : pas une barre du haut
      if (r.width >= innerWidth * 0.55 && /flex|grid/.test(getComputedStyle(n).display + getComputedStyle(cap.parentElement).display)) return n;
    }
    return null;
  }
  function flotter(cap) {
    // un ancêtre transformé ou filtré piégerait position:fixed : la capsule part alors dans <body>
    for (var n = cap.parentElement; n && n !== document.body; n = n.parentElement) {
      var s = getComputedStyle(n);
      if (s.transform !== "none" || s.filter !== "none" || (s.backdropFilter && s.backdropFilter !== "none") || s.contain.indexOf("paint") > -1) { cap.style.font = getComputedStyle(cap).font; document.body.appendChild(cap); break; }
    }
    cap.classList.add("ct-flottante");
    // ne rien recouvrir : si un autre élément fixe occupe déjà le coin, la capsule se range à sa gauche
    for (var i = 0; i < 4; i++) {
      var r = cap.getBoundingClientRect(), gene = null;
      [[r.left + 4, r.top + r.height / 2], [r.right - 4, r.top + r.height / 2], [r.left + r.width / 2, r.top + 3], [r.left + r.width / 2, r.bottom - 3]].forEach(function (pt) {
        if (gene) return;
        var l = document.elementsFromPoint(pt[0], pt[1]);
        for (var k = 0; k < l.length; k++) { var e = l[k]; if (cap.contains(e) || e === document.body || e === document.documentElement) continue; if (fixe(e) && vu(e) && e.getBoundingClientRect().width < innerWidth * 0.5) { gene = e; } break; }
      });
      if (!gene) break;
      cap.style.right = Math.round(innerWidth - gene.getBoundingClientRect().left + 10) + "px";
    }
  }
  function enHautADroite(cap) {
    var cible = cap.querySelector(".ct-cible") || cap.firstElementChild;
    if (cap._place || cap.closest("[data-capsule-coin]") || (cible && cible.closest("[data-capsule-place=libre]"))) return;
    if (!vu(cap)) { // bouton caché pour l'instant (menu replié, page de connexion…) : on réessaie quand il apparaît
      if (!cap._attendPlace) { cap._attendPlace = 1; var mo = new MutationObserver(function () { if (vu(cap)) { mo.disconnect(); enHautADroite(cap); } }); mo.observe(document.documentElement, { attributes: true, childList: true, subtree: true }); }
      return;
    }
    cap._place = 1;
    var barre = barreDuHaut(cap);
    if (!barre) { flotter(cap); return; }
    // dernier élément visible de la barre (le plus à droite)
    var dernier = null, max = cap.getBoundingClientRect().right + 2;
    [].forEach.call(barre.querySelectorAll("a,button,input,select,[role=button],[role=search],label,.ct-capsule"), function (e) {
      if (cap.contains(e) || e.closest(".ct-capsule") || !vu(e)) return;
      var r = e.getBoundingClientRect(), b = barre.getBoundingClientRect();
      if (r.top > b.bottom || r.bottom < b.top) return;
      if (r.right > max) { max = r.right; dernier = e; }
    });
    // la barre a encore de la place à droite : la capsule est poussée tout au bout
    function pousser() {
      var b = barre.getBoundingClientRect(), fin = b.right - (parseFloat(getComputedStyle(barre).paddingRight) || 0);
      var c = cap.getBoundingClientRect();
      // seulement si elle est restée côté gauche (près du logo) : à droite, on garde l'équilibre voulu par le site
      if (fin - c.right > 24 && (innerWidth <= 600 || c.left + c.width / 2 < b.left + b.width / 2) && /flex/.test(getComputedStyle(cap.parentElement).display)) cap.style.marginLeft = "auto";
    }
    if (!dernier) { pousser(); return; }
    // on remonte jusqu'au bloc qui porte ce dernier élément (jamais dans une liste <ul>, jamais au-dessus de la barre)
    var a = dernier;
    while (a.parentElement && a.parentElement !== barre && !a.parentElement.contains(cap) &&
      (/^(UL|OL|LI)$/.test(a.parentElement.tagName) || Math.abs(a.parentElement.getBoundingClientRect().right - a.getBoundingClientRect().right) < 8)) a = a.parentElement;
    if (/^(UL|OL)$/.test(a.parentElement.tagName)) a = a.parentElement;
    var avant = { parent: cap.parentNode, suivant: cap.nextSibling, haut: cap.getBoundingClientRect().top, marge: cap.style.marginLeft };
    a.insertAdjacentElement("afterend", cap);
    var ps = getComputedStyle(cap.parentElement);
    cap.style.order = getComputedStyle(a).order;
    if (!/flex|grid/.test(ps.display) || ps.columnGap === "normal" || ps.columnGap === "0px") cap.style.marginLeft = "10px";
    // si la barre déborde maintenant (plus de place), la capsule reprend sa place d'origine… mais toujours en haut à droite : elle flotte
    // sur mobile, la barre passe parfois sur deux lignes : la capsule ne descend jamais d'une ligne, elle reste sur la première
    if (cap.getBoundingClientRect().top > avant.haut + 10) { avant.parent.insertBefore(cap, avant.suivant); cap.style.marginLeft = avant.marge; cap.style.order = ""; }
    pousser();
  }

  /* ===== L'icône s'accorde au design du site (règle du 31/12/2026) =====
   * Même épaisseur de trait, même taille et même couleur que les icônes voisines (menu, en-tête). */
  function contraste(a, b) {
    var f = function (c) { var m = String(c).match(/[\d.]+/g); if (!m) return 0; return [0, 1, 2].map(function (i) { var v = +m[i] / 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }).reduce(function (s, v, i) { return s + v * [0.2126, 0.7152, 0.0722][i]; }, 0); };
    var x = f(a), y = f(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
  }
  function iconeVoisine(cap) {
    var zones = [cap.parentElement, cap.closest("header,nav,aside,[role=banner]"), document.querySelector("header,nav,[role=banner]"), document.body];
    for (var z = 0; z < zones.length; z++) {
      if (!zones[z]) continue;
      var l = zones[z].querySelectorAll("a svg,button svg");
      for (var i = 0; i < l.length; i++) {
        var s = l[i]; if (cap.contains(s) || s.closest(".ct-menu") || !vu(s)) continue;
        var u = s.querySelector("use"), ref = u && document.querySelector(u.getAttribute("href") || u.getAttribute("xlink:href") || "#-");
        var formeRef = ref && ref.querySelector("path,circle,rect,line,polyline,ellipse,polygon");
        var cs = getComputedStyle(s), w = s.getBoundingClientRect().width, lien = s.closest("a,button");
        // icône en sprite (<use>) : le trait est réglé sur le symbole, pas sur le <svg>
        if (formeRef && cs.stroke === "none") cs = { stroke: getComputedStyle(formeRef).stroke, strokeWidth: formeRef.getAttribute("stroke-width") || (ref.getAttribute && ref.getAttribute("stroke-width")) || getComputedStyle(formeRef).strokeWidth, color: cs.color };
        // une icône d'entrée de menu (icône + libellé), pas le logo ni un bouton tout seul
        // jamais un bouton d'appel à l'action (fond plein : Télécharger, Doctolib…), son encre est faite pour son propre fond
        var fl = getComputedStyle(lien).backgroundColor, plein = lum(fl) !== null && opaque(fl);
        if (cs.stroke !== "none" && w >= 12 && w <= 26 && !plein && lien.textContent.trim().length > 1 && !/logo|brand|marque/i.test(lien.className)) return { trait: cs.strokeWidth, taille: Math.round(w), couleur: cs.color, encre: getComputedStyle(lien).color, lien: lien, svg: s, proche: z < 2 };
      }
    }
    return null;
  }
  function accorderIcones(cap, cible, groupe) {
    var v = iconeVoisine(cap);
    if (!v) return;
    var trait = parseFloat(v.trait);
    if (trait > 0.8 && trait < 3.2) {
      cap.style.setProperty("--ct-trait", trait);
      cap.classList.add("ct-accorde");
      [].forEach.call(document.querySelectorAll(".ct-menu svg"), function (s) { s.setAttribute("stroke-width", trait); });
    }
    if (groupe && v.taille) { cap.style.setProperty("--ct-taille", Math.max(16, Math.min(22, v.taille)) + "px"); cap.classList.add("ct-accorde-taille"); }
    // dans la barre, la capsule prend l'encre des liens voisins, et leurs icônes en couleur d'accent
    // (ex. doré sur texte bleu) si elles restent lisibles ; recalculé à chaque changement de thème
    // encre : celle des liens voisins de la barre ; sur mobile, leurs icônes sont souvent cachées dans le menu replié,
    // on prend alors l'encre d'un autre bouton visible de la barre (menu ☰, lien sans fond plein)
    var barre = cap.parentElement.closest("header,nav,[role=banner]") || cap.parentElement, lienEncre = v.proche && vu(v.lien) ? v.lien : null;
    if (!lienEncre) [].some.call(barre.querySelectorAll("a,button"), function (e) {
      if (cap.contains(e) || !vu(e)) return false;
      var b = getComputedStyle(e).backgroundColor;
      if (lum(b) !== null && opaque(b)) return false;
      lienEncre = e; return true;
    });
    function teinter() {
      if (lienEncre && !groupe && vu(lienEncre)) { cap._teinte = 1; cap.style.color = getComputedStyle(lienEncre).color; }
      if (!document.contains(v.lien) || !vu(v.svg)) return;
      var forme = v.svg.querySelector("path,circle,rect,line,polyline") || v.svg, ico = getComputedStyle(forme).stroke;
      var encre = getComputedStyle(v.lien).color;
      if (!/^rgb/.test(ico)) ico = getComputedStyle(v.svg).color;
      if (ico !== encre) cap.style.setProperty("--ct-icone", ico); else cap.style.removeProperty("--ct-icone");
    }
    teinter();
    var t = function () { setTimeout(teinter, 90); };
    new MutationObserver(t).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "data-mode", "class"] });
    matchMedia("(prefers-color-scheme: dark)").addEventListener("change", t);
    cible.addEventListener("click", t);
  }

  var SEL = "[data-capsule-theme],button#theme,div#theme.theme,.tk-theme,.theme-choix,[role=group][aria-label=Apparence],#themeB,#tvnav .thm,#themeBtn,.theme-btn,button#tg.tg,.theme-toggle,button#th.th,button#mode.mode,button.theme[aria-label*=th\\e8me],.theme-bt,[data-theme-suivant]";
  function demarrer() {
    if (!document.getElementById("ct-style")) {
      var st = document.createElement("style");
      st.id = "ct-style";
      st.textContent = CSS;
      document.head.appendChild(st);
    }
    [].forEach.call(document.querySelectorAll(SEL), function (el) { if (!el.closest(".ct-capsule,[data-capsule-theme=non],.chainette") && !el.classList.contains("chainette") && !el.parentElement.closest(SEL)) monter(el); });
  }
  window.tlsCapsuleTheme = function (el) { demarrer(); if (el) monter(el); };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", demarrer); else demarrer();
  // Boutons ajoutés plus tard par le site (menus construits en JavaScript)
  var attente = 0;
  new MutationObserver(function () { if (attente) return; attente = setTimeout(function () { attente = 0; [].forEach.call(document.querySelectorAll(SEL), function (el) { if (!el._ct) demarrer(); }); }, 120); })
    .observe(document.documentElement, { childList: true, subtree: true });
})();
