"""Service de retouche photo de RetroRevente (127.0.0.1:7001), sans dépendance à un service payant.

POST /retoucher?rot=0|90|180|270 avec l'image en corps (JPEG, PNG ou WebP) → JPEG retouché, VRAI FOND GARDÉ :
  - le jeu est repéré (masque rembg) pour redresser la photo et la recadrer autour de lui ;
  - les objets qui traînent à côté sont effacés, sans jamais toucher au rectangle du jeu ;
  - la lumière est corrigée doucement sur toute la photo ; le jeu lui-même (logos, textes, PEGI) n'est jamais retouché.
Pas de détourage ni de fond remplacé : l'acheteur doit voir une vraie photo.
POST /detourer (ancien) → PNG avec transparence.
POST /vignette?cote=640 → JPEG réduit pour les cartes de la liste (sans IA, quelques millisecondes, pas de file d'attente).
"""
import io, os, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import numpy as np
from PIL import Image, ImageOps
from rembg import new_session, remove
from scipy import ndimage
import cv2
import onnxruntime as ort
import filigrane

MODELE = os.environ.get("REMBG_MODEL", "isnet-general-use")
_opts = ort.SessionOptions()
_opts.enable_cpu_mem_arena = False   # sinon onnxruntime garde pour toujours la mémoire de la plus grosse photo vue
try:
    SESSION = new_session(MODELE, sess_opts=_opts)
except TypeError:                     # rembg trop ancien pour sess_opts
    SESSION = new_session(MODELE)
MAX = 12_000_000
ENTREE = 2400   # côté max traité : le recadrage autour du jeu garde ainsi assez de pixels
SORTIE = 1600   # côté max rendu
# Une seule photo traitée à la fois : chaque retouche ajoute environ 1 Go de mémoire, et quatre en parallèle
# (photos d'une annonce, plusieurs vendeurs) montaient à 4 Go, au-delà de la limite du service (2,5 Go) : il était coupé.
# Les suivantes attendent leur tour (quelques secondes chacune), bien en dessous du délai de 90 s du site.
UN_A_LA_FOIS = threading.Lock()


def detourer(data: bytes) -> bytes:
    im = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    if max(im.size) > 1600:
        im.thumbnail((1600, 1600))
    cut = np.asarray(remove(im, session=SESSION)).copy()
    lab, n = ndimage.label(cut[:, :, 3] > 128)
    if n > 1:
        tailles = ndimage.sum(np.ones_like(lab), lab, range(1, n + 1))
        garde = ndimage.binary_dilation(lab == 1 + int(np.argmax(tailles)), iterations=3)
        cut[:, :, 3] = np.where(garde, cut[:, :, 3], 0)
    out = io.BytesIO()
    Image.fromarray(cut, "RGBA").save(out, "PNG", optimize=False)
    return out.getvalue()


def niveaux(img, fond=None):
    """Lumière et couleurs de TOUTE la photo, réglées vers une même cible pour toutes les photos d'un article :
    le fond (bois, table, nappe) est ramené au même blanc légèrement chaud et à la même luminosité, quelle que soit
    la lampe. Avant, chaque photo était étirée selon son propre histogramme : une photo terne sous une lampe jaune
    était poussée (plus jaune, plus contrastée), une photo déjà contrastée restait telle quelle, d'où une série incohérente.
    Aucune retouche locale sur le jeu : seuls des réglages globaux, doux et bornés."""
    f = img.astype(np.float32)
    if fond is None or fond.sum() < f.shape[0] * f.shape[1] * .05:
        # Pas de masque (gros plan) : les pixels les moins colorés servent de fond (le bois, pas la jaquette rouge).
        sat = f.max(axis=2) - f.min(axis=2)
        fond = sat <= np.percentile(sat, 50)
    ref = np.median(f[fond], axis=0)                       # couleur du fond, R G B
    # Même fond pour toutes : un ton chaud et vivant (bois clair, lumière de fin d'après-midi), jamais gris ni délavé.
    cible = ref.mean() * np.array([1.09, 1.0, 0.84], dtype=np.float32)
    gains = np.clip(cible / np.maximum(ref, 1), .8, 1.25)
    f = f * gains
    lum = float((ref * gains).mean())
    expo = float(np.clip(172.0 / max(lum, 1), .92, 1.08))  # même luminosité de fond, sans éclaircir jusqu'au pâle
    f = f * expo
    f = 128 + (f - 128) * 1.06        # un peu de relief (contraste doux), pour ne pas faire terne
    gr = f.mean(axis=2, keepdims=True)
    f = gr + (f - gr) * 1.14          # couleurs plus vives et gaies, sans excès
    return np.clip(f, 0, 255).astype(np.uint8)


