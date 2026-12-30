// Harnais de tests du rapport HTML d'AchatPC — exécute le vrai JavaScript du
// rapport dans jsdom et vérifie les comportements clés (curseurs 1–5, avis,
// estimation, verdicts prix, classes CPU, persistance).
//
// Usage :
//   node harnais_rapport.mjs <chemin_rapport.html>
//   node harnais_rapport.mjs            (génère un rapport via AchatPC.ps1 -AutoTest)
//
// Sortie : liste de scénarios PASS/FAIL, code de sortie 1 si au moins un FAIL.

import { readFileSync, existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { JSDOM } from "jsdom";

const racine = join(dirname(fileURLToPath(import.meta.url)), "..");
const scriptPS = join(racine, "AchatPC.ps1");

// ---------------------------------------------------------------- utilitaires

let passCount = 0;
let failCount = 0;
const failures = [];

function check(nom, condition, detail) {
  if (condition) {
    passCount++;
    console.log("PASS  " + nom);
  } else {
    failCount++;
    failures.push(nom + (detail ? " — " + detail : ""));
    console.log("FAIL  " + nom + (detail ? " — " + detail : ""));
  }
}

function premierNombre(texte) {
  const m = String(texte ?? "").match(/-?\d+(?:[.,]\d+)?/);
  return m ? parseFloat(m[0].replace(",", ".")) : NaN;
}

function chargerRapport(html, options = {}) {
  const dom = new JSDOM(html, {
    runScripts: "dangerously",
    url: "http://localhost/",
    pretendToBeVisual: true,
    beforeParse(window) {
      if (options.graine) {
        for (const [cle, valeur] of Object.entries(options.graine)) {
          window.localStorage.setItem(cle, valeur);
        }
      }
    },
  });
  return dom;
}

function setBareme(dom, index, valeur) {
  const sl = dom.window.document.querySelector(`input.bareme[data-bareme="${index}"]`);
  if (!sl) throw new Error(`curseur ${index} introuvable`);
  sl.value = String(valeur);
  sl.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
}

function setTousLesBaremes(dom, valeur) {
  const tous = dom.window.document.querySelectorAll("input.bareme");
  tous.forEach((sl) => {
    sl.value = String(valeur);
    sl.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  });
  return tous.length;
}

function patcherSpecs(html, modifications) {
  const m = html.match(/var SPECS = (\{.*?\});/);
  if (!m) throw new Error("SPECS introuvable dans le rapport");
  const specs = JSON.parse(m[1]);
  Object.assign(specs, modifications);
  return html.replace(m[0], "var SPECS = " + JSON.stringify(specs) + ";");
}

// ------------------------------------------------------------------ chargement

let html;
if (process.argv[2]) {
  if (!existsSync(process.argv[2])) {
    console.error("Rapport introuvable : " + process.argv[2]);
    process.exit(2);
  }
  html = readFileSync(process.argv[2], "utf-8");
} else {
  const pwsh = process.platform === "win32" ? "pwsh.exe" : (existsSync("/tmp/pwsh/pwsh") ? "/tmp/pwsh/pwsh" : "pwsh");
  console.log("Génération d'un rapport via AchatPC.ps1 -AutoTest ...");
  const env = { ...process.env, DOTNET_SYSTEM_GLOBALIZATION_INVARIANT: "1" };
  const dossierTemp = tmpdir();
  execFileSync(pwsh, ["-NoProfile", "-File", scriptPS, "-AutoTest"], { env, cwd: dossierTemp, stdio: ["ignore", "pipe", "inherit"] });
  html = readFileSync(join(dossierTemp, "AchatPC_rapport_exemple.html"), "utf-8");
}

// ------------------------------------------------------------------ scénarios

// S1 — structure du rapport
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  check("S1a  13 curseurs d'inspection présents", doc.querySelectorAll("input.bareme").length === 13,
    "trouvés : " + doc.querySelectorAll("input.bareme").length);
  check("S1b  SPECS injectés et parsés", /var SPECS = \{"cpu":"[^"]+"/.test(html));
  check("S1c  jauges et avis présents", !!doc.getElementById("valGlobale") && !!doc.getElementById("avisBox"));
  check("S1d  section estimation de prix présente", !!doc.getElementById("valInd") && !!doc.getElementById("f-prix"));
}

// S2 — tout à 5 → Bon candidat
{
  const dom = chargerRapport(html);
  setTousLesBaremes(dom, 5);
  const avis = dom.window.document.getElementById("avisBox").textContent;
  check("S2  tout à 5 → Bon candidat", avis.indexOf("Bon candidat") !== -1, "avis : " + avis);
  const sauvegarde = dom.window.localStorage.getItem("achatpc-evaluation");
  check("S2b  évaluations persistées", !!sauvegarde && sauvegarde.indexOf("5") !== -1);
}

// S3 — écran (zone 0, poids 3) à 1 → À éviter
{
  const dom = chargerRapport(html);
  setBareme(dom, 0, 1);
  const avis = dom.window.document.getElementById("avisBox").textContent;
  check("S3  écran à 1 → À éviter", avis.indexOf("À éviter") !== -1, "avis : " + avis);
}

// S4 — audio (zone 7, poids 1) à 2 → À négocier
{
  const dom = chargerRapport(html);
  setBareme(dom, 7, 2);
  const avis = dom.window.document.getElementById("avisBox").textContent;
  check("S4  audio à 2 → À négocier", avis.indexOf("À négocier") !== -1, "avis : " + avis);
}

// S5 — tout à 3 → À négocier
{
  const dom = chargerRapport(html);
  setTousLesBaremes(dom, 3);
  const avis = dom.window.document.getElementById("avisBox").textContent;
  check("S5  tout à 3 → À négocier", avis.indexOf("À négocier") !== -1, "avis : " + avis);
}

// S6 — tout à 0 → Bilan provisoire
{
  const dom = chargerRapport(html);
  const n = setTousLesBaremes(dom, 0);
  const avis = dom.window.document.getElementById("avisBox").textContent;
  check("S6  tout à 0 → Bilan provisoire", avis.indexOf("provisoire") !== -1, "avis : " + avis);
  const inspect = dom.window.document.getElementById("valInspect").textContent;
  check("S6b  score inspection indéterminé (–)", inspect.trim() === "–", "valeur : " + inspect);
  void n;
}

// S7 — estimation : valeur et fourchette
let valeurBase = NaN;
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const valInd = premierNombre(doc.getElementById("valInd").textContent);
  valeurBase = valInd;
  check("S7  valeur indicative numérique et positive", Number.isFinite(valInd) && valInd > 50, "valeur : " + valInd);
  const conseilTxt = doc.getElementById("valConseil").textContent;
  const conseil = premierNombre(conseilTxt);
  check("S7b  prix conseillé ≈ 0,9 × valeur", Number.isFinite(conseil) && Math.abs(conseil - 0.9 * valInd) <= 1,
    "conseil : " + conseil + " / valeur : " + valInd);
}

