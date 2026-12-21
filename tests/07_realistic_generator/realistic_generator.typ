// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2, Anhang D.3
//  KI      : In Zusammenarbeit von Mensch und KI erstellt (Mischform).
// ==============================================================================
/*
 * Benchmark 07: Rezeptsammlung (procedural German cookbook generator)
 *
 * Entry points: `render-bench(loom, weave, inputs:, defaults:)` and
 * `make-bench(loom, ..knobs) -> (doc, injector, max-passes, expected)`.
 *
 * Defaults: `realistic-defaults` = (num-elements: 12000, max-depth: 7),
 * other knobs from cm.knob-defaults. `ctx.book.data` is boxed in `metadata`
 * so Typst caches its argument hash across closure calls.
 */

#import "../common.typ" as cm

/// Generator defaults on top of cm.knob-defaults (see the module header).
#let realistic-defaults = (num-elements: 12000, max-depth: 7)

#let _accent = rgb("#1d5c87")
#let _muted = luma(95)
#let _nb = cm.nbsp


// ============================================================================
// Static domain data
// ============================================================================

#let _groups = (
  "Obst & Gemüse",
  "Kühlregal & Eier",
  "Fleisch & Fisch",
  "Trockensortiment & Konserven",
  "Öle, Brühen & Wein",
  "Kräuter & Gewürze",
)

// Ingredient catalog in shopping-list order (group, then alphabetical).
// Columns: name, plural (pieces only), unit, pack size, pack price (cents),
// kcal per `per` units, per, base amount lo..hi (for the base servings),
// rounding step, group index.
#let _catalog = {
  let rows = (
    ("Apfel", "Äpfel", "Stk", 1, 45, 80, 1, 1, 4, 1, 0),
    ("Blattspinat", none, "g", 1000, 598, 23, 100, 150, 400, 50, 0),
    ("Brokkoli", none, "g", 1000, 349, 34, 100, 200, 500, 50, 0),
    ("Champignons", none, "g", 1000, 598, 22, 100, 150, 400, 50, 0),
    ("Erdbeeren", none, "g", 1000, 798, 32, 100, 200, 500, 50, 0),
    ("Hokkaidokürbis", none, "g", 1000, 199, 26, 100, 300, 800, 50, 0),
    ("Ingwer", none, "g", 1000, 699, 80, 100, 10, 40, 5, 0),
    ("Kartoffeln", none, "g", 1000, 179, 77, 100, 300, 1000, 50, 0),
    ("Knoblauchzehe", "Knoblauchzehen", "Stk", 1, 9, 4, 1, 1, 4, 1, 0),
    ("Lauch", none, "g", 1000, 249, 31, 100, 100, 300, 10, 0),
    ("Möhren", none, "g", 1000, 129, 41, 100, 100, 400, 10, 0),
    ("Paprikaschote", "Paprikaschoten", "Stk", 1, 79, 45, 1, 1, 3, 1, 0),
    ("Rotkohl", none, "g", 1000, 149, 29, 100, 300, 800, 50, 0),
    ("Staudensellerie", none, "g", 1000, 299, 16, 100, 100, 250, 10, 0),
    ("Tomaten", none, "g", 1000, 349, 18, 100, 200, 600, 50, 0),
    ("Zitrone", "Zitronen", "Stk", 1, 49, 20, 1, 1, 2, 1, 0),
    ("Zucchini", none, "g", 1000, 219, 19, 100, 150, 500, 50, 0),
    ("Zwiebel", "Zwiebeln", "Stk", 1, 18, 40, 1, 1, 3, 1, 0),
    ("Butter", none, "g", 250, 249, 741, 100, 20, 150, 10, 1),
    ("Ei", "Eier", "Stk", 1, 32, 80, 1, 1, 4, 1, 1),
    ("Feta", none, "g", 200, 219, 264, 100, 100, 200, 50, 1),
    ("Mozzarella", none, "g", 125, 109, 254, 100, 125, 250, 25, 1),
    ("Naturjoghurt", none, "g", 500, 99, 61, 100, 100, 400, 50, 1),
    ("Parmesan", none, "g", 150, 349, 392, 100, 30, 100, 10, 1),
    ("Schlagsahne", none, "ml", 200, 119, 292, 100, 100, 250, 50, 1),
    ("Schmand", none, "g", 200, 89, 240, 100, 100, 200, 50, 1),
    ("Speisequark", none, "g", 500, 149, 67, 100, 150, 500, 50, 1),
    ("Vollmilch", none, "ml", 1000, 119, 64, 100, 100, 500, 50, 1),
    ("Bauchspeck", none, "g", 1000, 1290, 400, 100, 50, 150, 10, 2),
    ("Garnelen", none, "g", 1000, 2990, 90, 100, 150, 300, 50, 2),
    ("Hähnchenbrustfilet", none, "g", 1000, 1190, 110, 100, 300, 700, 50, 2),
    ("Kabeljaufilet", none, "g", 1000, 2290, 80, 100, 300, 600, 50, 2),
    ("Lachsfilet", none, "g", 1000, 2490, 200, 100, 300, 600, 50, 2),
    ("Rinderhackfleisch", none, "g", 1000, 998, 250, 100, 250, 600, 50, 2),
    ("Rinderhüfte", none, "g", 1000, 2990, 118, 100, 400, 800, 50, 2),
    ("Schweinefilet", none, "g", 1000, 1490, 120, 100, 300, 600, 50, 2),
    ("Backpulver", none, "g", 15, 25, 100, 100, 5, 15, 5, 3),
    ("Basmatireis", none, "g", 1000, 349, 350, 100, 150, 300, 50, 3),
    ("gemahlene Mandeln", none, "g", 200, 349, 600, 100, 50, 150, 10, 3),
    ("Haferflocken", none, "g", 500, 89, 370, 100, 50, 200, 10, 3),
    ("Honig", none, "g", 500, 549, 300, 100, 20, 80, 10, 3),
    ("Kichererbsen", none, "g", 400, 99, 120, 100, 200, 400, 50, 3),
    ("Kokosmilch", none, "ml", 400, 179, 180, 100, 200, 400, 50, 3),
    ("passierte Tomaten", none, "g", 500, 89, 30, 100, 200, 500, 50, 3),
    ("rote Linsen", none, "g", 500, 229, 330, 100, 150, 300, 50, 3),
    ("Semmelbrösel", none, "g", 400, 129, 355, 100, 30, 100, 10, 3),
    ("Spaghetti", none, "g", 500, 129, 359, 100, 250, 500, 50, 3),
    ("Speisestärke", none, "g", 400, 119, 350, 100, 10, 40, 5, 3),
    ("Walnusskerne", none, "g", 200, 399, 650, 100, 30, 100, 10, 3),
    ("Weizenmehl", none, "g", 1000, 89, 348, 100, 100, 500, 10, 3),
    ("Zartbitterschokolade", none, "g", 100, 129, 540, 100, 50, 200, 10, 3),
    ("Zucker", none, "g", 1000, 129, 400, 100, 30, 200, 10, 3),
    ("Aceto balsamico", none, "ml", 500, 249, 90, 100, 10, 40, 5, 4),
    ("Gemüsebrühe", none, "ml", 1000, 59, 5, 100, 250, 1000, 50, 4),
    ("Olivenöl", none, "ml", 750, 899, 820, 100, 20, 60, 10, 4),
    ("Rotwein", none, "ml", 750, 499, 75, 100, 100, 250, 50, 4),
    ("Weißwein", none, "ml", 750, 449, 70, 100, 100, 250, 50, 4),
    ("Basilikum", none, "g", 25, 149, 23, 100, 5, 20, 5, 5),
    ("Currypulver", none, "g", 50, 199, 325, 100, 5, 15, 5, 5),
    ("Dill", none, "g", 25, 99, 43, 100, 5, 20, 5, 5),
    ("Paprikapulver", none, "g", 50, 149, 280, 100, 5, 15, 5, 5),
    ("Petersilie", none, "g", 30, 99, 36, 100, 10, 30, 5, 5),
    ("Schnittlauch", none, "g", 25, 99, 27, 100, 5, 20, 5, 5),
    ("Zimt", none, "g", 40, 169, 250, 100, 5, 10, 5, 5),
  )
  let out = ()
  for (i, r) in rows.enumerate() {
    let (n, pl, u, pack, price, kc, kd, lo, hi, st, grp) = r
    out.push((i: i, n: n, pl: pl, u: u, pack: pack, price: price, kc: kc, kd: kd, lo: lo, hi: hi, st: st, grp: grp))
  }
  out
}

#let _cat = {
  let d = (:)
  for c in _catalog { d.insert(c.n, c) }
  d
}