def finir(crop, pastille):
    flou = cv2.GaussianBlur(crop, (0, 0), 1.0)
    crop = cv2.addWeighted(crop, 1.18, flou, -.18, 0)   # netteté très légère, compense la rotation
    out_im = Image.fromarray(crop)
    if max(out_im.size) > SORTIE:
        out_im.thumbnail((SORTIE, SORTIE), Image.LANCZOS)
    if pastille:   # formule gratuite : petite pastille RetroRevente, posée ici pour ne pas pouvoir y couper
        out_im = filigrane.poser(out_im)
    out = io.BytesIO()
    out_im.save(out, "JPEG", quality=90, optimize=True, progressive=True, subsampling=0)
    return out.getvalue()


def zoomer(data: bytes, rot: int, cadre, pastille: bool = False) -> bytes:
    """Photo de détail (coin, tranche, défaut) : on garde le rectangle donné (fractions x, y, w, h de la photo
    à l'endroit), lumière et couleurs comme les autres, puis le quart de tour demandé. Rien n'est effacé."""
    im = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    W, H = im.size
    x, y, w, h = cadre
    X0, Y0 = max(0, int(x * W)), max(0, int(y * H))
    X1, Y1 = min(W, int((x + w) * W)), min(H, int((y + h) * H))
    if X1 - X0 < W * .15 or Y1 - Y0 < H * .15:
        raise ValueError("cadre trop petit")
    im = im.crop((X0, Y0, X1, Y1))
    if rot:
        im = im.rotate(-rot, expand=True)
    return finir(niveaux(np.asarray(im).copy()), pastille)