// S8 — verdicts prix (relatifs au conseil calculé)
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const conseil = premierNombre(doc.getElementById("valConseil").textContent);
  const net = conseil / 0.9;
  function verdict(prix) {
    const champ = doc.getElementById("f-prix");
    champ.value = String(prix);
    champ.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
    return doc.getElementById("valVerdict").textContent;
  }
  check("S8a  prix ≤ conseillé → BON PRIX", verdict(conseil).indexOf("BON PRIX") !== -1);
  check("S8b  prix entre conseil et net → À NÉGOCIER", verdict(Math.round((conseil + net) / 2)).indexOf("À NÉGOCIER") !== -1);
  check("S8c  prix ≫ net → TROP CHER", verdict(Math.round(conseil * 2)).indexOf("TROP CHER") !== -1);
}

// S9 — classes CPU (via substitution SPECS, comparaisons relatives)
{
  const cpus = {
    "i5-1235U": "Intel(R) Core(TM) i5-1235U",
    "i5-8250U": "Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz",
    "Celeron": "Intel Celeron N4020 CPU @ 1.10GHz",
    "Ryzen 5500U": "AMD Ryzen 5 5500U with Radeon Graphics",
  };
  const valeurs = {};
  for (const [nom, modele] of Object.entries(cpus)) {
    const dom = chargerRapport(patcherSpecs(html, { cpu: modele }));
    valeurs[nom] = premierNombre(dom.window.document.getElementById("valInd").textContent);
  }
  check("S9a  i5-1235U (gén. 12) > i5-8250U (gén. 8)", valeurs["i5-1235U"] > valeurs["i5-8250U"],
    JSON.stringify(valeurs));
  check("S9b  i5-8250U > Celeron", valeurs["i5-8250U"] > valeurs["Celeron"]);
  check("S9c  Ryzen 5500U ≈ i5-8250U (même tier B)", Math.abs(valeurs["Ryzen 5500U"] - valeurs["i5-8250U"]) <= 1);
}

// S10 — persistance entre deux chargements
{
  const dom1 = chargerRapport(html);
  setBareme(dom1, 3, 4); // clavier à 4
  setBareme(dom1, 0, 5); // écran à 5
  const graine = {};
  for (let i = 0; i < dom1.window.localStorage.length; i++) {
    const cle = dom1.window.localStorage.key(i);
    graine[cle] = dom1.window.localStorage.getItem(cle);
  }
  check("S10a  achatpc-evaluation sauvegardée", !!graine["achatpc-evaluation"]);
  const dom2 = chargerRapport(html, { graine });
  const clavier = dom2.window.document.querySelector('input.bareme[data-bareme="3"]').value;
  const ecran = dom2.window.document.querySelector('input.bareme[data-bareme="0"]').value;
  check("S10b  évaluations restaurées au rechargement", clavier === "4" && ecran === "5",
    "clavier : " + clavier + " / écran : " + ecran);
}

