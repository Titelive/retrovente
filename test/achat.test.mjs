// « Je l'achète ou pas ? » : le script qui lit l'annonce d'un autre vendeur (mac/Sources/LecteurAnnonce.swift).
import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
const lire = (f) => fs.readFileSync(new URL("../" + f, import.meta.url), "utf8");

test("je l'achète ou pas : lit les pages Le Bon Coin et eBay, sans rien inventer", async () => {
  const vm = await import("node:vm");
  const src = lire("mac/Sources/LecteurAnnonce.swift"), js = src.slice(src.indexOf('js = #"""') + 9, src.lastIndexOf('"""#'));
  const page = (url, { sel = {}, texte = "", ld = [] } = {}) => {
    const u = new URL(url), el = (t) => (t == null ? null : { innerText: t, textContent: t, getAttribute: () => t });
    return JSON.parse(vm.runInNewContext(js, { location: { hostname: u.hostname, pathname: u.pathname },
      document: { body: { innerText: texte }, querySelector: (s) => el(sel[s]), querySelectorAll: () => ld.map((x) => ({ textContent: JSON.stringify(x) })) } }));
  };
  const lbc = "https://www.leboncoin.fr/ad/jeux_video/2987654321";
  const next = (ad) => ({ "#__NEXT_DATA__": JSON.stringify({ props: { pageProps: { ad } } }) });
  const a = page(lbc, { sel: next({ list_id: 2987654321, subject: "Banjo-Kazooie N64", body: "Cartouche seule", price: [28], images: { urls_large: ["https://img.leboncoin.fr/1.jpg"] } }) });
  assert.deepEqual(a, { etat: "lue", titre: "Banjo-Kazooie N64", texte: "Cartouche seule", prix: 28, photo: "https://img.leboncoin.fr/1.jpg" });
  // Données d'une autre annonce (navigation sans rechargement) : on lit ce qui est affiché.
  const b = page(lbc, { sel: { ...next({ list_id: 1111111111, subject: "Autre", price: [5] }), "[data-qa-id='adview_title']": "Conker N64", "[data-qa-id='adview_price']": "1 250,50 €" } });
  assert.equal(b.titre, "Conker N64"); assert.equal(b.prix, 1250.5);
  assert.equal(page(lbc, { texte: "Cette annonce est désactivée" }).etat, "disparue");
  assert.equal(page(lbc, { sel: { "iframe[src*='captcha-delivery'], iframe[src*='datadome'], #captcha_form": "" } }).etat, "verification");
  assert.equal(page(lbc).etat, "attente");
  const ebay = "https://www.ebay.fr/itm/123456789012";
  const e = page(ebay, { sel: { h1: "Zelda N64" }, ld: [{ "@type": "Product", image: ["https://i.ebayimg.com/1.jpg"], offers: { price: "39.90", priceCurrency: "EUR" } }] });
  assert.equal(e.prix, 39.9); assert.equal(e.photo, "https://i.ebayimg.com/1.jpg");
  // Prix en dollars : jamais pris pour des euros.
  assert.equal(page(ebay, { sel: { h1: "Zelda", ".x-price-primary": "US $39.90" }, ld: [{ "@type": "Product", offers: { price: "39.90", priceCurrency: "USD" } }] }).prix, null);
});