// Chapters: name, sweet (selects garnish and pantry lists), ingredient
// pool, dishes (name, main ingredient from the pool), qualifiers (empty =
// plain name).
#let _chapters = (
  (
    "Vorspeisen & Salate",
    false,
    ("Tomaten", "Mozzarella", "Zucchini", "Paprikaschote", "Zwiebel", "Knoblauchzehe", "Olivenöl",
      "Aceto balsamico", "Garnelen", "Feta", "Basilikum", "Zitrone", "Möhren", "Naturjoghurt",
      "Blattspinat", "Walnusskerne", "Apfel", "Kichererbsen"),
    (("Tomaten-Mozzarella-Salat", "Mozzarella"), ("Bruschetta", "Tomaten"), ("Gefüllte Paprika", "Paprikaschote"), ("Rohkostsalat", "Möhren"), ("Garnelenspieße", "Garnelen"), ("Hummus", "Kichererbsen"), ("Zucchini-Carpaccio", "Zucchini"), ("Bauernsalat", "Feta"), ("Waldorfsalat", "Apfel"), ("Spinatsalat", "Blattspinat"), ("Antipasti-Teller", "Zucchini")),
    ("mit Balsamico", "mit Walnüssen", "mit Kräuterdip", "nach Hausart", "mit Joghurtdressing", ""),
  ),
  (
    "Suppen & Eintöpfe",
    false,
    ("Kartoffeln", "Möhren", "Lauch", "Staudensellerie", "Zwiebel", "Knoblauchzehe", "Gemüsebrühe",
      "Schlagsahne", "rote Linsen", "Hokkaidokürbis", "Kokosmilch", "Ingwer", "Bauchspeck",
      "passierte Tomaten", "Butter", "Petersilie", "Currypulver", "Rinderhackfleisch"),
    (("Kartoffelsuppe", "Kartoffeln"), ("Linsensuppe", "rote Linsen"), ("Kürbiscremesuppe", "Hokkaidokürbis"), ("Tomatensuppe", "passierte Tomaten"), ("Gulaschsuppe", "Rinderhackfleisch"), ("Minestrone", "Möhren"), ("Möhren-Ingwer-Suppe", "Möhren"), ("Lauchcremesuppe", "Lauch"), ("Gemüseeintopf", "Staudensellerie"), ("Linsen-Dal", "rote Linsen")),
    ("mit Croûtons", "mit Speck", "mit Kokosmilch", "nach Omas Art", "mit Kräutern", ""),
  ),
  (
    "Hauptgerichte mit Fleisch",
    false,
    ("Rinderhüfte", "Hähnchenbrustfilet", "Schweinefilet", "Rinderhackfleisch", "Bauchspeck", "Zwiebel",
      "Knoblauchzehe", "Rotwein", "Schlagsahne", "Champignons", "Paprikaschote", "passierte Tomaten",
      "Butter", "Weizenmehl", "Möhren", "Paprikapulver", "Olivenöl", "Staudensellerie"),
    (("Rinderroulade", "Rinderhüfte"), ("Hähnchengeschnetzeltes", "Hähnchenbrustfilet"), ("Schweinefilet im Speckmantel", "Schweinefilet"), ("Frikadellen", "Rinderhackfleisch"), ("Gulasch", "Rinderhüfte"), ("Hähnchen-Curry", "Hähnchenbrustfilet"), ("Bolognese", "Rinderhackfleisch"), ("Schmorbraten", "Rinderhüfte"), ("Rahmgeschnetzeltes", "Schweinefilet"), ("Hackbraten", "Rinderhackfleisch")),
    ("mit Pilzrahmsauce", "in Rotweinsauce", "mit Paprika", "nach Jägerart", "mit Kräuterkruste", ""),
  ),
  (
    "Fisch & Meeresfrüchte",
    false,
    ("Lachsfilet", "Kabeljaufilet", "Garnelen", "Zitrone", "Weißwein", "Schlagsahne", "Blattspinat",
      "Basmatireis", "Butter", "Knoblauchzehe", "Dill", "Kartoffeln", "Zucchini", "Tomaten", "Olivenöl",
      "Ingwer", "Kokosmilch"),
    (("Lachsfilet", "Lachsfilet"), ("Kabeljaufilet", "Kabeljaufilet"), ("Garnelenpfanne", "Garnelen"), ("Fischcurry", "Kabeljaufilet"), ("Lachs-Spinat-Lasagne", "Lachsfilet"), ("Fischfrikadellen", "Kabeljaufilet"), ("Fischsuppe", "Kabeljaufilet"), ("Garnelen-Risotto", "Garnelen")),
    ("auf Blattspinat", "mit Zitronenbutter", "in Weißweinsauce", "mit Dillsauce", "aus dem Ofen", ""),
  ),
  (
    "Vegetarische Hauptgerichte",
    false,
    ("rote Linsen", "Kichererbsen", "Blattspinat", "Brokkoli", "Zucchini", "Paprikaschote", "Champignons",
      "Mozzarella", "Parmesan", "Ei", "Basmatireis", "Spaghetti", "Kokosmilch", "passierte Tomaten",
      "Feta", "Hokkaidokürbis", "Zwiebel", "Knoblauchzehe", "Currypulver"),
    (("Gemüsecurry", "Brokkoli"), ("Spinatlasagne", "Blattspinat"), ("Gemüsepfanne", "Zucchini"), ("Kichererbsen-Curry", "Kichererbsen"), ("Pilzrisotto", "Champignons"), ("Spaghetti mit Tomatensauce", "Spaghetti"), ("Ofengemüse", "Hokkaidokürbis"), ("Brokkoli-Auflauf", "Brokkoli"), ("Kürbisrisotto", "Hokkaidokürbis"), ("Linsenbolognese", "rote Linsen")),
    ("mit Feta", "mit Parmesan", "mit Kokosmilch", "aus dem Ofen", "mit Kräuterquark", ""),
  ),
  (
    "Beilagen",
    false,
    ("Kartoffeln", "Basmatireis", "Spaghetti", "Butter", "Vollmilch", "Weizenmehl", "Ei", "Semmelbrösel",
      "Rotkohl", "Möhren", "Brokkoli", "Apfel", "Zwiebel", "Petersilie", "Schlagsahne", "Parmesan"),
    (("Kartoffelpüree", "Kartoffeln"), ("Bratkartoffeln", "Kartoffeln"), ("Kartoffelgratin", "Kartoffeln"), ("Apfelrotkohl", "Rotkohl"), ("Semmelknödel", "Semmelbrösel"), ("Spätzle", "Weizenmehl"), ("Butterreis", "Basmatireis"), ("Glasierte Möhren", "Möhren"), ("Brokkoligemüse", "Brokkoli"), ("Kartoffelklöße", "Kartoffeln")),
    ("mit Butter", "nach Hausart", "mit Kräutern", "klassisch", ""),
  ),
  (
    "Saucen & Dips",
    false,
    ("Schlagsahne", "Butter", "Weizenmehl", "Gemüsebrühe", "Weißwein", "Schmand", "Naturjoghurt",
      "Knoblauchzehe", "Schnittlauch", "Petersilie", "passierte Tomaten", "Zwiebel", "Speisequark", "Dill",
      "Basilikum", "Olivenöl", "Currypulver", "Zitrone", "Rotwein", "Vollmilch"),
    (("Sauce Hollandaise", "Butter"), ("Tomatensauce", "passierte Tomaten"), ("Kräuterquark", "Speisequark"), ("Tzatziki", "Naturjoghurt"), ("Currysauce", "Currypulver"), ("Béchamelsauce", "Vollmilch"), ("Basilikumpesto", "Basilikum"), ("Senf-Dill-Sauce", "Dill"), ("Rotweinsauce", "Rotwein"), ("Knoblauchdip", "Knoblauchzehe")),
    ("klassisch", "mit frischen Kräutern", "vegetarisch", ""),
  ),
  (
    "Desserts",
    true,
    ("Speisequark", "Schlagsahne", "Zucker", "Erdbeeren", "Apfel", "Zartbitterschokolade", "Ei", "Vollmilch",
      "Speisestärke", "Butter", "Honig", "gemahlene Mandeln", "Naturjoghurt", "Zitrone", "Zimt"),
    (("Mousse au Chocolat", "Zartbitterschokolade"), ("Erdbeer-Tiramisu", "Erdbeeren"), ("Apfelstrudel", "Apfel"), ("Quarkspeise", "Speisequark"), ("Panna cotta", "Schlagsahne"), ("Vanillepudding", "Vollmilch"), ("Kaiserschmarrn", "Ei"), ("Rote Grütze", "Erdbeeren"), ("Bratapfel", "Apfel"), ("Crème brûlée", "Schlagsahne")),
    ("mit Vanillesauce", "mit Erdbeeren", "mit Zimt", "nach Omas Art", ""),
  ),
  (
    "Kuchen & Gebäck",
    true,
    ("Weizenmehl", "Zucker", "Butter", "Ei", "Vollmilch", "Backpulver", "Apfel", "Speisequark",
      "gemahlene Mandeln", "Zartbitterschokolade", "Walnusskerne", "Haferflocken", "Zimt", "Schlagsahne",
      "Honig", "Zitrone"),
    (("Apfelkuchen", "Apfel"), ("Käsekuchen", "Speisequark"), ("Marmorkuchen", "Weizenmehl"), ("Rührkuchen", "Weizenmehl"), ("Nusskuchen", "Walnusskerne"), ("Streuselkuchen", "Butter"), ("Schokoladenkuchen", "Zartbitterschokolade"), ("Hafercookies", "Haferflocken"), ("Zitronenkuchen", "Zitrone"), ("Mandelhörnchen", "gemahlene Mandeln")),
    ("vom Blech", "mit Streuseln", "mit Sahne", "nach Omas Art", ""),
  ),
  (
    "Brot & Frühstück",
    true,
    ("Weizenmehl", "Haferflocken", "Vollmilch", "Naturjoghurt", "Honig", "Walnusskerne", "Butter", "Ei",
      "Apfel", "Speisequark", "Erdbeeren", "Zucker", "Backpulver", "Bauchspeck", "Tomaten", "Schnittlauch"),
    (("Bircher Müsli", "Haferflocken"), ("Rührei", "Ei"), ("Pfannkuchen", "Weizenmehl"), ("Quarkbrötchen", "Speisequark"), ("Porridge", "Haferflocken"), ("Waffeln", "Weizenmehl"), ("Granola", "Haferflocken"), ("Omelett", "Ei"), ("Frühstücksbrötchen", "Weizenmehl"), ("Overnight Oats", "Haferflocken")),
    ("mit Beeren", "mit Speck", "mit Honig", "mit Schnittlauch", ""),
  ),
)

// Every dish's main ingredient must be part of its chapter's pool.
#let _dishes-checked = {
  for (cn, _, pool, dishes, _) in _chapters {
    for (d, m) in dishes { assert(m in pool, message: "07: main ingredient " + m + " of " + d + " not in " + cn) }
  }
  true
}