// S11 — batterie et GPU dédié pris en compte dans l'estimation
{
  const sansGpu = chargerRapport(patcherSpecs(html, { gpuDedie: false }));
  const avecGpu = chargerRapport(html);
  const vSans = premierNombre(sansGpu.window.document.getElementById("valInd").textContent);
  const vAvec = premierNombre(avecGpu.window.document.getElementById("valInd").textContent);
  check("S11  GPU dédié augmente la valeur", vAvec > vSans, "avec : " + vAvec + " / sans : " + vSans);
}

// S12 — bandeau juridique toujours présent
{
  const dom = chargerRapport(html);
  const bandeau = dom.window.document.querySelector(".bandeau-legal");
  check("S12  bandeau de non-garantie présent", !!bandeau && bandeau.textContent.indexOf("informatif") !== -1);
}

// S13 — marque blanche (démo AutoTest) affichée en tête
{
  const dom = chargerRapport(html);
  const bande = dom.window.document.querySelector(".boutique-band");
  check("S13  bande boutique (marque blanche) présente", !!bande && bande.textContent.indexOf("Boutique Exemple") !== -1,
    bande ? bande.textContent.slice(0, 60) : "absente");
}

// S14 — cartes S.M.A.R.T. façon CrystalDiskInfo (démo AutoTest)
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const cartes = doc.querySelectorAll(".smart-mesures");
  const mesures = doc.querySelectorAll(".smart-mesure");
  const nvmeTemp = Array.from(mesures).some((m) => m.textContent.indexOf("60 °C") !== -1);
  const bruts = doc.body.textContent.indexOf("attributs S.M.A.R.T. bruts") !== -1;
  check("S14a  cartes S.M.A.R.T. présentes (2 disques)", cartes.length === 2, "trouvées : " + cartes.length);
  check("S14b  4 compteurs par disque", mesures.length >= 8, "trouvées : " + mesures.length);
  check("S14c  température NVMe 60 °C affichée", nvmeTemp);
  check("S14d  attributs bruts dépliables", bruts);
}

// S15 — alertes vides jamais affichées (filtre central)
{
  const dom = chargerRapport(html);
  const alertes = Array.from(dom.window.document.querySelectorAll(".alerte"));
  const vides = alertes.filter((a) => a.textContent.replace("Alerte :", "").trim().length === 0);
  check("S15  aucune alerte vide dans le rapport", vides.length === 0, vides.length + " alerte(s) vide(s)");
}

// S16 — tests interactifs intégrés (barre, modale, clavier AZERTY sur e.code)
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const boutons = doc.querySelectorAll("[data-open-test]");
  const modal = doc.getElementById("modal-test");
  check("S16a  barre de 6 tests interactifs présente", boutons.length === 6, "trouvés : " + boutons.length);
  check("S16b  modale des tests cachée au chargement", !!modal && modal.style.display === "none",
    modal ? modal.style.display : "absente");

  const btnClavier = doc.querySelector('[data-open-test="clavier"]');
  btnClavier.dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const compteur = doc.getElementById("kb-compteur");
  check("S16c  ouverture du test clavier (modale visible)", modal.style.display === "block", modal.style.display);
  check("S16d  compteur clavier initial 0 / N", !!compteur && /^0 \/ \d+ touches détectées$/.test(compteur.textContent),
    compteur ? compteur.textContent : "absent");

  const evBack = new dom.window.KeyboardEvent("keydown", { code: "Backspace", key: "Backspace", bubbles: true });
  dom.window.dispatchEvent(evBack);
  const apres1 = compteur.textContent;
  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Backspace", key: "Backspace", bubbles: true }));
  check("S16e  touche Backspace détectée via e.code (comptée une seule fois)", /^1 \/ \d+/.test(apres1) && /^1 \/ \d+/.test(compteur.textContent),
    apres1 + " puis " + compteur.textContent);

  const evEsc = new dom.window.KeyboardEvent("keydown", { code: "Escape", key: "Escape", bubbles: true });
  dom.window.dispatchEvent(evEsc);
  check("S16f  fermeture de la modale par Échap", modal.style.display === "none", modal.style.display);

  const srcOk = ["IntlBackslash", "BracketLeft", "ArrowUp", "e.code", "preventDefault", "getUserMedia", "createStereoPanner"]
    .every((s) => html.indexOf(s) !== -1);
  check("S16g  codes physiques AZERTY + media présents dans la source", srcOk);
}

// ------------------------------------------------------------------ bilan

console.log("");
console.log("=== RÉSULTAT : " + passCount + " PASS / " + failCount + " FAIL ===");
if (failCount > 0) {
  console.log("Scénarios en échec :");
  failures.forEach((f) => console.log("  - " + f));
  process.exit(1);
}
