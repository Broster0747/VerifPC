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

// S7 — estimation : valeur et fourchette (profil particulier par défaut)
let valeurBase = NaN;
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const valInd = premierNombre(doc.getElementById("valInd").textContent);
  valeurBase = valInd;
  check("S7  valeur indicative numérique et positive", Number.isFinite(valInd) && valInd > 50, "valeur : " + valInd);
  const conseilTxt = doc.getElementById("valConseil").textContent;
  const conseil = premierNombre(conseilTxt);
  check("S7b  offre max = valeur de référence (particulier, sans réparation)", Number.isFinite(conseil) && Math.abs(conseil - valInd) <= 1,
    "conseil : " + conseil + " / valeur : " + valInd);
  const fourchette = doc.getElementById("valInd").textContent;
  check("S7c  fourchette indicative affichée", /fourchette/.test(fourchette) && /à calibrer|référence/.test(fourchette), fourchette);
}

// S8 — verdicts prix (modèle V2 : TCO, offre max, écart de négociation)
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const valInd = premierNombre(doc.getElementById("valInd").textContent);
  function verdict(prix) {
    const champ = doc.getElementById("f-prix");
    champ.value = String(prix);
    champ.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
    return doc.getElementById("valVerdict").textContent;
  }
  check("S8a  prix 15 % sous la référence → BON PRIX", verdict(Math.round(valInd * 0.85)).indexOf("BON PRIX") !== -1,
    verdict(Math.round(valInd * 0.85)));
  check("S8b  prix = référence → À NÉGOCIER", verdict(valInd).indexOf("À NÉGOCIER") !== -1, verdict(valInd));
  check("S8c  prix ≫ référence → TROP CHER", verdict(Math.round(valInd * 1.5)).indexOf("TROP CHER") !== -1, verdict(Math.round(valInd * 1.5)));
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

  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Escape", key: "Escape", bubbles: true }));
  const encoreOuverte = modal.style.display;
  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Escape", key: "Escape", bubbles: true }));
  check("S16f  Échap simple garde le test clavier ouvert, double appui ferme",
    encoreOuverte === "block" && modal.style.display === "none", encoreOuverte + " puis " + modal.style.display);

  const srcOk = ["IntlBackslash", "BracketLeft", "ArrowUp", "e.code", "preventDefault", "getUserMedia", "createStereoPanner"]
    .every((s) => html.indexOf(s) !== -1);
  check("S16g  codes physiques AZERTY + media présents dans la source", srcOk);
}

// S17 — bilan retravaillé : badge, plafonnement explicite, colonnes, sticky
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const badge = doc.getElementById("badgeBilan");
  check("S17a  badge bilan PROVISOIRE (0/13) au chargement", !!badge && badge.textContent === "PROVISOIRE (0/13)",
    badge ? badge.textContent : "absent");
  const plaf = doc.getElementById("plafondNote");
  check("S17b  note de plafonnement cachée tant que rien n'est grave", !!plaf && plaf.style.display === "none");
}

{
  const dom = chargerRapport(html);
  setBareme(dom, 0, 1);
  const doc = dom.window.document;
  const plaf = doc.getElementById("plafondNote");
  check("S17c  écran à 1 → note de plafonnement explicite", !!plaf && plaf.style.display === "block" && /Score brut/.test(plaf.textContent),
    plaf ? plaf.textContent : "absente");
  const bloq = doc.getElementById("bloquants");
  const pos = doc.getElementById("positifs");
  check("S17d  colonne « ce qui bloque » nomme les défauts", !!bloq && bloq.querySelectorAll("li").length > 0
    && /(écran|échec|inspection|surveiller)/i.test(bloq.textContent), bloq ? bloq.textContent.slice(0, 80) : "absente");
  check("S17e  colonne « ce qui est bon » peuplée", !!pos && pos.querySelectorAll("li").length > 0);
  const stE = doc.getElementById("sticky-bilan-etat");
  check("S17f  bandeau sticky mis à jour (1/13)", !!stE && /\(1\/13\)/.test(stE.textContent), stE ? stE.textContent : "absent");
}