// Render-only garnish entries (dative, used as "mit ..."): name, base
// amount in g for four servings (shown, not counted).
#let _garnish-savory = (
  ("Schnittlauchröllchen", 5),
  ("glatter Petersilie", 5),
  ("Kresse", 3),
  ("frischem Dill", 3),
  ("gerösteter Sesamsaat", 5),
  ("Chiliflocken", 1),
  ("Zitronenabrieb", 2),
  ("gerösteten Kürbiskernen", 10),
)
#let _garnish-sweet = (
  ("Puderzucker", 10),
  ("frischer Minze", 3),
  ("Kakaopulver", 5),
  ("Zitronenabrieb", 2),
  ("gehackten Pistazien", 10),
  ("gerösteten Mandelblättchen", 10),
)

// Static pantry seasonings (dative, used as "mit ..."; not reactive, not
// counted).
#let _pantry-savory = (
  "1 Prise Salz",
  "frisch gemahlenem Pfeffer",
  "1 Prise Zucker",
  "1 Spritzer Zitronensaft",
  "etwas Muskatnuss",
  "1 TL Senf",
  "1 Lorbeerblatt",
  "1 Messerspitze Cayennepfeffer",
  "etwas Kümmel",
  "1 Schuss Weißweinessig",
  "1 Prise Chiliflocken",
  "1 TL getrocknetem Oregano",
)
#let _pantry-sweet = (
  "1 Prise Salz",
  "1 Päckchen Vanillezucker",
  "1 Prise Zimt",
  "etwas Vanillemark",
  "etwas abgeriebener Zitronenschale",
  "1 Spritzer Zitronensaft",
  "1 Prise Kardamom",
)

// Sentence frames: prefix + list of mentions + suffix.
#let _templates-savory = (
  ("Zunächst ", " in eine große Schüssel geben und gründlich verrühren."),
  ("Anschließend ", " hinzufügen und alles gut vermengen."),
  ("In einem Topf ", " bei mittlerer Hitze anschwitzen."),
  ("Portionsweise ", " unterrühren, bis eine glatte Masse entsteht."),
  ("In einer Pfanne ", " kurz anbraten."),
  ("Danach ", " zugeben und bei geringer Hitze köcheln lassen."),
  ("Zum Schluss ", " vorsichtig unterheben."),
  ("In einer Auflaufform ", " verteilen und im vorgeheizten Ofen garen."),
  ("Nun ", " dazugeben und kurz aufkochen lassen."),
  ("Für die Vorbereitung ", " abwiegen und bereitstellen."),
  ("Parallel ", " in einer zweiten Pfanne erhitzen."),
  ("Im Anschluss ", " zugeben und fein pürieren."),
  ("Währenddessen ", " in einer Schüssel mischen."),
  ("Zuletzt ", " untermischen und kurz ziehen lassen."),
)
#let _templates-sweet = (
  ("Zunächst ", " in einer Schüssel cremig aufschlagen."),
  ("Anschließend ", " unterrühren."),
  ("In einem Topf ", " unter Rühren langsam erwärmen."),
  ("Portionsweise ", " einarbeiten, bis eine glatte Masse entsteht."),
  ("Zum Schluss ", " vorsichtig unterheben."),
  ("In eine gefettete Form ", " geben und im vorgeheizten Ofen backen."),
  ("Nun ", " hinzufügen und kurz verrühren."),
  ("Für die Vorbereitung ", " abwiegen und bereitstellen."),
  ("Währenddessen ", " in einer Schüssel mischen."),
  ("Zuletzt ", " darauf verteilen und kalt stellen."),
  ("Parallel ", " in einem kleinen Topf schmelzen."),
  ("Danach ", " unterziehen und die Masse glatt streichen."),
)
// Steps without ingredients.
#let _actions-savory = (
  "Den Backofen auf 180 °C vorheizen.",
  "Alles etwa zehn Minuten ruhen lassen.",
  "Die Masse gleichmäßig auf Portionsschalen verteilen.",
  "Den Topf vom Herd nehmen und kurz abkühlen lassen.",
  "Abgedeckt bei kleiner Hitze weitergaren.",
  "Anschließend alles fein pürieren.",
  "Die Mischung durch ein feines Sieb streichen.",
  "Auf vorgewärmten Tellern anrichten.",
  "Die Flüssigkeit bei starker Hitze um ein Drittel einkochen.",
  "Das Gargut dabei regelmäßig wenden.",
)
#let _actions-sweet = (
  "Den Backofen auf 175 °C vorheizen.",
  "Die Form einfetten und bereitstellen.",
  "Die Masse mindestens eine Stunde kalt stellen.",
  "Alles mit dem Handrührgerät schaumig schlagen.",
  "Nach dem Backen in der Form auskühlen lassen.",
  "Die Creme glatt streichen und abdecken.",
  "Die Stäbchenprobe machen und bei Bedarf weiterbacken.",
  "In Dessertschalen füllen und kühlen.",
)
#let _pantry-frames = (
  ("Mit ", " abschmecken."),
  ("Mit ", " würzen."),
  ("Alles mit ", " verfeinern."),
  ("Nach Geschmack mit ", " nachwürzen."),
)
#let _garnish-frames = (
  ("Vor dem Servieren nach Belieben mit ", " garnieren."),
  ("Zum Anrichten nach Belieben mit ", " bestreuen."),
  ("Nach Belieben mit ", " dekorieren."),
  ("Zum Schluss nach Belieben mit ", " bestreut servieren."),
)

// Filler vocabulary for inert prose (cm.filler-sentence shape), neutral
// enough for every chapter.
#let _vocab = (
  subjects: (
    ("Das", "Gericht"), ("Die", "Masse"), ("Die", "Mischung"), ("Das", "Grundrezept"), ("Die", "Portion"),
    ("Die", "Speise"), ("Die", "Zubereitung"), ("Der", "Ansatz"), ("Die", "Menge"), ("Das", "Rezept"),
  ),
  adjectives: (
    "fertige", "vorbereitete", "gesamte", "restliche", "abgekühlte", "frische", "warme", "gewürzte",
    "abgeschmeckte", "angerichtete",
  ),
  predicates: (
    ("lässt sich", "gut vorbereiten"), ("wird", "kräftig abgeschmeckt"), ("kann", "am Vortag zubereitet werden"),
    ("hält sich", "gekühlt zwei Tage"), ("sollte", "vor dem Anrichten kurz ruhen"),
    ("wird", "portionsweise angerichtet"), ("bekommt", "durch frische Kräuter mehr Aroma"),
    ("schmeckt", "lauwarm am besten"), ("lässt sich", "gut einfrieren"),
    ("wird", "in vorgewärmten Schalen serviert"), ("gelingt", "auch in größeren Mengen zuverlässig"),
    ("eignet sich", "gut für die Ausgabe am Buffet"),
  ),
  adverbials: (
    "vor dem Servieren", "in der Zwischenzeit", "zum Schluss", "anschließend", "nach Belieben",
    "in der Großküche", "bei Bedarf", "in der Regel",
  ),
)

#let _times = (2, 3, 5, 5, 8, 10, 10, 12, 15, 15, 20, 25, 30, 40, 45, 60)

// Components: accusative phrase for "Für ...".
#let _components = (
  "den Teig", "die Füllung", "die Sauce", "die Garnitur", "das Dressing", "die Marinade", "die Streusel",
  "die Glasur", "die Creme", "das Topping", "den Fond", "den Dip", "die Kruste", "den Belag",
)

// Scale factors of components: (numerator, denominator, label).
#let _factors = ((1, 1, ""), (2, 1, "doppelte Menge"), (1, 2, "halbe Menge"), (3, 2, "anderthalbfache Menge"))
#let _factor-weights = (5, 2, 2, 1)

// Occasions for groups: name, guests.
#let _occasions = (
  ("Sommerfest", 40),
  ("Familienfeier", 12),
  ("Mittagstisch", 30),
  ("Kochkurs", 8),
  ("Buffet", 24),
  ("Brunch", 16),
  ("Weihnachtsfeier", 30),
  ("Geburtstag", 10),
  ("Vereinsfeier", 50),
  ("Probeessen", 6),
)

#let _guests = (4, 6, 8, 10, 12, 16, 20, 24, 30, 40)
#let _discounts = (0, 300, 500, 800, 1000, 1200)

// Menükalkulation steps: name, rate range in basis points.
#let _chain-defs = (
  ("Materialgemeinkosten", 500, 1200),
  ("Personalkosten", 5000, 9000),
  ("Betriebskosten", 1500, 3000),
  ("Verwaltungsgemeinkosten", 500, 1200),
  ("Gewinnaufschlag", 1000, 2500),
  ("Bedienungsgeld", 800, 1200),
  ("Umsatzsteuer", 700, 700),
  ("Zahlungsgebühren", 100, 250),
  ("Wagniszuschlag", 200, 500),
)


// ============================================================================
// Shared arithmetic and formatting (used by the generator and the motifs)
// ============================================================================

/// Scaled amount of a catalog item: base * num / den (commercial rounding),
/// at least one piece / one unit; with complexity >= 1, g and ml amounts
/// are rounded to the item's kitchen step.
#let _scaled-qty(c, base, num, den, cx) = {
  let q = cm.mul-div(base, num, den)
  if c.u != "Stk" and cx >= 1 { calc.max(c.st, cm.round-to(q, c.st)) } else { calc.max(1, q) }
}

/// Cost in cents of `q` units (pack price pro rata), minus the purchase
/// discount (basis points) with complexity >= 1.
#let _cost(c, q, discount, cx) = {
  let raw = cm.div-round(q * c.price, c.pack)
  if cx >= 1 and discount != 0 { cm.add-bp(raw, -discount) } else { raw }
}

#let _kcal(c, q) = cm.div-round(q * c.kc, c.kd)

/// Kitchen notation of a g/ml amount: "300 g", "2,1 kg", "1,25 l".
#let _fmt-amount(q, u) = if q < 1000 { str(q) + _nb + u } else {
  let frac = str(1000 + calc.rem(q, 1000)).slice(1).trim("0", at: end)
  cm.fmt-int(calc.quo(q, 1000)) + (if frac == "" { "" } else { "," + frac }) + _nb + (if u == "g" { "kg" } else { "l" })
}