def retoucher(data: bytes, rot: int = 0, carre: bool = False, pastille: bool = False):
    """→ (JPEG, fiable) ; fiable = False : objet coupé ou tenu en main (gros plan), la photo est gardée entière."""
    im = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    if max(im.size) > ENTREE:
        im.thumbnail((ENTREE, ENTREE), Image.LANCZOS)
    img = np.asarray(im).copy()
    H, W = img.shape[:2]
    m = np.asarray(remove(im, session=SESSION, only_mask=True)) > 128
    lab, n = ndimage.label(m)
    if n == 0:
        raise ValueError("objet introuvable")
    tailles = ndimage.sum(np.ones_like(lab), lab, range(1, n + 1))
    obj = lab == 1 + int(np.argmax(tailles))
    obj = ndimage.binary_fill_holes(obj)
    pres = ndimage.binary_dilation(obj, iterations=max(6, W // 120))
    # Repérage fiable ? Si l'objet touche un bord (photo prise de près, objet coupé, tenu en main),
    # s'il est minuscule, énorme ou de forme confuse (main + objet), on ne recadre pas et on n'efface rien :
    # mieux vaut la vraie photo entière qu'un zoom au hasard qui coupe l'article.
    ys_, xs_ = np.nonzero(obj)
    bx0, bx1, by0, by1 = xs_.min(), xs_.max(), ys_.min(), ys_.max()
    bord = max(2, int(min(H, W) * .015))
    touche = bx0 <= bord or by0 <= bord or bx1 >= W - 1 - bord or by1 >= H - 1 - bord
    frac = float(obj.mean())
    rempli = obj.sum() / float((bx1 - bx0 + 1) * (by1 - by0 + 1))
    fiable = (not touche) and .03 < frac < .85 and rempli > .45
    # Le rectangle du jeu (avec une marge) est intouchable : le détourage rate parfois un logo blanc imprimé au bord
    # de la jaquette (PEGI, USK, bandeau), qu'il ne faut jamais prendre pour de la poussière ou un objet à effacer.
    marge = max(12, W // 40)
    boite = np.zeros_like(obj)
    boite[max(0, by0 - marge):min(H, by1 + marge + 1), max(0, bx0 - marge):min(W, bx1 + marge + 1)] = True
    pres = pres | boite
    # 1) objets à côté : autres zones repérées, assez grandes, détachées du jeu
    bazar = np.zeros_like(obj)
    for k in range(n):
        z = lab == k + 1
        if k + 1 != 1 + int(np.argmax(tailles)) and tailles[k] > H * W * .002 and not (z & pres).any():
            bazar |= z
    # 2) poussières et miettes sur le fond : petits points ronds, très contrastés, isolés, hors du jeu.
    #    Le grain du bois, le tissu ou un tapis donnent beaucoup de traits allongés : c'est une texture,
    #    on n'y touche pas (sinon l'inpainting fait des pâtés flous).
    gris = cv2.cvtColor(img, cv2.COLOR_RGB2GRAY)
    fond = cv2.medianBlur(gris, 31)
    ecart = (np.abs(gris.astype(int) - fond.astype(int)) > 60) & ~pres
    lp, npt = ndimage.label(ecart)
    poussiere = np.zeros_like(obj)
    if npt:
        retenus = []
        for k, sl in enumerate(ndimage.find_objects(lp)):
            h_, w_ = sl[0].stop - sl[0].start, sl[1].stop - sl[1].start
            aire = int((lp[sl] == k + 1).sum())
            if aire < H * W * .0002 and max(h_, w_) <= 2.2 * min(h_, w_) and aire >= .45 * h_ * w_:
                retenus.append(k + 1)
        if 0 < len(retenus) <= 25:     # au-delà, c'est la texture du fond, pas de la poussière
            poussiere = np.isin(lp, retenus)
    # Règle absolue : le jeu n'est JAMAIS retouché. Seuls les objets qui traînent à côté, bien détachés du jeu, sont
    # effacés ; la zone effacée ne déborde jamais dans le rectangle du jeu (et sa marge). Pas d'effacement de
    # « poussières » : trop proche du jeu, il a déjà abîmé un logo PEGI.
    if fiable and bazar.any() and bazar.mean() < .22:
        zone = cv2.dilate(bazar.astype(np.uint8) * 255, np.ones((3, 3), np.uint8), iterations=max(4, W // 160))
        zone[pres] = 0
        if zone.any():
            img = cv2.inpaint(img, zone, 7, cv2.INPAINT_TELEA)
    img = niveaux(img, ~pres)   # le fond seul sert de référence
    # 4) redressement : quart de tour demandé, puis le jeu remis bien droit.
    #    Un boîtier photographié un peu de biais forme un quadrilatère : s'il est net (4 coins francs, presque un
    #    rectangle), on corrige la perspective pour en refaire un rectangle droit (même contenu, juste remis à plat).
    #    Sinon, l'angle du plus petit rectangle qui entoure le jeu (plus juste que l'ancienne mesure par moments,
    #    que l'ombre faussait).
    valide = np.full((H, W), 255, np.uint8)
    d = 0.0
    if fiable:
        cnts, _ = cv2.findContours(obj.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        if cnts:
            hull = cv2.convexHull(max(cnts, key=cv2.contourArea))
            quad = cv2.approxPolyDP(hull, .02 * cv2.arcLength(hull, True), True).reshape(-1, 2).astype(np.float32)
            plat = False
            if len(quad) == 4 and cv2.contourArea(quad) > .9 * cv2.contourArea(hull):
                c0 = quad.mean(axis=0)
                quad = quad[np.argsort(np.arctan2(quad[:, 1] - c0[1], quad[:, 0] - c0[0]))]   # haut-g, haut-d, bas-d, bas-g
                quad = np.roll(quad, -int(np.argmin(quad.sum(axis=1))), axis=0)
                tl, tr, br, bl = quad
                def angle(p, q, r):
                    u, v_ = p - q, r - q
                    return np.degrees(np.arccos(np.clip(u @ v_ / (np.linalg.norm(u) * np.linalg.norm(v_) + 1e-6), -1, 1)))
                coins = [angle(bl, tl, tr), angle(tl, tr, br), angle(tr, br, bl), angle(br, bl, tl)]
                bw = (np.linalg.norm(tr - tl) + np.linalg.norm(br - bl)) / 2
                bh = (np.linalg.norm(bl - tl) + np.linalg.norm(br - tr)) / 2
                inclin = np.degrees(np.arctan2(tr[1] - tl[1], tr[0] - tl[0]))
                if max(abs(x - 90) for x in coins) < 12 and abs(inclin) < 15 and bw > 20 and bh > 20:
                    dst = np.array([[c0[0] - bw / 2, c0[1] - bh / 2], [c0[0] + bw / 2, c0[1] - bh / 2],
                                    [c0[0] + bw / 2, c0[1] + bh / 2], [c0[0] - bw / 2, c0[1] + bh / 2]], np.float32)
                    P = cv2.getPerspectiveTransform(quad, dst)
                    img = cv2.warpPerspective(img, P, (W, H), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
                    obj = cv2.warpPerspective(obj.astype(np.uint8) * 255, P, (W, H), flags=cv2.INTER_NEAREST) > 0
                    valide = cv2.warpPerspective(valide, P, (W, H), flags=cv2.INTER_NEAREST)
                    plat = True
            if not plat:
                (_, _), (rw, rh), ra = cv2.minAreaRect(hull)
                d = ((ra + 45) % 90) - 45
                if abs(d) > 15:
                    d = 0.0
    a = d - rot          # degrés, sens trigonométrique pour OpenCV
    M = cv2.getRotationMatrix2D((W / 2, H / 2), a, 1.0)
    c, s_ = abs(M[0, 0]), abs(M[0, 1]); NW, NH = int(H * s_ + W * c), int(H * c + W * s_)
    M[0, 2] += NW / 2 - W / 2; M[1, 2] += NH / 2 - H / 2
    img = cv2.warpAffine(img, M, (NW, NH), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    om = cv2.warpAffine(obj.astype(np.uint8) * 255, M, (NW, NH), flags=cv2.INTER_NEAREST) > 0
    ok = cv2.warpAffine(valide, M, (NW, NH), flags=cv2.INTER_NEAREST) > 0
    # 5) recadrage autour du jeu avec une marge, sans sortir de la vraie photo
    ys, xs = np.nonzero(om)
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    # Jeu centré : la même marge des quatre côtés. Si la photo manque d'un côté, la marge diminue partout
    # (plutôt qu'un jeu décalé avec des bords inégaux).
    voulu = int(max(x1 - x0, y1 - y0) * .10)
    dispo = min(x0, NW - 1 - x1, y0, NH - 1 - y1)
    marge = max(0, min(voulu, dispo))
    def dans(X0, X1, Y0, Y1):
        return ok[Y0, X0] and ok[Y0, X1 - 1] and ok[Y1 - 1, X0] and ok[Y1 - 1, X1 - 1]
    while marge > voulu // 3 and not dans(x0 - marge, x1 + 1 + marge, y0 - marge, y1 + 1 + marge):
        marge -= 2
    X0, X1, Y0, Y1 = x0 - marge, x1 + 1 + marge, y0 - marge, y1 + 1 + marge
    if not fiable:        # photo entière (seulement le quart de tour demandé)
        X0, X1, Y0, Y1 = 0, NW, 0, NH
    for _ in range(40 if fiable else 0):   # rogne tant que les coins tombent hors de la photo d'origine
        if ok[Y0, X0] and ok[Y0, X1 - 1] and ok[Y1 - 1, X0] and ok[Y1 - 1, X1 - 1]:
            break
        X0 = min(x0, X0 + 4); X1 = max(x1 + 1, X1 - 4); Y0 = min(y0, Y0 + 4); Y1 = max(y1 + 1, Y1 - 4)
    if carre:   # format carré (vignettes) : on élargit le côté court avec la vraie photo, sans rien inventer
        c_ = max(X1 - X0, Y1 - Y0); c_ = min(c_, NW, NH)
        mx, my = (X0 + X1) / 2, (Y0 + Y1) / 2
        X0 = int(min(max(0, mx - c_ / 2), NW - c_)); Y0 = int(min(max(0, my - c_ / 2), NH - c_)); X1, Y1 = X0 + c_, Y0 + c_
    return finir(img[Y0:Y1, X0:X1], pastille), bool(fiable)


def vignette(data: bytes, cote: int = 640) -> bytes:
    """Petite version d'une photo déjà retouchée, pour les cartes : 10 fois plus légère à télécharger et à décoder."""
    im = Image.open(io.BytesIO(data))
    im.draft("RGB", (cote, cote))   # JPEG : décodé directement à une taille proche, bien plus rapide
    im = ImageOps.exif_transpose(im).convert("RGB")
    im.thumbnail((cote, cote), Image.LANCZOS)
    out = io.BytesIO()
    im.save(out, "JPEG", quality=82, optimize=True, progressive=True)
    return out.getvalue()


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        self.send_response(200 if self.path == "/sante" else 404)
        self.end_headers()
        self.wfile.write(b"ok")

    def do_POST(self):
        chemin, _, q = self.path.partition("?")
        if chemin not in ("/detourer", "/retoucher", "/vignette"):
            self.send_response(404); self.end_headers(); return
        n = int(self.headers.get("Content-Length") or 0)
        if not 0 < n <= MAX:
            self.send_response(413); self.end_headers(); return
        if chemin == "/vignette":   # hors de la file des retouches : une carte ne doit jamais attendre une retouche
            try:
                p = dict(x.split("=", 1) for x in q.split("&") if "=" in x)
                jpg = vignette(self.rfile.read(n), max(120, min(1200, int(p.get("cote", "640")))))
            except Exception as e:
                print("vignette :", e, file=sys.stderr)
                self.send_response(422); self.end_headers(); return
            self.send_response(200)
            self.send_header("Content-Type", "image/jpeg")
            self.send_header("Content-Length", str(len(jpg)))
            self.end_headers()
            self.wfile.write(jpg)
            return
        try:
            corps = self.rfile.read(n)
            fiable = True
            with UN_A_LA_FOIS:
                if chemin == "/retoucher":
                    p = dict(x.split("=", 1) for x in q.split("&") if "=" in x)
                    rot = int(p.get("rot", "0")); rot = rot if rot in (0, 90, 180, 270) else 0
                    if p.get("cadre"):   # gros plan : zoom sur le détail repéré par l'IA (coin, tranche…)
                        png = zoomer(corps, rot, [float(v) for v in p["cadre"].split(",")][:4], "filigrane=1" in q)
                    else:
                        png, fiable = retoucher(corps, rot, "carre=1" in q, "filigrane=1" in q)
                else:
                    png = detourer(corps)
        except Exception as e:  # image illisible
            print("détourage :", e, file=sys.stderr)
            self.send_response(422); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "image/jpeg" if chemin == "/retoucher" else "image/png")
        self.send_header("Content-Length", str(len(png)))
        self.send_header("X-Fiable", "1" if fiable else "0")
        self.end_headers()
        self.wfile.write(png)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "7001"))
    ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