{
  const dom = chargerRapport(html);
  setTousLesBaremes(dom, 5);
  const doc = dom.window.document;
  const badge = doc.getElementById("badgeBilan");
  check("S17g  inspection complète → badge FINAL", !!badge && badge.textContent === "FINAL", badge ? badge.textContent : "absent");
  const stE = doc.getElementById("sticky-bilan-etat");
  check("S17h  sticky → Bilan final (13/13)", !!stE && /Bilan final \(13\/13\)/.test(stE.textContent), stE ? stE.textContent : "absent");
}

// S18 — module financier V2 : payeur, TCO, profils, devise, import des défauts
{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const valInd = premierNombre(doc.getElementById("valInd").textContent);
  const ajouterRep = (desc, montant, payeur) => {
    doc.getElementById("f-ajoutrep").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
    const lignes = doc.querySelectorAll("#repListe .rep-ligne");
    const der = lignes[lignes.length - 1];
    const d = der.querySelector(".rep-desc");
    d.value = desc;
    d.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
    const m = der.querySelector(".rep-montant");
    m.value = String(montant);
    m.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
    const p = der.querySelector(".rep-payeur");
    p.value = payeur;
    p.dispatchEvent(new dom.window.Event("change", { bubbles: true }));
  };
  ajouterRep("Batterie", 70, "acheteur");
  ajouterRep("Châssis", 30, "vendeur");
  const prix = doc.getElementById("f-prix");
  prix.value = "250";
  prix.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  const tco = premierNombre(doc.getElementById("valTco").textContent);
  check("S18a  TCO = prix + réparations à la charge de l'acheteur", tco === 250 + 70, "TCO : " + tco);
  const repsTxt = doc.getElementById("valReps").textContent;
  check("S18b  parts acheteur / vendeur affichées", /70/.test(repsTxt) && /30/.test(repsTxt), repsTxt);
  const offre = premierNombre(doc.getElementById("valConseil").textContent);
  check("S18c  offre max = référence − réparations acheteur", Math.abs(offre - (valInd - 70)) <= 2,
    "offre : " + offre + " / attendu : " + (valInd - 70));
  const profil = doc.getElementById("f-profil");
  profil.value = "revendeur";
  profil.dispatchEvent(new dom.window.Event("input", { bubbles: true }));
  const offreRev = premierNombre(doc.getElementById("valConseil").textContent);
  check("S18d  profil revendeur → marge de 20 % appliquée", Math.abs(offreRev - Math.round(valInd * 0.8 - 70)) <= 2,
    "offre revendeur : " + offreRev);
  const devise = doc.getElementById("f-devise");
  dom.window.confirm = () => true;
  devise.value = "FCFA (franc CFA)";
  devise.dispatchEvent(new dom.window.Event("change", { bubbles: true }));
  const indFcfa = doc.getElementById("valInd").textContent;
  check("S18e  FCFA affiché sans décimales", !/,\d{2} FCFA/.test(indFcfa) && indFcfa.indexOf("FCFA") !== -1, indFcfa);
  const avant = doc.querySelectorAll("#repListe .rep-ligne").length;
  setBareme(dom, 7, 2);
  doc.getElementById("f-importdefauts").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const apres = doc.querySelectorAll("#repListe .rep-ligne").length;
  check("S18f  import des défauts détectés ajoute des lignes nommées", apres > avant, avant + " → " + apres);
}

// S19 — Lots A/B/C : déduplication, clavier physique, tests par ligne, devise explicite
{
  const patched = patcherSpecs(html, { batterieSante: 40 });
  const dom = chargerRapport(patched);
  const doc = dom.window.document;
  setBareme(dom, 12, 1);
  doc.getElementById("f-importdefauts").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const l1 = doc.querySelectorAll("#repListe .rep-ligne").length;
  doc.getElementById("f-importdefauts").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const l2 = doc.querySelectorAll("#repListe .rep-ligne").length;
  check("S19a  ré-import sans doublon (clé de domaine)", l1 === l2, l1 + " puis " + l2);
  const srcBadges = Array.from(doc.querySelectorAll(".rep-src")).map((b) => b.textContent).join(" | ");
  check("S19b  fusion des sources (Auto + Physique) affichée", /Auto \+ Physique/.test(srcBadges), srcBadges || "aucun badge");
}