/// "300 g Weizenmehl", "2 Eier", "1 Zwiebel", "2,1 kg Kartoffeln".
#let _fmt-mention(c, q) = if c.u == "Stk" {
  str(q) + _nb + (if q == 1 { c.n } else { c.pl })
} else {
  _fmt-amount(q, c.u) + " " + c.n
}

/// Total amount for the shopping list ("12,350 kg", "750 ml", "24 Stück").
#let _fmt-total(c, q) = if c.u == "Stk" {
  cm.fmt-int(q) + _nb + "Stück"
} else if q >= 1000 {
  cm.fmt-qty(q, if c.u == "g" { "kg" } else { "l" }, digits: 3)
} else {
  cm.fmt-qty(q, c.u)
}

#let _fmt-pack(c) = if c.u == "Stk" {
  "Stück"
} else if calc.rem(c.pack, 1000) == 0 {
  str(calc.quo(c.pack, 1000)) + _nb + (if c.u == "g" { "kg" } else { "l" })
} else {
  str(c.pack) + _nb + c.u
}

#let _fmt-min(t) = cm.fmt-int(t) + _nb + "Min."

#let _agg0 = (t: 0, c: 0, k: 0, m: 0, q: (:), cc: (:), costs: ())

/// Adds aggregate `b` (step/component shape) to `a`.
#let _agg-add(a, b) = {
  let r = a
  for (n, v) in b.q { r.q.insert(n, r.q.at(n, default: 0) + v) }
  for (n, v) in b.cc { r.cc.insert(n, r.cc.at(n, default: 0) + v) }
  r.t += b.t
  r.c += b.c
  r.k += b.k
  r.m += b.m
  if b.costs.len() > 0 { r.costs += b.costs }
  r
}

/// Aggregates the step and component frames among children-data.
#let _agg-frames(cd) = {
  let a = _agg0
  for x in cd {
    if type(x) == dictionary and x.at("type", default: none) == "frame" and x.kind in ("step", "component") {
      a = _agg-add(a, x.signal)
    }
  }
  a
}

/// The comparable summary (shape of `expected` without elements/meta).
/// Called by the generator with its own bookkeeping and by the overview's
/// draw with the injected global state.
#let _summarize(recipes, chapters, q, cc, chain, cx) = {
  let shopping = ()
  for c in _catalog {
    let v = q.at(c.n, default: none)
    if v != none { shopping.push((c.n, c.u, v, cc.at(c.n, default: 0))) }
  }
  let cps = recipes.map(r => (id: r.id, cps: cm.div-round(r.c, calc.max(1, r.s))))
  (
    chain: chain,
    chapters: chapters,
    recipes: recipes,
    shopping: shopping,
    totals: (
      recipes: recipes.len(),
      servings: recipes.map(r => r.s).sum(default: 0),
      time: recipes.map(r => r.t).sum(default: 0),
      kcal: recipes.map(r => r.k).sum(default: 0),
      cost: recipes.map(r => r.c).sum(default: 0),
      mentions: recipes.map(r => r.m).sum(default: 0),
    ),
    top3: cm.top-n(cps, 3, key: x => x.cps),
    stats: if cx >= 2 { cm.stats(cps.map(x => x.cps)) } else { none },
  )
}

#let _small(body) = text(size: 7.5pt, fill: _muted, body)


// ============================================================================
// Generator
// ============================================================================

/// Builds the cookbook. Returns `(doc, injector, max-passes, expected)`.
#let make-bench(
  loom,
  seed: 42,
  num-elements: 12000,
  motif-density: 0.45,
  max-depth: 7,
  measure-ratio: 0.6,
  draw-ratio: 0.6,
  motif-complexity: 1,
  wrapper-chain-max: 2,
  fixpoint-steps: 2,
) = {
  let v2 = loom.at("comemo-scope", default: false)
  let sc-dsl = if v2 { loom.scope } else { none }
  let managed = loom.motif.managed
  let plain = loom.motif.plain
  let compute = if v2 {
    (name: none, scope: (), measure: none, body) => managed(
      name,
      scope: scope,
      measure: (ctx, cd) => (measure(ctx, cd), none),
      body,
    )
  } else { loom.motif.compute }
  let content = if v2 {
    (scope: (), draw: none, ..body) => plain(
      scope: scope,
      draw: (ctx, _, _, b) => draw(ctx, b),
      body.pos().first(default: none),
    )
  } else { loom.motif.content }
  let K = fixpoint-steps
  let cx = motif-complexity
  let scale-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("scale")) } else { none }
  let ing-scope-v2 = if v2 {
    (sc-dsl.build)({
      (sc-dsl.get)("scale")
      if cx >= 1 { (sc-dsl.get)("discount") }
    })
  } else { none }
  let guests-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("guests")) } else { none }
  let book-data-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("book", "data")) } else { none }
  let book-chain-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("book", "chain")) } else { none }
  let book-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("book")) } else { none }
  let W = wrapper-chain-max
  let s = cm.rng(seed)
  // Independent stream for the Menükalkulation: it consumes exactly one
  // number of `s` whatever K is, and every figure draws its wrappers and
  // position from its own key, so K does not change the rest of the book.
  let (s, cs) = cm.rand-split(s)

  // Call-depth budget (estimated nested Typst calls of the recursive
  // engines; Typst aborts at about 80). A component level costs its
  // wrappers + motif + body sequence; a step below it costs LEAF more.
  // Calibrated for W <= 4 (see wrapper-chain-max in the header).
  let LEAF = 16 + 2 * W
  let LIMIT = 74

  // --- Menükalkulation: names and rates of the K steps ---------------------
  let chain-steps = ()
  for i in range(1, K + 1) {
    let (nm, lo, hi) = _chain-defs.at(calc.rem(i - 1, _chain-defs.len()))
    let round = calc.quo(i - 1, _chain-defs.len())
    let (cs2, r) = cm.rand-int(cs, lo, hi)
    let (cs3, fk) = cm.rand-int(cs2, 0, 1073741823)
    cs = cs3
    chain-steps.push((name: if round == 0 { nm } else { nm + " (" + str(round + 1) + ")" }, rate: r, key: fk))
  }

  // --- ingredient mention ----------------------------------------------------
  // Returns (s, kind, node, sig): kind "main" (Classic/Data, counted; sig =
  // generator-computed signal), "optional" (Render, optional ingredient in
  // the main sentence; sig = name), "garnish" (Render; sig = garnish name)
  // or "pantry" (static). `avoid`: names already used in the step.
  let gen-mention(s, gc, pool, avoid) = {
    let reactive = false
    (s, reactive) = cm.rand-bool(s, motif-density)
    if not reactive { return (s, "pantry", none, none) }
    let role = none
    (s, role) = cm.rand-role(s, measure-ratio, draw-ratio)
    // render-only mentions: an optional ingredient ("nach Belieben 150 g
    // Walnusskerne") or a garnish, both computed from ctx.scale, not counted
    let optional = false
    if role == "render" or role == "neither" { (s, optional) = cm.rand-bool(s, 0.5) }
    let node = none
    let kind = "main"
    let sig = none
    if role == "classic" or role == "data" or optional {
      // distinct catalog items within one step (as far as the pool allows)
      let ci = 0
      (s, ci) = cm.rand-int(s, 0, pool.len() - 1)
      let tries = 0
      while pool.at(ci).n in avoid and tries < pool.len() {
        ci = calc.rem(ci + 1, pool.len())
        tries += 1
      }
      let c = pool.at(ci)
      let base = 0
      (s, base) = cm.rand-int(s, c.lo, c.hi)
      // catalog ranges are for four servings; scale to the recipe's base
      base = if c.u == "Stk" { calc.max(1, cm.mul-div(base, gc.b, 4)) } else {
        calc.max(c.st, cm.round-to(cm.mul-div(base, gc.b, 4), c.st))
      }
      let q = _scaled-qty(c, base, gc.sc.at(0), gc.sc.at(1), cx)
      sig = (n: c.n, q: q, c: _cost(c, q, gc.d, cx), k: _kcal(c, q))
      if optional {
        kind = "optional"
        sig = c.n
      }
      node = if optional {
        content(
          ..(if v2 { (scope: scale-scope-v2) } else { (:) }),
          draw: (ctx, _) => {
            let sc = ctx.at("scale", default: (1, 1))
            emph("nach Belieben " + _fmt-mention(c, _scaled-qty(c, base, sc.at(0), sc.at(1), cx)))
          },
        )
      } else if role == "classic" {
        managed(
          "ingredient",
          ..(if v2 { (scope: ing-scope-v2) } else { (:) }),
          measure: (ctx, _) => {
            let sc = ctx.at("scale", default: (1, 1))
            let qq = _scaled-qty(c, base, sc.at(0), sc.at(1), cx)
            ((n: c.n, q: qq, c: _cost(c, qq, ctx.at("discount", default: 0), cx), k: _kcal(c, qq)), none)
          },
          draw: (ctx, pub, view, body) => strong(_fmt-mention(c, pub.signal.q)),
          none,
        )
      } else {
        // Data: the measure computes the signal from ctx like Classic (so a
        // scope error shows up in actual), the body is static text with the
        // generator-computed amount
        compute(
          name: "ingredient",
          ..(if v2 { (scope: ing-scope-v2) } else { (:) }),
          measure: (ctx, _) => {
            let sc = ctx.at("scale", default: (1, 1))
            let qq = _scaled-qty(c, base, sc.at(0), sc.at(1), cx)
            (n: c.n, q: qq, c: _cost(c, qq, ctx.at("discount", default: 0), cx), k: _kcal(c, qq))
          },
          strong(_fmt-mention(c, q)),
        )
      }
    } else {
      kind = "garnish"
      // distinct garnishes within one step
      let gar = gc.gar
      let gi = 0
      (s, gi) = cm.rand-int(s, 0, gar.len() - 1)
      while gar.at(gi).at(0) in avoid { gi = calc.rem(gi + 1, gar.len()) }
      let (gn, gb) = gar.at(gi)
      let gbase = gc.b
      sig = gn
      // gb is for four servings: gb * gbase / 4 for the recipe's base
      // servings, scaled by ctx.scale = (servings, base servings) like the
      // catalog ingredients
      node = content(
        ..(if v2 { (scope: scale-scope-v2) } else { (:) }),
        draw: (ctx, _) => {
          let sc = ctx.at("scale", default: (1, 1))
          emph(gn + " (ca. " + str(calc.max(1, cm.mul-div(gb * gbase, sc.at(0), sc.at(1) * 4))) + _nb + "g)")
        },
      )
    }
    (s, node) = cm.wrap-chain(s, node, W, inline: true)
    (s, kind, node, sig)
  }

  // "a", "a und b", "a, b und c"
  let listing(items) = {
    let out = ()
    for (j, x) in items.enumerate() {
      if j > 0 { out.push(if j == items.len() - 1 { " und " } else { ", " }) }
      out.push(x)
    }
    out
  }

  // --- step ------------------------------------------------------------------
  // Main sentence with the calculated (Classic/Data) and optional (Render)
  // ingredients, or a plain kitchen action if there are none; then an
  // optional garnish sentence (Render) and a seasoning sentence (static
  // pantry items). Returns (s, node, agg, used).
  let gen-step(s, gc, pool) = {
    let nm = 0
    (s, nm) = cm.rand-int(s, 1, 4)
    let main = ()
    let garnish = ()
    let used-names = () // catalog and garnish names already used in this step
    let pantry = ()
    let agg = _agg0
    for j in range(nm) {
      let (s2, kind, node, sig) = gen-mention(s, gc, pool, used-names)
      s = s2
      if kind == "main" {
        main.push(node)
        used-names.push(sig.n)
        agg.q.insert(sig.n, agg.q.at(sig.n, default: 0) + sig.q)
        agg.cc.insert(sig.n, agg.cc.at(sig.n, default: 0) + sig.c)
        agg.c += sig.c
        agg.k += sig.k
        agg.m += 1
        if cx >= 2 { agg.costs.push(sig.c) }
      } else if kind == "optional" {
        main.push(node)
        used-names.push(sig)
      } else if kind == "garnish" {
        garnish.push(node)
        used-names.push(sig)
      } else {
        // distinct pantry items within one step
        let pan = gc.pan
        let idx = 0
        (s, idx) = cm.rand-int(s, 0, pan.len() - 1)
        while pan.at(idx) in pantry { idx = calc.rem(idx + 1, pan.len()) }
        pantry.push(pan.at(idx))
      }
    }
    let parts = ()
    if main.len() > 0 {
      let tpl = none
      (s, tpl) = cm.rand-pick(s, gc.tpl)
      parts += (tpl.at(0),) + listing(main) + (tpl.at(1),)
    } else {
      // no ingredient in this step: a plain kitchen action
      let sentence = ""
      (s, sentence) = cm.rand-pick(s, gc.act)
      parts.push(sentence)
    }
    if garnish.len() > 0 {
      let fr = none
      (s, fr) = cm.rand-pick(s, _garnish-frames)
      parts += (" " + fr.at(0),) + listing(garnish) + (fr.at(1),)
    }
    if pantry.len() > 0 {
      let fr = none
      (s, fr) = cm.rand-pick(s, _pantry-frames)
      parts.push(" " + fr.at(0) + listing(pantry).join() + fr.at(1))
    }
    let extra = false
    (s, extra) = cm.rand-bool(s, 0.2)
    if extra {
      let sentence = ""
      (s, sentence) = cm.filler-sentence(s, vocab: _vocab)
      parts.push(" " + sentence)
    }
    let t = 0
    (s, t) = cm.rand-pick(s, _times)
    agg.t = t
    let classic = false
    (s, classic) = cm.rand-bool(s, draw-ratio)
    let measure = (ctx, cd) => {
      let a = (t: t, c: 0, k: 0, m: 0, q: (:), cc: (:), costs: ())
      for x in cd {
        if type(x) == dictionary and x.at("type", default: none) == "frame" and x.kind == "ingredient" {
          let v = x.signal
          a.q.insert(v.n, a.q.at(v.n, default: 0) + v.q)
          a.cc.insert(v.n, a.cc.at(v.n, default: 0) + v.c)
          a.c += v.c
          a.k += v.k
          a.m += 1
          if cx >= 2 { a.costs.push(v.c) }
        }
      }
      (a, none)
    }
    let node = if classic {
      managed(
        "step",
        measure: measure,
        draw: (ctx, pub, view, body) => {
          let v = pub.signal
          body + " " + text(size: 7.5pt, fill: _accent)[(#_fmt-min(v.t)#if v.m > 0 [ · #cm.fmt-money(v.c)])]
        },
        [#parts.join()],
      )
    } else {
      managed("step", measure: measure, [#(parts + (" (ca. " + _fmt-min(t) + ")",)).join()])
    }
    (s, node) = cm.wrap-chain(s, node, W)
    (s, node, agg, 1 + nm)
  }

  // --- steps until `quota` elements are used (at least one) ------------------
  let gen-steps(s, gc, pool, quota) = {
    let nodes = ()
    let agg = _agg0
    let used = 0
    while used < quota or nodes.len() == 0 {
      let (s2, node, a, u) = gen-step(s, gc, pool)
      s = s2
      nodes.push(node)
      agg = _agg-add(agg, a)
      used += u
    }
    (s, enum(..nodes), agg, used)
  }

  // --- component (nested) ------------------------------------------------------
  // Returns (s, node, agg, used, (components, deepest level)).
  let gen-comp(s, gc, pool, level, quota, dep) = {
    let role = none
    (s, role) = cm.rand-role(s, measure-ratio, draw-ratio)
    let acc = none
    (s, acc) = cm.rand-pick(s, _components)
    let fac = none
    (s, fac) = cm.rand-weighted(s, _factors, _factor-weights)
    let scoped = role != "render"
    let (fa, fb, flabel) = if scoped { fac } else { (1, 1, "") }
    let gc2 = gc + (sc: (gc.sc.at(0) * fa, gc.sc.at(1) * fb))
    let inner = dep + W + 3
    let used = 1
    let comps = 1
    let deepest = level
    let agg = _agg0
    let subs = ()
    // reserve 2..6 elements for the own steps; the rest of the quota goes
    // to sub-preparations (a chain "Für die Füllung" > "Für die Creme" > ...)
    let own = 2
    (s, own) = cm.rand-int(s, 2, 6)
    let rest = quota - 1 - own
    let n-sub = 0
    if level < max-depth and rest >= 4 and inner + W + 3 + LEAF <= LIMIT {
      (s, n-sub) = cm.rand-weighted(s, (0, 1, 2), (2, 6, 2))
      n-sub = calc.min(n-sub, calc.quo(rest, 4))
    }
    for _ in range(n-sub) {
      let sq = calc.quo(rest, n-sub)
      let (s2, node, a, u, (nc, lv)) = gen-comp(s, gc2, pool, level + 1, sq, inner)
      s = s2
      subs.push(node)
      agg = _agg-add(agg, a)
      used += u
      comps += nc
      deepest = calc.max(deepest, lv)
    }
    let (s2, steps, a, u) = gen-steps(s, gc2, pool, calc.max(3, quota - used))
    s = s2
    agg = _agg-add(agg, a)
    used += u
    let head = "Für " + acc + (if flabel != "" { " (" + flabel + ")" } else { "" })
    let inner-body = subs.join() + steps
    let comp-scope = if v2 {
      (sc-dsl.build)((sc-dsl.put)("scale", (sc-dsl.compute)((sc-dsl.from)("scale", default: (1, 1)), sv => (sv.at(0) * fa, sv.at(1) * fb))))
    } else {
      ctx => {
        let sc = ctx.at("scale", default: (1, 1))
        ctx + (scale: (sc.at(0) * fa, sc.at(1) * fb))
      }
    }
    let node = if role == "classic" {
      managed(
        "component",
        scope: comp-scope,
        measure: (ctx, cd) => (_agg-frames(cd), none),
        draw: (ctx, pub, view, body) => block(
          width: 100%,
          inset: (left: 6pt),
          stroke: (left: 0.5pt + luma(170)),
          above: 0.7em,
          below: 0.7em,
        )[
          #strong(head + ":") #_small[#_fmt-min(pub.signal.t) · #cm.fmt-money(pub.signal.c) · #pub.signal.q.len() Zutaten]
          #body
        ],
        inner-body,
      )
    } else if role == "data" {
      managed(
        "component",
        scope: comp-scope,
        measure: (ctx, cd) => (_agg-frames(cd), none),
        block(above: 0.7em, below: 0.4em, strong(head + ":")) + inner-body,
      )
    } else if role == "neither" {
      if v2 {
        plain(
          scope: comp-scope,
          block(above: 0.7em, below: 0.4em, strong(head + ":")) + inner-body,
        )
      } else {
        plain(
          scope: comp-scope,
          measure: cm.pass-through,
          block(above: 0.7em, below: 0.4em, strong(head + ":")) + inner-body,
        )
      }
    } else {
      // render: header from ctx, children not wrapped (no scope)
      content(
        ..(if v2 { (scope: guests-scope-v2) } else { (:) }),
        draw: (ctx, _) => block(above: 0.7em, below: 0.4em)[
          #strong(head + ":") #_small[(Menge für #ctx.at("guests", default: 0) Portionen)]
        ],
      ) + inner-body
    }
    (s, node) = cm.wrap-chain(s, node, W)
    (s, node, agg, used, (comps, deepest))
  }

  // --- recipe ------------------------------------------------------------------
  // Returns (s, node, rec (d, q, cc), used, (components, deepest level)).
  // `xref`: (id, name) of an earlier recipe for a "Passt zu" line, or none.
  let gen-recipe(s, gc, chdef, level, quota, rid, xref, dep) = {
    let (_, _, pool-names, dishes, quals) = chdef
    let dish = none
    (s, dish) = cm.rand-pick(s, dishes)
    let (dish-name, main-ing) = dish
    // the recipe's own ingredient selection: the dish's main ingredient
    // (double weight) plus 3..7 further distinct pool items
    let n-ing = 4
    (s, n-ing) = cm.rand-int(s, 4, calc.min(8, pool-names.len()))
    let avail = pool-names.filter(n => n != main-ing)
    let pool = (_cat.at(main-ing), _cat.at(main-ing))
    for _ in range(n-ing - 1) {
      let j = 0
      (s, j) = cm.rand-int(s, 0, avail.len() - 1)
      pool.push(_cat.at(avail.remove(j)))
    }
    let qual = none
    (s, qual) = cm.rand-pick(s, quals)
    let name = if qual == "" { dish-name } else { dish-name + " " + qual }
    let b = 4
    (s, b) = cm.rand-pick(s, (2, 4, 4, 4, 6))
    let gc2 = gc + (sc: (gc.g, b), b: b)
    let intro = ""
    let ns = 1
    (s, ns) = cm.rand-int(s, 1, 2)
    (s, intro) = cm.filler-paragraph(s, sentences: ns, vocab: _vocab)
    let used = 1
    let comps = 0
    let deepest = level
    let agg = _agg0
    let inner = dep + W + 3
    let subs = ()
    // components take 30..60 % of the recipe's quota
    let n-comp = 0
    let comp-q = 0
    if level < max-depth and quota >= 14 and inner + W + 3 + LEAF <= LIMIT {
      (s, n-comp) = cm.rand-weighted(s, (0, 1, 2), (4, 4, 2))
      let pct = 30
      (s, pct) = cm.rand-int(s, 30, 60)
      comp-q = calc.quo(quota * pct, 100)
      n-comp = calc.min(n-comp, calc.quo(comp-q, 5))
    }
    for _ in range(n-comp) {
      let (s2, node, a, u, (nc, lv)) = gen-comp(s, gc2, pool, level + 1, calc.quo(comp-q, n-comp), inner)
      s = s2
      subs.push(node)
      agg = _agg-add(agg, a)
      used += u
      comps += nc
      deepest = calc.max(deepest, lv)
    }
    let (s2, steps, a, u) = gen-steps(s, gc2, pool, calc.max(4, quota - used))
    s = s2
    agg = _agg-add(agg, a)
    used += u
    let parts = subs
    if subs.len() > 0 { parts.push(block(above: 0.7em, below: 0.4em, strong("Fertigstellen:"))) }
    parts.push(steps)
    let tip = false
    (s, tip) = cm.rand-bool(s, 0.3)
    if tip {
      let t = ""
      (s, t) = cm.filler-sentence(s, vocab: _vocab)
      parts.push(block(width: 100%, inset: (x: 5pt, y: 3pt), fill: luma(244), radius: 2pt)[*Tipp:* #t])
      used += 1
    }
    if xref != none {
      let (tid, tname) = xref
      let reactive = false
      (s, reactive) = cm.rand-bool(s, motif-density)
      parts.push(if reactive {
        content(
          ..(if v2 { (scope: book-data-scope-v2) } else { (:) }),
          draw: (ctx, _) => {
            let data = ctx.at("book", default: (:)).at("data", default: metadata((:))).value
            let r = data.at("index", default: (:)).at(tid, default: none)
            block(above: 0.6em, text(size: 8pt)[
              #emph[Passt zu:] #if r == none [Rezept #tid] else [#r.name (Rezept #tid · #cm.fmt-int(r.kp) kcal · #cm.fmt-money(cm.div-round(r.c, calc.max(1, r.s)))/Portion)]
            ])
          },
        )
      } else {
        block(above: 0.6em, text(size: 8pt)[#emph[Passt zu:] #tname (Rezept #tid)])
      })
      used += 1
    }
    let body = parts.join()
    let digest = (id: rid, name: name, s: gc.g, c: agg.c, k: agg.k, kp: cm.div-round(agg.k, gc.g), t: agg.t, m: agg.m)
    if cx >= 1 { digest.insert("net", cm.split-gross(agg.c, 700).net) }
    if cx >= 2 { digest.insert("st", cm.stats(agg.costs)) }
    let node = managed(
      "recipe",
      scope: if v2 {
        (sc-dsl.build)({
          (sc-dsl.get)("guests", default: b)
          (sc-dsl.get)("book", "chain")
          (sc-dsl.put)("scale", (sc-dsl.compute)((sc-dsl.from)("guests", default: b), gv => (gv, b)))
        })
      } else {
        ctx => ctx + (scale: (ctx.at("guests", default: b), b))
      },
      measure: (ctx, cd) => {
        let a = _agg-frames(cd)
        let sv = ctx.at("guests", default: b)
        let d = (id: rid, name: name, s: sv, c: a.c, k: a.k, kp: cm.div-round(a.k, sv), t: a.t, m: a.m)
        if cx >= 1 { d.insert("net", cm.split-gross(a.c, 700).net) }
        if cx >= 2 { d.insert("st", cm.stats(a.costs)) }
        ((d: d, q: a.q, cc: a.cc), none)
      },
      draw: (ctx, pub, view, body) => {
        let d = pub.signal.d
        let total = ctx.at("book", default: (:)).at("chain", default: (0,)).at(0, default: 0)
        let rows = ()
        for (n, q) in pub.signal.q {
          rows.push(_fmt-mention(_cat.at(n), q))
          rows.push(cm.fmt-money(pub.signal.cc.at(n, default: 0)))
        }
        block(width: 100%, breakable: true, above: 1.3em, below: 0.4em)[
          #heading(level: 2)[#rid#h(0.6em)#name]
          #block(above: 0.45em, below: 0.3em, text(size: 8pt, fill: _muted)[
            Für *#d.s Portionen* (Grundrezept #b) · #_fmt-min(d.t) · #cm.fmt-int(d.kp) kcal pro Portion ·
            Wareneinsatz *#cm.fmt-money(d.c)* (#cm.fmt-money(cm.div-round(d.c, calc.max(1, d.s))) pro Portion,
            #cm.fmt-pct(cm.share-bp(d.c, total)) des Gesamtwareneinsatzes)
            #if cx >= 1 [ · netto #cm.fmt-money(d.net) + 7#_nb%~USt. #cm.fmt-money(d.c - d.net)]
            #if cx >= 2 and d.st.count > 0 [\ Kosten je Zutatenposition: min #cm.fmt-money(d.st.min) · Median #cm.fmt-money(d.st.median) · Ø #cm.fmt-money(d.st.mean) · max #cm.fmt-money(d.st.max) (#d.st.count Positionen)]
          ])
          #block(above: 0.3em, below: 0.5em, emph(intro))
          #grid(
            columns: (31%, 1fr),
            column-gutter: 12pt,
            block(width: 100%, fill: luma(246), inset: 5pt, radius: 2pt)[
              #text(weight: "bold")[Zutaten] #_small[(#pub.signal.q.len())]
              #v(0.2em)
              #set text(size: 8pt)
              #if rows.len() == 0 [#_small[keine kalkulierten Zutaten]] else {
                grid(columns: (1fr, auto), column-gutter: 4pt, row-gutter: 2.5pt, ..rows)
              }
            ],
            [#text(weight: "bold")[Zubereitung] #body],
          )
        ]
      },
      body,
    )
    let node2 = none
    (s, node2) = cm.wrap-chain(s, node, W)
    (s, node2, (d: digest, q: agg.q, cc: agg.cc), used, (comps, deepest))
  }

  // --- document ------------------------------------------------------------------
  let n-ch = calc.clamp(calc.quo(num-elements, 120), 2, _chapters.len())
  // choose n-ch chapters (selection sampling keeps the book order)
  let chosen = ()
  for (i, c) in _chapters.enumerate() {
    let need = n-ch - chosen.len()
    let left = _chapters.len() - i
    let take = false
    (s, take) = cm.rand-bool(s, need / left)
    if take { chosen.push(c) }
  }
  let chapter-quota = calc.max(8, calc.quo(num-elements, n-ch) - 1)
  // Recipe size in elements: 18..40, with max-depth >= 5 one in six is a
  // large festive recipe (40..90) with a deeper chain of sub-preparations.
  let recipe-quota(s) = {
    let big = false
    if max-depth >= 5 { (s, big) = cm.rand-bool(s, 1 / 6) }
    if big { cm.rand-int(s, 40, 90) } else { cm.rand-int(s, 18, 40) }
  }
  let group-ok = max-depth >= 4

  let used-total = 0
  let recipes = () // digests in document order
  let chapters-exp = ()
  let qs = ()
  let ccs = ()
  let prev = () // (id, name) for cross references
  let n-groups = 0
  let n-comps = 0
  let max-level = 1
  let chapter-nodes = ()
  let base-dep = 13 // weave call chain + root sequence + chapter motif and body

  for (ci, chdef) in chosen.enumerate() {
    let chname = chdef.at(0)
    let g = 8
    (s, g) = cm.rand-pick(s, _guests)
    let d = 0
    if cx >= 1 { (s, d) = cm.rand-pick(s, _discounts) }
    let sweet = chdef.at(1)
    let gc = (
      g: g,
      d: d,
      sc: (1, 1),
      b: 4,
      gar: if sweet { _garnish-sweet } else { _garnish-savory },
      pan: if sweet { _pantry-sweet } else { _pantry-savory },
      tpl: if sweet { _templates-sweet } else { _templates-savory },
      act: if sweet { _actions-sweet } else { _actions-savory },
    )
    let intro = ""
    (s, intro) = cm.filler-paragraph(s, sentences: 2, vocab: _vocab)
    let used = 1
    let items = ()
    let ch-recipes = ()
    let ch-c = 0
    let ch-t = 0
    let rno = 0
    while used < chapter-quota or items.len() == 0 {
      let remaining = chapter-quota - used
      let is-group = false
      if group-ok and remaining >= 70 { (s, is-group) = cm.rand-bool(s, 0.2) }
      if is-group {
        // --- occasion group ---------------------------------------------------
        let role = none
        (s, role) = cm.rand-role(s, measure-ratio, draw-ratio)
        let occ = none
        (s, occ) = cm.rand-pick(s, _occasions)
        let (oname, og) = occ
        let od = gc.d
        if cx >= 1 { (s, od) = cm.rand-pick(s, (gc.d, 200, 500, 700)) }
        let scoped = role != "render"
        let gc2 = if scoped { gc + (g: og, d: od) } else { gc }
        let n-rec = 2
        (s, n-rec) = cm.rand-int(s, 2, 4)
        let g-nodes = ()
        let g-digests = ()
        let g-q = ()
        let g-cc = ()
        let gdep = base-dep + W + 3
        used += 1
        for j in range(n-rec) {
          rno += 1
          let rid = str(ci + 1) + "." + str(rno)
          let rq = 0
          (s, rq) = recipe-quota(s)
          // share of the chapter's remaining budget
          rq = calc.min(rq, calc.max(8, calc.quo(chapter-quota - used, n-rec - j)))
          let xref = none
          let want = false
          if prev.len() > 0 { (s, want) = cm.rand-bool(s, 0.45) }
          if want { (s, xref) = cm.rand-pick(s, prev) }
          let (s2, node, rec, u, (nc, lv)) = gen-recipe(s, gc2, chdef, 3, rq, rid, xref, gdep)
          max-level = calc.max(max-level, lv)
          s = s2
          g-nodes.push(node)
          g-digests.push(rec.d)
          g-q.push(rec.q)
          g-cc.push(rec.cc)
          prev.push((rid, rec.d.name))
          used += u
          n-comps += nc
        }
        n-groups += 1
        let g-c = g-digests.map(r => r.c).sum()
        let g-t = g-digests.map(r => r.t).sum()
        let head = "Anlass: " + oname
        let sub = str(og) + " Gäste" + if cx >= 1 and od != gc.d { " · Sonderkondition " + cm.fmt-pct(od) + " Rabatt" } else { "" }
        let gscope = if v2 {
          (sc-dsl.build)({
            (sc-dsl.derive)("guests", og)
            if cx >= 1 { (sc-dsl.put)("discount", od) }
          })
        } else if cx >= 1 { ctx => ctx + (guests: og, discount: od) } else { ctx => ctx + (guests: og) }
        let gmeasure = (ctx, cd) => {
          let recs = ()
          let q = ()
          let cc = ()
          let c = 0
          let t = 0
          for x in cd {
            if type(x) == dictionary and x.at("type", default: none) == "frame" and x.kind == "recipe" {
              let v = x.signal
              recs.push(v.d)
              q.push(v.q)
              cc.push(v.cc)
              c += v.d.c
              t += v.d.t
            }
          }
          ((recipes: recs, q: cm.sum-merge(q), cc: cm.sum-merge(cc), c: c, t: t, g: ctx.at("guests", default: 0)), none)
        }
        let gbody = g-nodes.join()
        let static-head = block(above: 1.2em, below: 0.3em)[
          #text(weight: "bold", fill: _accent)[#head] #_small[(#sub)]
        ]
        let node = if role == "classic" {
          managed(
            "group",
            scope: gscope,
            measure: gmeasure,
            draw: (ctx, pub, view, body) => block(
              width: 100%,
              breakable: true,
              stroke: (left: 1.2pt + _accent),
              inset: (left: 7pt, y: 2pt),
              above: 1.2em,
            )[
              #text(weight: "bold", fill: _accent)[#head]
              #_small[#pub.signal.g Gäste · #pub.signal.recipes.len() Rezepte · #_fmt-min(pub.signal.t) · Wareneinsatz #cm.fmt-money(pub.signal.c)]
              #body
            ],
            gbody,
          )
        } else if role == "data" {
          managed("group", scope: gscope, measure: gmeasure, static-head + gbody)
        } else if role == "neither" {
          if v2 {
            plain(scope: gscope, static-head + gbody)
          } else {
            plain(scope: gscope, measure: cm.pass-through, static-head + gbody)
          }
        } else {
          content(
            ..(if v2 { (scope: guests-scope-v2) } else { (:) }),
            draw: (ctx, _) => block(above: 1.2em, below: 0.3em)[
              #text(weight: "bold", fill: _accent)[#head] #_small[(kalkuliert für #ctx.at("guests", default: 0) Portionen je Rezept)]
            ],
          ) + gbody
        }
        (s, node) = cm.wrap-chain(s, node, W)
        items.push(node)
        ch-recipes += g-digests
        qs += g-q
        ccs += g-cc
        ch-c += g-c
        ch-t += g-t
      } else {
        rno += 1
        let rid = str(ci + 1) + "." + str(rno)
        let rq = 0
        (s, rq) = recipe-quota(s)
        rq = calc.min(rq, calc.max(8, remaining))
        let xref = none
        let want = false
        if prev.len() > 0 { (s, want) = cm.rand-bool(s, 0.45) }
        if want { (s, xref) = cm.rand-pick(s, prev) }
        let (s2, node, rec, u, (nc, lv)) = gen-recipe(s, gc, chdef, 2, rq, rid, xref, base-dep)
        max-level = calc.max(max-level, lv)
        s = s2
        items.push(node)
        ch-recipes.push(rec.d)
        qs.push(rec.q)
        ccs.push(rec.cc)
        prev.push((rid, rec.d.name))
        ch-c += rec.d.c
        ch-t += rec.d.t
        used += u
        n-comps += nc
      }
    }

    // --- Kalkulationsbausteine of this chapter ----------------------------------
    for i in range(1, K + 1) {
      if calc.quo((i - 1) * n-ch, K) != ci { continue }
      let step = chain-steps.at(i - 1)
      let (fname, rate) = (step.name, step.rate)
      let fig = managed(
        "figure",
        ..(if v2 { (scope: book-chain-scope-v2) } else { (:) }),
        measure: (ctx, _) => {
          let base = ctx.at("book", default: (:)).at("chain", default: ()).at(i - 1, default: 0)
          ((i: i, rate: rate, base: base, total: cm.add-bp(base, rate)), none)
        },
        draw: (ctx, pub, view, body) => {
          let f = pub.signal
          block(width: 100%, fill: rgb("#eef4f8"), inset: 6pt, radius: 2pt, above: 1em, below: 1em)[
            #text(weight: "bold", fill: _accent)[Kalkulationsbaustein #i von #K: #fname] \
            #fname (#cm.fmt-pct(f.rate) auf #cm.fmt-money(f.base)): *#cm.fmt-money(f.total - f.base)* #h(0.4em)
            → kalkulierter Zwischenstand #cm.fmt-money(f.total)
          ]
        },
        none,
      )
      let fs = cm.rng(step.key)
      (fs, fig) = cm.wrap-chain(fs, fig, W)
      let pos = 0
      (fs, pos) = cm.rand-int(fs, 1, items.len())
      items.insert(pos, fig)
      used += 1
    }

    let chscope = if v2 {
      (sc-dsl.build)({
        (sc-dsl.get)("book", "chain")
        (sc-dsl.derive)("guests", g)
        if cx >= 1 { (sc-dsl.put)("discount", d) }
      })
    } else if cx >= 1 { ctx => ctx + (guests: g, discount: d) } else { ctx => ctx + (guests: g) }
    let chapter = managed(
      "chapter",
      scope: chscope,
      measure: (ctx, cd) => {
        let recs = ()
        let q = ()
        let cc = ()
        let figs = (:)
        let c = 0
        let t = 0
        for x in cd {
          if type(x) != dictionary or x.at("type", default: none) != "frame" { continue }
          let v = x.signal
          if x.kind == "recipe" {
            recs.push(v.d)
            q.push(v.q)
            cc.push(v.cc)
            c += v.d.c
            t += v.d.t
          } else if x.kind == "group" {
            recs += v.recipes
            q.push(v.q)
            cc.push(v.cc)
            c += v.c
            t += v.t
          } else if x.kind == "figure" {
            figs.insert(str(v.i), v)
          }
        }
        (
          (
            name: chname,
            g: ctx.at("guests", default: 0),
            recipes: recs,
            q: cm.sum-merge(q),
            cc: cm.sum-merge(cc),
            c: c,
            t: t,
            figures: figs,
          ),
          none,
        )
      },
      draw: (ctx, pub, view, body) => {
        let v = pub.signal
        let total = ctx.at("book", default: (:)).at("chain", default: (0,)).at(0, default: 0)
        pagebreak(weak: true)
        heading(level: 1, chname)
        block(above: 0.5em, below: 1em, text(size: 8.5pt, fill: _muted)[
          Kapitel #(ci + 1) · #v.recipes.len() Rezepte · kalkuliert für #v.g Portionen je Rezept (sofern nicht anders angegeben) ·
          Zubereitungszeit gesamt #_fmt-min(v.t) · Wareneinsatz *#cm.fmt-money(v.c)*
          (#cm.fmt-pct(cm.share-bp(v.c, total)) des Gesamtwareneinsatzes)
          #if cx >= 1 and d > 0 [· Einkaufskonditionen: #cm.fmt-pct(d) Rabatt auf alle Zutaten]
        ])
        body
      },
      par(intro) + items.join(),
    )
    chapter-nodes.push(chapter)
    used-total += used
    recipes += ch-recipes
    chapters-exp.push((name: chname, g: g, n: ch-recipes.len(), c: ch-c, t: ch-t))
  }

  // --- expected (generator bookkeeping, independent of Loom) --------------------------
  let chain = (recipes.map(r => r.c).sum(default: 0),)
  for i in range(1, K + 1) { chain.push(cm.add-bp(chain.last(), chain-steps.at(i - 1).rate)) }
  let expected = _summarize(recipes, chapters-exp, cm.sum-merge(qs), cm.sum-merge(ccs), chain, cx)
  expected.insert("elements", used-total)
  expected.insert("meta", (
    chapters: n-ch,
    groups: n-groups,
    recipes: recipes.len(),
    components: n-comps,
    levels: max-level,
  ))

  // --- injector: global state from the payload only ------------------------------------
  let injector = (ctx, payload) => {
    let chs = cm.signals-of(payload, "chapter")
    let figs = (:)
    let recs = ()
    let q = ()
    let cc = ()
    let chapters = ()
    let direct = 0
    for ch in chs {
      for (key, f) in ch.figures { figs.insert(key, f) }
      recs += ch.recipes
      q.push(ch.q)
      cc.push(ch.cc)
      chapters.push((name: ch.name, g: ch.g, n: ch.recipes.len(), c: ch.c, t: ch.t))
      direct += ch.c
    }
    let chain = (direct,)
    for i in range(1, K + 1) { chain.push(figs.at(str(i), default: (total: 0)).total) }
    let index = (:)
    for r in recs { index.insert(r.id, r) }
    // `chain` stays plain (read by the figures' measure). The bulky
    // draw-time state is boxed in a metadata element: Typst hashes every
    // closure argument (memoization) and caches the hash of content only, so
    // a plain dictionary with all recipes in ctx would cost O(book size) in
    // every engine call and make the benchmark quadratic.
    (
      book: (
        chain: chain,
        data: metadata((
          figures: figs,
          chapters: chapters,
          recipes: recs,
          index: index,
          q: cm.sum-merge(q),
          cc: cm.sum-merge(cc),
        )),
      ),
    )
  }

  // --- overview (render-only, reads the global state) -----------------------------------
  let overview = content(
    ..(if v2 { (scope: book-scope-v2) } else { (:) }),
    draw: (ctx, _) => {
    let book = ctx.at("book", default: (:))
    let b = book.at("data", default: metadata((:))).value
    let a = _summarize(
      b.at("recipes", default: ()),
      b.at("chapters", default: ()),
      b.at("q", default: (:)),
      b.at("cc", default: (:)),
      book.at("chain", default: (0,) * (K + 1)),
      cx,
    )
    let figs = b.at("figures", default: (:))
    let tot = a.totals
    let total = a.chain.at(0, default: 0)
    let final = a.chain.last()
    let kf(label, value) = (text(size: 7.5pt, fill: _muted, label), text(weight: "bold", value))

    // Menükalkulation
    let calc-rows = ([0], [Wareneinsatz (Summe aller Rezepte)], [], [], [], [*#cm.fmt-money(total)*])
    for i in range(1, K + 1) {
      let st = chain-steps.at(i - 1)
      let f = figs.at(str(i), default: (rate: st.rate, base: 0, total: 0))
      calc-rows += (
        [#i],
        [#st.name],
        [#cm.fmt-pct(f.rate)],
        [#cm.fmt-money(f.base)],
        [#cm.fmt-money(f.total - f.base, plus: true)],
        [#cm.fmt-money(a.chain.at(i, default: 0))],
      )
    }

    // chapters
    let ch-rows = ()
    for c in a.chapters {
      ch-rows += ([#c.name], [#c.n], [#c.g], [#_fmt-min(c.t)], [#cm.fmt-money(c.c)], [#cm.fmt-pct(cm.share-bp(c.c, total))])
    }

    // shopping list grouped by Warengruppe
    let by-group = _groups.map(_ => ())
    for (n, u, q, c) in a.shopping {
      let item = _cat.at(n)
      by-group.at(item.grp).push((item, q, c))
    }
    let shop-blocks = ()
    for (gi, items) in by-group.enumerate() {
      if items.len() == 0 { continue }
      let rows = ()
      for (item, q, c) in items {
        rows += (
          cm.capitalize(if item.u == "Stk" { item.pl } else { item.n }),
          _fmt-total(item, q),
          if item.u == "Stk" { "–" } else { str(calc.quo(q + item.pack - 1, item.pack)) + " × " + _fmt-pack(item) },
          cm.fmt-money(c),
        )
      }
      shop-blocks.push(block(breakable: true, below: 0.9em)[
        #block(below: 0.35em)[
          #text(weight: "bold", fill: _accent)[#_groups.at(gi)] #h(1fr) #_small[#cm.fmt-money(items.map(x => x.at(2)).sum())]
        ]
        #set text(size: 7.5pt)
        #table(
          columns: (1fr, auto, auto, auto),
          stroke: none,
          inset: (x: 2pt, y: 1.6pt),
          align: (left, right, right, right),
          fill: (_, y) => if calc.even(y) { luma(246) } else { none },
          ..rows
        )
      ])
    }

    block(width: 100%)[
      #heading(level: 1)[Überblick]
      #grid(
        columns: (1fr,) * 4,
        column-gutter: 8pt,
        row-gutter: 4pt,
        ..kf("Kapitel", str(a.chapters.len())),
        ..kf("Rezepte", cm.fmt-int(tot.recipes)),
        ..kf("Portionen gesamt", cm.fmt-int(tot.servings)),
        ..kf("Kalkulierte Zutatenpositionen", cm.fmt-int(tot.mentions)),
        ..kf("Zubereitungszeit gesamt", cm.fmt-int(tot.time) + _nb + "Min."),
        ..kf("Energie gesamt", cm.fmt-int(tot.kcal) + _nb + "kcal"),
        ..kf("Wareneinsatz gesamt", cm.fmt-money(tot.cost)),
        ..kf("Wareneinsatz je Portion", cm.fmt-money(cm.div-round(tot.cost, calc.max(1, tot.servings)))),
      )

      #heading(level: 2)[Menükalkulation]
      Die Kalkulation baut stufenweise auf dem Wareneinsatz aller Rezepte auf. Jede Stufe steht als
      Kalkulationsbaustein in einem der Kapitel und verwendet den Zwischenstand der vorherigen Stufe.
      #table(
        columns: (auto, 1fr, auto, auto, auto, auto),
        stroke: (x, y) => if y == 0 { (bottom: 0.6pt) } else { (bottom: 0.2pt + luma(200)) },
        inset: (x: 4pt, y: 2.5pt),
        align: (right, left, right, right, right, right),
        table.header([*Stufe*], [*Posten*], [*Satz*], [*Basis*], [*Aufschlag*], [*Zwischenstand*]),
        ..calc-rows
      )
      Kalkulierter Verkaufswert: *#cm.fmt-money(final)*, das sind
      *#cm.fmt-money(cm.div-round(final, calc.max(1, tot.servings)))* je Portion
      (Aufschlag #cm.fmt-pct(cm.share-bp(final - total, total)) auf den Wareneinsatz).

      #heading(level: 2)[Kapitel]
      #table(
        columns: (1fr, auto, auto, auto, auto, auto),
        stroke: (x, y) => if y == 0 { (bottom: 0.6pt) } else { (bottom: 0.2pt + luma(200)) },
        inset: (x: 4pt, y: 2.5pt),
        align: (left, right, right, right, right, right),
        table.header([*Kapitel*], [*Rezepte*], [*Portionen*], [*Zeit*], [*Wareneinsatz*], [*Anteil*]),
        ..ch-rows
      )

      #heading(level: 2)[Teuerste Rezepte je Portion]
      #for (j, x) in a.top3.enumerate() {
        let r = b.at("index", default: (:)).at(x.id, default: (name: "?"))
        [#(j + 1). #r.name (Rezept #x.id): *#cm.fmt-money(x.cps)* je Portion \ ]
      }
      #if a.stats != none [
        Kosten je Portion über alle #a.stats.count Rezepte: min #cm.fmt-money(a.stats.min) · Median
        #cm.fmt-money(a.stats.median) · Ø #cm.fmt-money(a.stats.mean) · max #cm.fmt-money(a.stats.max).
      ]

      #heading(level: 2)[Einkaufsliste]
      Alle kalkulierten Zutaten sämtlicher Rezepte, bereits auf die jeweilige Portionenzahl umgerechnet
      (#a.shopping.len() Artikel, Summe *#cm.fmt-money(a.shopping.map(x => x.at(3)).sum(default: 0))*).
      Gewürze aus dem Grundvorrat und Garnituren nach Belieben sind nicht enthalten.
      #if shop-blocks.len() > 0 { columns(2, gutter: 14pt, shop-blocks.join()) }
    ]
    cm.emit-actual(a)
  })

  let title = [
    #align(center)[
      #text(size: 22pt, weight: "bold", fill: _accent)[Rezeptsammlung Kantine & Catering] \
      #v(0.2em)
      #text(size: 11pt)[Kalkulierte Ausgabe mit Einkaufsliste und Menükalkulation] \
      #v(0.1em)
      #text(size: 8.5pt, fill: _muted)[Band #seed · #n-ch Kapitel · #recipes.len() Rezepte]
    ]
    #v(0.6em)
    #par[
      Diese Sammlung enthält die Rezepte unserer Küche in kalkulierter Form. Alle Mengen werden aus
      den Grundrezepten auf die Portionenzahl des jeweiligen Kapitels oder Anlasses umgerechnet;
      Wareneinsatz, Nährwerte, Zubereitungszeiten, die Einkaufsliste und die Menükalkulation werden
      aus den einzelnen Zubereitungsschritten berechnet. Grundzutaten wie Salz, Pfeffer oder Öl sowie
      Garnituren nach Belieben gehen nicht in die Kalkulation ein.
    ]
  ]

  (
    doc: title + overview + chapter-nodes.join(),
    injector: injector,
    max-passes: cm.bench-max-passes(K),
    expected: expected,
  )
}

/// Benchmark entry point (render-bench, see the header).
#let render-bench(loom, weave, inputs: sys.inputs, defaults: (:)) = {
  let k = cm.read-knobs(inputs, defaults: realistic-defaults + defaults)
  let b = make-bench(loom, ..k)
  show: cm.bench-page
  set heading(numbering: none)
  show heading: set block(above: 1.1em, below: 0.6em)
  show heading.where(level: 1): set text(size: 15pt, fill: _accent)
  show heading.where(level: 2): set text(size: 10.5pt)
  cm.emit-bench(weave, b, force-max-passes: cm.forced-max-passes(inputs))
}