{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  doc.querySelector('[data-open-test="clavier"]').dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const rows = doc.querySelectorAll("#kb-grille .kb-row");
  check("S19c  clavier en rangées physiques (6 rangées AZERTY)", rows.length === 6, rows.length + " rangée(s)");
  const numpadAvant = doc.querySelectorAll(".kb-numpad .kb-touche").length;
  const chk = doc.getElementById("kb-numpad");
  chk.checked = true;
  chk.dispatchEvent(new dom.window.Event("change", { bubbles: true }));
  const numpadApres = doc.querySelectorAll(".kb-numpad .kb-touche").length;
  check("S19d  pavé numérique optionnel (17 touches)", numpadAvant === 0 && numpadApres === 17, numpadAvant + " → " + numpadApres);
  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Numpad7", key: "7", bubbles: true }));
  const cpt1 = doc.getElementById("kb-compteur").textContent;
  doc.getElementById("kb-reset").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const cpt2 = doc.getElementById("kb-compteur").textContent;
  check("S19e  compteur numpad + bouton Réinitialiser", /^1 \//.test(cpt1) && /^0 \//.test(cpt2), cpt1 + " puis " + cpt2);
  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Escape", key: "Escape", bubbles: true }));
  const ouverteApres1 = doc.getElementById("modal-test").style.display;
  dom.window.dispatchEvent(new dom.window.KeyboardEvent("keydown", { code: "Escape", key: "Escape", bubbles: true }));
  const fermeeApres2 = doc.getElementById("modal-test").style.display;
  check("S19f  Échap simple = touche testée (modale ouverte), double appui = fermer",
    ouverteApres1 === "block" && fermeeApres2 === "none", ouverteApres1 + " puis " + fermeeApres2);
}

{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  const boutons = doc.querySelectorAll(".test-ligne");
  check("S19g  6 boutons Tester dans les lignes d'inspection", boutons.length === 6, boutons.length + " bouton(s)");
  const btnClavier = doc.querySelector('.test-ligne[data-test="clavier"]');
  btnClavier.dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const ouverte = doc.getElementById("modal-test").style.display;
  doc.getElementById("modal-fermer").dispatchEvent(new dom.window.Event("click", { bubbles: true }));
  const tr = doc.getElementById("ligne-" + btnClavier.getAttribute("data-ligne"));
  const flag = tr ? tr.querySelector(".test-flag") : null;
  const focusSurSlider = doc.activeElement === tr.querySelector("input.bareme");
  check("S19h  fermeture → badge « Test effectué » + focus sur le curseur de la ligne",
    ouverte === "block" && !!flag && /Test effectué/.test(flag.textContent) && focusSurSlider,
    "ouverte=" + ouverte + " flag=" + !!flag + " focus=" + focusSurSlider);
}

{
  const dom = chargerRapport(html);
  const doc = dom.window.document;
  dom.window.confirm = () => true;
  const avant = premierNombre(doc.getElementById("valInd").textContent);
  const devise = doc.getElementById("f-devise");
  devise.value = "FCFA (franc CFA)";
  devise.dispatchEvent(new dom.window.Event("change", { bubbles: true }));
  const apresTxt = doc.getElementById("valInd").textContent;
  const apres = premierNombre(apresTxt);
  check("S19i  changement de devise confirmé : chiffres conservés, libellé FCFA",
    apres === avant && apresTxt.indexOf("FCFA") !== -1, apresTxt.slice(0, 70));
}

// ------------------------------------------------------------------ bilan

console.log("");
console.log("=== RÉSULTAT : " + passCount + " PASS / " + failCount + " FAIL ===");
if (failCount > 0) {
  console.log("Scénarios en échec :");
  failures.forEach((f) => console.log("  - " + f));
  process.exit(1);
}
