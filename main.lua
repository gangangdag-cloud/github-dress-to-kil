-- Dress to Kill 1.1.0, by FONZODIFONZI (ViceHook Lua mod, offline story mode only)
-- Stand over someone dead or knocked out and hold A / Cross (E): you search the body and put on their whole outfit.
-- Hold d-pad left with nobody down nearby: your own clothes back. LT + d-pad left: the outfits you saved.
-- Buttons, keys and language: config.ini
-- MIT licence. Reading the people around you, the "down" thresholds, the clothing category names and the outfit calls of
-- the safe house mirror were worked out by Kerosene (ACDevkit, MIT). Written with the help of an AI (Claude).

local PORTEE  = 2.5    -- metres
local APPUI   = 600    -- ms, pour prendre
local APPUI_R = 1500   -- ms, pour remettre les siens

-- ---- Reglages : config.ini ----
local BOUTONS = {left = true, right = true, up = true, down = true, a = true, b = true, x = true, y = true, lb = true, rb = true, ls = true, rs = true, back = true}
local cfg = {button = "left", key = "PAGEUP", menu_button = "lt+left", menu_key = "PAGEDOWN", language = "auto"}
for ligne in (vh.read_file("config.ini") or ""):gmatch("[^\r\n]+") do
  local k, v = ligne:match("^%s*([%a_]+)%s*=%s*([^;#]-)%s*$")
  if not k then k, v = ligne:match("^%s*([%a_]+)%s*=%s*(.-)%s*[;#]") end
  if k and cfg[k] and v ~= "" then cfg[k] = v end
end
local boutons = {}
for b in cfg.button:lower():gmatch("%a+") do if BOUTONS[b] then boutons[#boutons + 1] = b end end
if #boutons == 0 and cfg.button:lower() ~= "none" then
  vh.log("config.ini: unknown button \"" .. cfg.button .. "\", left is used")
  boutons = {"left"}
end
local boutonsMenu = {}
for b in cfg.menu_button:lower():gmatch("%a+") do if BOUTONS[b] or b == "lt" or b == "rt" then boutonsMenu[#boutonsMenu + 1] = b end end

local EN = {
  lire = "Can't read this outfit", taille = "Wrong size: Jason needs a man, Lucia a woman", rien = "Nothing to take",
  refuse = "The game refuses this outfit", mise = "Outfit on", mise_n = "Outfit on (%d of %d)",
  autre = "Those clothes belong to the other character", perdus = "Your clothes are gone from memory: use your wardrobe",
  retour = "Your own clothes are back", prendre = "TAKE OUTFIT",
  fil = "WARDROBE /", ferme = "Close the wardrobe to put it on", titre = "STOLEN OUTFITS", porter = "WEAR", garder = "SAVE WHAT YOU WEAR", jeter = "DELETE", sur = "Delete? Press again", fermer = "CLOSE", renommer = "RENAME", valider = "OK", annuler = "CANCEL", choisir = "SELECT", effacer = "ERASE", espace = "SPACE", vide = "No outfit saved yet",
  gardee = "Outfit saved: %s", pleine = "%d outfits at most: delete one first", tenue = "Outfit", enleve = "Outfit deleted",
  attends = "One moment...", manque = "The game can't load this outfit",
}
local FR = {
  lire = "Tenue illisible", taille = "Pas la bonne taille : un homme pour Jason, une femme pour Lucia", rien = "Rien à prendre",
  refuse = "Le jeu refuse cette tenue", mise = "Tenue enfilée", mise_n = "Tenue enfilée (%d sur %d)",
  autre = "Ces vêtements sont à l'autre personnage", perdus = "Le jeu n'a plus tes vêtements : passe par ta garde-robe",
  retour = "Tes vêtements sont de retour", prendre = "PRENDRE LA TENUE",
  fil = "GARDE-ROBE /", ferme = "Ferme la garde-robe pour l'enfiler", titre = "TENUES VOLÉES", porter = "PORTER", garder = "ENREGISTRER LA TENUE PORTÉE", jeter = "SUPPRIMER", sur = "Supprimer ? Appuie encore", fermer = "FERMER", renommer = "RENOMMER", valider = "VALIDER", annuler = "ANNULER", choisir = "CHOISIR", effacer = "EFFACER", espace = "ESPACE", vide = "Aucune tenue enregistrée",
  gardee = "Tenue enregistrée : %s", pleine = "%d tenues au maximum : supprimes-en une", tenue = "Tenue", enleve = "Tenue supprimée",
  attends = "Un instant...", manque = "Le jeu n'arrive pas à charger cette tenue",
}
local langue = cfg.language:lower():sub(1, 2)
if langue == "au" then  -- auto : la langue du jeu
  local bon, n = pcall(vh.native, "LOCALIZATION::GET_CURRENT_LANGUAGE")
  langue = bon and n and (n & 0xFFFFFFFF) == vh.joaat("fr") and "fr" or "en"
  vh.log("language: " .. langue)
end
local T = langue == "fr" and FR or EN

-- Ce qui change de corps. Les sacs, etuis et gilets de parachute restent : les tiens portent tes armes.
local function noms(s)
  local t = {}
  for n in s:gmatch("%a+") do
    for _, p in ipairs({"", "alt", "proxy"}) do t[vh.joaat(p .. n)] = n end
  end
  return t
end
local HABITS = noms([[shirts tshirts tanktops sweatshirts hoodies jackets coats vests gilets dress costume cycling
  pants shorts skirts shoes boots socks gloves armortorso armorarm armorleg
  hats helmets masks shades goggles headphones haircaps bandanas neckwear necklaces rings bracelets watches
  badges pins patches beltbuckles suspenders aprons wraps wings]])
local BAS     = noms("pants shorts skirts dress costume cycling")
local HAUT    = noms("shirts tshirts tanktops sweatshirts hoodies jackets coats vests gilets dress costume cycling")
local TETE    = noms("hats helmets masks shades goggles headphones haircaps bandanas")
local PIEDS   = noms("shoes boots")
local DESSOUS = noms("undies")
-- Ce qu'on met et enleve en jeu sans changer de tenue.
local ACCESSOIRES = noms([[hats helmets masks shades goggles headphones haircaps bandanas neckwear necklaces rings bracelets watches
  badges pins patches]])
local CORPS   = {{"basetops", "basebottoms"}, {"bodyuppers", "bodylowers"}}

local LENT = 2500  -- ms : au-dela, le jeu n'a plus la piece sous la main. On n'insiste pas, tous les mods attendent avec nous.

-- {modele, session, prises = {item...}, pieces = {{item, categorie, cle}}} : ta tenue d'avant, pour cette partie seulement.
-- Au lancement suivant, le jeu te rhabille lui-meme.
local miens = vh.store.get("miens", nil)
if miens and miens.session ~= vh.session() then
  miens = nil
  vh.store.delete("miens")
end
local vus, occupe, cible = {}, false, nil
local tampon = vh.buffer(256)
local adresse
do  -- le jeu veut des adresses multiples de 16
  local u = math.tointeger(tonumber((string.format("%p", tampon):gsub("^0x", "")), 16))
  adresse = ((u + 64) // 16 + 1) * 16
end

local function moi() return vh.native("PLAYER::PLAYER_PED_ID") end
local function existe(e) return e and vh.native("ENTITY::DOES_ENTITY_EXIST", e) end
local function ou(e) return vh.native("ENTITY::GET_ENTITY_COORDS", e, true) end
local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function hexa(k) return (k:gsub(".", function(c) return string.format("%02X", c:byte()) end)) end
local function octets(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
local function genre(k) return k:byte(9) >> 4 end
local function ensemble(l) local s = {} for _, p in ipairs(l) do s[p.item] = p end return s end

-- Les gens autour, d'apres la liste du jeu. On les retient : un mort peut sortir de cette liste.
local muet, autour = false, 0
local function regarder(ped, ici)
  vh.native("PED::GET_PED_NEARBY_PEDS", ped, adresse, -1)
  local brut = vh.mem_read(adresse, 8)
  local liste = brut and string.unpack("<i8", brut) or 0
  local tete = liste > 0x10000 and vh.mem_read(liste, 0x28)
  if not tete then
    if not muet then muet = true vh.log("the list of people around you can't be read") end
    return
  end
  local n = string.unpack("<i8", tete, 17)
  autour = n
  if n < 1 or n > 1024 then return end
  n = math.min(n, 256)
  local corps = vh.mem_read(liste + 0x28, n * 16)
  if not corps then return end
  for i = 0, n - 1 do
    local a, b = string.unpack("<i8i8", corps, i * 16 + 1)
    local cle = a .. "/" .. b
    if a ~= 0 and not vus[cle] then
      tampon:set_i64(0, a)
      tampon:set_i64(8, b)
      local e = tampon:entity(0)
      if existe(e) and e ~= ped and dist(ou(e), ici) < 150 then vus[cle] = {e = e} end
    end
  end
end

local function aTerre(e)
  if vh.native("ENTITY::IS_ENTITY_DEAD", e) then return true end
  local pv = vh.native("ENTITY::GET_ENTITY_HEALTH", e)
  return pv <= 20 or (pv <= 100 and vh.native("PED::IS_PED_RAGDOLL", e))
end

-- Les gens perdent parfois leurs chaussures en tombant. On les note donc de leur vivant, une personne a la fois.
local mesures = {n = 0, ms = 0}
local function noterChaussures(v)
  local debut = vh.ticks()
  v.pieds = {}
  for _, p in ipairs(vh.ped_worn_keys(v.e) or {}) do if PIEDS[p.category] and p.key then v.pieds[#v.pieds + 1] = p end end
  mesures.n, mesures.ms = mesures.n + 1, mesures.ms + vh.ticks() - debut
  if mesures.n == 20 then vh.log(string.format("shoes noted on 20 people: %d ms", mesures.ms)) end
end
local function chercher(ped)
  local ici, mieux, d = ou(ped), nil, PORTEE
  local aNoter, dn = nil, 25
  regarder(ped, ici)
  for cle, v in pairs(vus) do
    if not existe(v.e) then vus[cle] = nil
    else
      local dv = dist(ou(v.e), ici)
      if dv > 200 then vus[cle] = nil
      elseif dv < d and not v.vide and aTerre(v.e) and vh.native("PED::IS_PED_HUMAN", v.e) then mieux, d = v, dv
      elseif dv < dn and not v.pieds and not aTerre(v.e) and vh.native("PED::IS_PED_HUMAN", v.e) then aNoter, dn = v, dv end
    end
  end
  if aNoter then noterChaussures(aNoter) end
  return mieux
end

local prochaineTrace = 0
local function trace(ped)  -- pourquoi personne n'est propose : dans le journal, au plus toutes les 3 s
  if vh.ticks() < prochaineTrace then return end
  prochaineTrace = vh.ticks() + 3000
  local ici, n, proches = ou(ped), 0, {}
  for _, v in pairs(vus) do
    if existe(v.e) then
      n = n + 1
      local d = dist(ou(v.e), ici)
      if d < 6 then
        proches[#proches + 1] = string.format("[%.1f m, %d hp, dead %s, ragdoll %s%s]", d, vh.native("ENTITY::GET_ENTITY_HEALTH", v.e),
          tostring(vh.native("ENTITY::IS_ENTITY_DEAD", v.e)), tostring(vh.native("PED::IS_PED_RAGDOLL", v.e)), v.vide and ", already taken" or "")
      end
    end
  end
  vh.log(string.format("nobody to undress: %d in the game's list, %d known, within 6 m: %s", autour, n, table.concat(proches, " ")))
end

local function habits(l)
  local t = {}
  for _, p in ipairs(l) do if HABITS[p.category] then t[#t + 1] = p end end
  return t
end

local refusees = {}  -- les pieces que le jeu n'a pas voulu mettre la derniere fois
-- Met ces pieces sur PED et enleve les autres habits. Deux passes : une piece peut attendre qu'une autre parte.
-- Rend combien tiennent, et vrai si le jeu ne les a plus sous la main (on s'arrete, sans rien enlever).
-- PATIENT (une tenue enregistree) : le jeu doit charger les pieces, on lui laisse ce temps en tout.
-- Un pantalon ou un haut refuse n'est jamais remplace par rien : tu gardes le tien.
-- Le jeu ne connait les habits d'un PNJ que si ce genre de PNJ est charge. Apres un redemarrage il les a oublies :
-- on en fait venir un, cache sous le sol, le temps de s'habiller.
local pnj = miens and miens.pnj  -- le modele a qui appartient la tenue
local aide  -- {e, pnj, fin}
local function connue(p)
  local bon, v = pcall(vh.native, 0xE1E167B6AC1CD34E, 0, p.item & 0xFFFFFFFF)
  return not bon or v == nil or v == true or v ~= false and v ~= 0
end
local function congedier()
  if not aide then return end
  local a, b = tostring(aide.e):match("(%x+):(%x+)")
  if a and existe(aide.e) then
    local ici = vh.buffer(16)
    ici:set_i64(0, tonumber(a, 16))
    ici:set_i64(8, tonumber(b, 16))
    local bon, err = pcall(vh.native, "PED::DELETE_PED", ici)
    if not bon or existe(aide.e) then vh.log("helper not sent away: " .. tostring(err)) end
  end
  aide = nil
end
local function apporter(ped, pieces)
  local manque = 0
  for _, p in ipairs(pieces) do if not connue(p) then manque = manque + 1 end end
  if manque == 0 or not pnj then return end
  if not aide or aide.pnj ~= pnj or not existe(aide.e) then
    congedier()
    local debut, p = vh.ticks(), ou(ped)
    local bon, e = pcall(vh.spawn_ped, math.tointeger(tonumber(pnj)), {x = p.x, y = p.y, z = p.z - 8}, 0.0)
    if not bon or not e then return vh.log("the owner of these clothes can't come: " .. tostring(e)) end
    aide = {e = e, pnj = pnj}
    vh.native("ENTITY::FREEZE_ENTITY_POSITION", e, true)
    vh.native("ENTITY::SET_ENTITY_VISIBLE", e, false)
    local reste = 0
    for _, q in ipairs(pieces) do if not connue(q) then reste = reste + 1 end end
    vh.log(string.format("%d of %d pieces unknown to the game: their owner came in %d ms, %d still unknown", manque, #pieces, vh.ticks() - debut, reste))
  end
  aide.fin = vh.ticks() + 5000
end

local couper  -- rend la manette au jeu, defini avec le menu
local absentes = {}  -- {item = quand} : le jeu n'a pas reussi a les charger, on ne le refait pas attendre tout de suite
local function habiller(ped, pieces, patient)
  -- Une piece qui n'est pas chargee fait attendre longtemps : jamais avec la manette coupee.
  if couper then couper(false) end
  apporter(ped, pieces)
  local veut, mis, faites, reste = ensemble(pieces), {}, 0, pieces
  local vises, perdues, attendu = {}, {}, 0
  for _, p in ipairs(pieces) do for i, g in ipairs({BAS, HAUT}) do if g[p.category] then vises[i] = true end end end
  for passe = 1, 2 do
    local encore = {}
    for _, p in ipairs(reste) do
      local debut = vh.ticks()
      local ratee = not connue(p) or absentes[p.item] and debut - absentes[p.item] < 120000
      if not ratee and attendu < (patient and 2 or 1) and vh.ped_worn_equip(ped, p.key) then
        faites = faites + 1
        absentes[p.item] = nil
        for i, g in ipairs({BAS, HAUT}) do if g[p.category] then mis[i] = true end end
      else
        local ms = vh.ticks() - debut
        if ms > LENT then attendu = attendu + 1 absentes[p.item] = vh.ticks() end
        if ms > LENT or ratee then perdues[#perdues + 1] = p else encore[#encore + 1] = p end
        vh.log(string.format("refused: %s %08X after %d ms", HABITS[p.category] or "?", p.item & 0xFFFFFFFF, ms))
      end
    end
    refusees = {}
    for _, l in ipairs({encore, perdues}) do for _, p in ipairs(l) do refusees[p.item] = true end end
    if faites == 0 then return 0 end  -- rien ne tient : on ne deshabille pas
    for _, p in ipairs(habits(vh.ped_worn(ped) or {})) do
      local manque = false
      for i, g in ipairs({BAS, HAUT}) do if g[p.category] and vises[i] and not mis[i] then manque = true end end
      if not veut[p.item] and not manque then vh.ped_worn_remove(ped, p.item) end
    end
    reste = encore
    if #reste == 0 or attendu > 0 then break end
  end
  return faites, attendu > 0
end

local function deshabiller(e)  -- la victime garde ses sous-vetements, ou son bas si elle n'en a pas
  local l = vh.ped_worn(e)
  if not l then return end
  local a, dessous = {}, false
  for _, p in ipairs(l) do
    a[p.category] = true
    if DESSOUS[p.category] then dessous = true end
  end
  local peau = false
  for _, c in ipairs(CORPS) do if a[vh.joaat(c[1])] and a[vh.joaat(c[2])] then peau = true end end
  if not peau then return vh.log("the victim stays dressed: no body under the clothes") end
  local cats, deja = {}, {}
  for _, p in ipairs(l) do
    local c = p.category
    if HABITS[c] and not deja[c] and (dessous or not BAS[c]) and #cats < 64 then deja[c] = true cats[#cats + 1] = c end
  end
  if #cats > 0 then vh.ped_worn_remove_categories(e, cats) end
end

-- Le jeu garde une tenue "officielle" et la remet des que tu touches a un accessoire (ramasser une casquette, un masque...).
-- On y ecrit ce que tu portes, avec les appels du miroir de la planque (retrouves par Kerosene).
local FICHES = {[0xFBF1DAE41545B75D] = 0x072B3FF4, [0x6B13B6B43F959856] = 0xD058819F}  -- modele de Jason, de Lucia
local aEcrire
local avant       -- ta tenue officielle d'avant, telle que le jeu la range : elle va dans les sauvegardes automatiques
local sauvegarde  -- {debut, vue} : une sauvegarde passe avec ta vraie tenue

local function vrai(x) return x and x ~= 0 end
local function photographier(ped)  -- ce que porte PED, dans une tenue vide du jeu
  local look = vh.native(0xF3C87E2F9F2FF6B1)
  if vrai(look) and vrai(vh.native(0x01905CE10F8F2159, ped, look)) then return look end
  if vrai(look) then vh.native(0x8D7FC24751107432, look) end
end
local function rendre(look) if look then vh.native(0x8D7FC24751107432, look) end end
local function ecrire(ped, look)
  local fiche = FICHES[vh.model_key(ped)]
  local nom = fiche and look and vh.native(0x191BF9A5317725A0, fiche, false)
  return vrai(nom) and vrai(vh.native(0xFE3B247C095DE5E5, fiche, look, nom)) or false
end
local essais = 0
local rhabille
local function officialiser()
  aEcrire = nil
  local ped = moi()
  if not FICHES[vh.model_key(ped)] then return end
  if rhabille(ped) then aEcrire = vh.ticks() + 700 return end  -- tes vetements viennent de revenir : surveiller() d'abord
  local look = photographier(ped)
  local bon = ecrire(ped, look)
  rendre(look)
  -- Le jeu refuse parfois, juste apres une sauvegarde : on insiste, sinon le prochain chapeau te deshabille.
  if bon then
    vh.log("kept as your outfit: true" .. (essais > 0 and " (try " .. essais + 1 .. ")" or ""))
    essais = 0
  elseif essais < 60 then
    if essais == 0 then vh.log("kept as your outfit: false, trying again") end
    essais = essais + 1
    aEcrire = vh.ticks() + 500
  else
    vh.log("kept as your outfit: the game keeps refusing")
    essais = 0
  end
end

-- La tenue empruntee, telle que tu la portes : {corps = {piece...}, acc = {piece...}, cle}. Elle sert a la remettre
-- quand le jeu te rhabille pour un chapeau ou des lunettes.
local portee
local function empreinte(l)
  local t = {}
  for i, p in ipairs(l) do t[i] = p.item end
  table.sort(t)
  return table.concat(t, ",")
end
-- Juste apres l'habillage, la liste du jeu montre encore l'ancienne tenue : on part de ce qu'on vient de mettre.
local function retenirPieces(pieces)
  local t = {corps = {}, acc = {}}
  for _, p in ipairs(pieces) do
    if not refusees[p.item] then
      local ou = ACCESSOIRES[p.category] and t.acc or t.corps
      ou[#ou + 1] = p
    end
  end
  portee = #t.corps > 0 and t or nil
end
local function retenir(ped)
  local l = habits(vh.ped_worn(ped) or {})
  local e = empreinte(l)
  if portee and portee.empreinte == e then return end
  local t = {corps = {}, acc = {}, empreinte = e}
  for _, p in ipairs(habits(vh.ped_worn_keys(ped) or {})) do
    if p.key then
      local ou = ACCESSOIRES[p.category] and t.acc or t.corps
      ou[#ou + 1] = p
    end
  end
  if #t.corps == 0 then return end
  if portee then
    -- Le jeu te change piece par piece : un melange de sa tenue et de la tienne n'est pas la tenue empruntee.
    -- Les habits retenus ne bougent plus, seuls les accessoires suivent, et seulement quand tous les habits sont la.
    local a = ensemble(t.corps)
    if #t.corps ~= #portee.corps then return end
    for _, p in ipairs(portee.corps) do if not a[p.item] then return end end
  end
  portee = t
end

local jeuAcc  -- {item = categorie} : les accessoires de la tenue que le jeu te remet
local apres  -- {t, pieces, fois} : garde-robe refermee, la tenue choisie doit tenir
local deguise
local provenance  -- le modele de la victime : il donne son nom a la tenue enregistree

-- Met PIECES (la tenue de quelqu'un, ou une tenue enregistree) en gardant la tienne de cote. Rend combien tiennent.
local function enfiler(ped, leMien, pieces, patient)
  pieces = {table.unpack(pieces)}
  local prises, bas = {}, false
  for i, p in ipairs(pieces) do prises[i] = p.item bas = bas or BAS[p.category] end
  if not bas then  -- pas de pantalon a prendre (ou illisible) : tu gardes le tien
    vh.log("no trousers to take: yours stay on")
    for _, p in ipairs(leMien) do if BAS[p.category] and p.key then pieces[#pieces + 1] = p end end
  end
  local modele = tostring(vh.model_key(ped))
  if miens and miens.prises and not deguise(ped) then  -- tu t'es change entre-temps : ce que tu portes est a toi
    miens = nil
    rendre(avant)
    avant = nil
  end
  if not miens or miens.modele ~= modele then
    miens = {modele = modele, session = vh.session(), pieces = {}}
    jeuAcc = {}
    for _, p in ipairs(leMien) do if ACCESSOIRES[p.category] then jeuAcc[p.item] = p.category end end
    for _, p in ipairs(habits(leMien)) do
      if p.key then miens.pieces[#miens.pieces + 1] = {item = p.item, categorie = p.category, cle = hexa(p.key)}
      else vh.log(string.format("a piece of yours has no key: %s %08X", HABITS[p.category], p.item & 0xFFFFFFFF)) end
    end
  end
  if not avant and not miens.prises then
    local bon, look = pcall(photographier, ped)
    avant = bon and look or nil
  end
  local n = habiller(ped, pieces, patient)
  if n > 0 then
    miens.prises = prises
    miens.pnj = pnj
    vh.store.set("miens", miens)
    retenirPieces(pieces)
    vh.notify(n == #pieces and T.mise or T.mise_n:format(n, #pieces))
  elseif not miens.prises then miens = nil end
  vh.log(string.format("outfit taken: %d pieces of %d", n, #pieces))
  return n
end

local function prendre(v)
  local ped = moi()
  local siens, leMien = vh.ped_worn_keys(v.e), vh.ped_worn_keys(ped)
  if not siens or not leMien then return vh.notify(T.lire) end
  local pieces, corps = {}, nil
  for _, p in ipairs(leMien) do if p.key then corps = genre(p.key) break end end
  for _, p in ipairs(habits(siens)) do
    if p.key then
      if corps and genre(p.key) ~= corps then return vh.notify(T.taille) end
      pieces[#pieces + 1] = p
    end
  end
  if #pieces == 0 then return vh.notify(T.rien) end
  local aux, sansCle = false, false
  for _, p in ipairs(siens) do if PIEDS[p.category] then aux = aux or p.key ~= nil sansCle = sansCle or not p.key end end
  if not aux then
    local n = v.pieds and #v.pieds or 0
    vh.log(string.format("no shoes on them: %s", n > 0 and "lost in the fall, taken anyway" or sansCle and "the game gives no key for them" or v.pieds and "they had none before either" or "never seen standing"))
    for _, p in ipairs(v.pieds or {}) do if not corps or genre(p.key) == corps then pieces[#pieces + 1] = p end end
    if n == 0 and (sansCle or not v.pieds) then  -- on ne sait pas : plutot tes chaussures que pieds nus
      for _, p in ipairs(leMien) do if PIEDS[p.category] and p.key then pieces[#pieces + 1] = p end end
    end
  end
  apres = nil
  pnj = tostring(vh.model_key(v.e))
  if enfiler(ped, leMien, pieces) == 0 then return vh.notify(T.refuse) end
  v.vide = true
  provenance = vh.model_name(vh.model_key(v.e))
  if existe(v.e) then deshabiller(v.e) end
end

local function oublier()
  miens, portee, provenance, apres = nil, nil, nil, nil
  vh.store.delete("miens")
end

function deguise(ped)  -- tu portes encore au moins un habit pris ? Sinon le jeu t'a deja rhabille
  if not miens or not miens.prises then return false end
  local prises, tiens = {}, {}
  for _, i in ipairs(miens.prises) do prises[i] = true end
  for _, p in ipairs(miens.pieces) do tiens[p.item] = true end
  for _, p in ipairs(vh.ped_worn(ped) or {}) do
    if prises[p.item] and not tiens[p.item] and not ACCESSOIRES[p.category] then return true end
  end
  return false
end

local function remettre()
  local ped = moi()
  if miens.modele ~= tostring(vh.model_key(ped)) then return vh.notify(T.autre) end
  if not deguise(ped) then return oublier() end
  local pieces = {}
  for _, p in ipairs(miens.pieces) do pieces[#pieces + 1] = {item = p.item, category = p.categorie, key = octets(p.cle)} end
  if #pieces == 0 then
    oublier()
    return vh.notify(T.perdus)
  end
  local n, lent = habiller(ped, pieces)
  portee = nil
  vh.log(string.format("own clothes back: %d of %d%s", n, #pieces, lent and ", too slow, stopped" or ""))
  if n == 0 or lent then
    oublier()
    return vh.notify(T.perdus)
  end
  oublier()
  vh.notify(T.retour)
end

-- Devant la garde-robe ouverte, le jeu ne signale aucun menu : sa camera zoome sur toi, immobile, dans une piece.
local gardeRobe  -- {depuis} ; compte quand elle dure
local attente  -- {t, quand, fermee} : une tenue a mettre dans un instant
local ICI, mise, choisie, aPorter = nil, nil, nil, nil
local insiste, lacheA = 0, false   -- derniere position ; mise : quand une tenue enregistree a ete mise devant la garde-robe
local double            -- le Jason ou la Lucia qu'on voit dans la garde-robe : toi, tu es invisible pendant ce temps
local function regarderGardeRobe()
  local ped, etat = moi(), vh.game_state and vh.game_state() or {}
  local p, avant = ou(ped), ICI
  ICI = p
  local pad = vh.pad()
  local bouge = not avant or dist(p, avant) > 0.03
  local zoom = vh.native("CAM::GET_FINAL_RENDERED_CAM_FOV") < 46
  local vise = vh.native("PLAYER::IS_PLAYER_FREE_AIMING", 0) or pad and pad.lt > 0.2
  if bouge or not zoom or etat.reason or vh.native("INTERIOR::GET_INTERIOR_FROM_ENTITY", ped) == 0 or not vh.native("PED::IS_PED_ON_FOOT", ped)
    or not gardeRobe and vise then
    if gardeRobe and gardeRobe.sure then
      vh.log(string.format("wardrobe closed: disguised %s, visible %s", tostring(miens and deguise(ped)), tostring(vh.native("ENTITY::IS_ENTITY_VISIBLE", ped))))
      if mise and aPorter then attente = {t = aPorter, quand = vh.ticks() + 900, fermee = true} end
      mise, choisie, double, aPorter = nil, nil, nil, nil
    end
    gardeRobe = nil
    return
  end
  gardeRobe = gardeRobe or {depuis = vh.ticks()}
  if not gardeRobe.sure and vh.ticks() - gardeRobe.depuis >= 600 then
    gardeRobe.sure = true
    mise = nil
    vh.log("wardrobe open: you are visible " .. tostring(vh.native("ENTITY::IS_ENTITY_VISIBLE", ped)))
  end
end
local function devantGardeRobe() return gardeRobe ~= nil and gardeRobe.sure == true end

-- Touche a un accessoire, et le jeu peut te remettre ta tenue a toi. On la reconnait, et on rend la tenue empruntee avec
-- ton nouvel accessoire. Si tu te changes toi-meme (garde-robe, boutique), le jeu ouvre son menu de vetements : la, on laisse.
local roue  -- derniere fois que la roue (L1 / Tab) etait ouverte
local remises, libreDepuis = {}, 0
function rhabille(ped)  -- vrai si le jeu t'a remis tes vetements
  if not portee or not miens or miens.modele ~= tostring(vh.model_key(ped)) then return false end
  local mis = vh.ped_worn(ped)
  if not mis or #mis == 0 then return false end  -- le jeu te cache un instant : illisible, pas change
  local a = ensemble(mis)
  local tenue, restent, siennes = {}, 0, 0
  for _, p in ipairs(portee.corps) do tenue[p.item] = true if a[p.item] then restent = restent + 1 end end
  for _, p in ipairs(miens.pieces) do
    if a[p.item] and not tenue[p.item] and not ACCESSOIRES[p.categorie] then siennes = siennes + 1 end
  end
  -- Tes vetements, ou n'importe quelle autre tenue juste apres la roue des objets : c'est le jeu, pas toi.
  return restent * 2 < #portee.corps and (siennes > 0 or roue ~= nil and vh.ticks() - roue < 6000)
end
-- Le jeu te remet toujours SA tenue, avec l'accessoire que tu viens de mettre ou sans celui que tu viens d'enlever.
-- On compare donc avec ce qu'il t'avait mis la fois d'avant, et on applique la meme difference a la tenue empruntee.
local function accessoires(ped)
  local avantA, a, garde = jeuAcc or {}, {}, {table.unpack(portee.acc)}
  local change = false
  local function oter(categorie, item)
    for i = #garde, 1, -1 do if garde[i].category == categorie or garde[i].item == item then table.remove(garde, i) end end
  end
  for _, p in ipairs(vh.ped_worn_keys(ped) or {}) do
    if p.key and ACCESSOIRES[p.category] then
      a[p.item] = p.category
      if not avantA[p.item] then
        change = true
        oter(p.category, p.item)
        garde[#garde + 1] = p
      end
    end
  end
  for i, c in pairs(avantA) do
    if not a[i] then
      local remplace = false
      for _, c2 in pairs(a) do if c2 == c then remplace = true end end
      change = true
      if not remplace then oter(c, i) end
    end
  end
  if not change then  -- rien de neuf pour lui : tu as enleve quelque chose de la tenue empruntee, sur la tete
    for i = #garde, 1, -1 do if TETE[garde[i].category] and not avantA[garde[i].item] then table.remove(garde, i) end end
  end
  jeuAcc = a
  return garde
end
local function surveiller()
  if apres then  -- en refermant, le jeu remet ce qu'il croyait que tu portais
    local a, ped = apres, moi()
    if vh.ticks() - a.t > 4000 or a.fois >= 3 then apres = nil
    elseif not miens or not deguise(ped) then
      a.fois = a.fois + 1
      occupe = true
      local n = habiller(ped, a.pieces, 3000)
      occupe = false
      vh.log(string.format("wardrobe closed: outfit on again, %d of %d", n, #a.pieces))
      if n > 0 then retenirPieces(a.pieces) aEcrire, essais = vh.ticks() + 700, 0 end
      return
    else return end
  end
  if devantGardeRobe() and mise and double and vh.ticks() - mise > 900 then
    -- Le jeu peut rhabiller le double tout seul : ces vetements ne sont pas dans ta garde-robe. On insiste un peu.
    local reste = false
    if existe(double) then
      local a = ensemble(vh.ped_worn(double) or {})
      for _, p in ipairs(choisie) do if a[p.item] and not ACCESSOIRES[p.category] then reste = true end end
    end
    if not reste then
      insiste = insiste + 1
      occupe = true
      if not existe(double) then double = nil
      elseif insiste <= 2 then
        vh.log(string.format("wardrobe: the game undressed the double, again: %d of %d", habiller(double, choisie, 3000), #choisie))
        mise = vh.ticks()
      else
        vh.log("wardrobe: the double won't keep it")
        double = nil
        vh.notify(T.ferme)
      end
      occupe = false
    end
  end
  if not miens then return end
  local ped, t = moi(), vh.ticks()
  if not portee then
    if deguise(ped) then retenir(ped) end
    return
  end
  local etat = vh.game_state and vh.game_state() or {fading = vh.native("CAM::IS_SCREEN_FADED_OUT") or vh.native("CAM::IS_SCREEN_FADING_OUT")}
  if etat.shop_menu or etat.fading or etat.faded_out or etat.cutscene or etat.switching or etat.loading then libreDepuis = nil return end
  if devantGardeRobe() then
    if not mise and rhabille(ped) then libreDepuis = nil  -- c'est toi qui choisis
    elseif deguise(ped) then retenir(ped) end
    return
  end
  if not rhabille(ped) then
    libreDepuis = libreDepuis or t
    if miens and deguise(ped) then retenir(ped) end
    return
  end
  if not libreDepuis then  -- tu t'es change dans un menu ou une scene du jeu : c'etait voulu
    vh.log("you changed clothes yourself: the outfit is let go")
    return oublier()
  end
  -- Autant de fois que tu ouvres la roue. Mais s'il s'obstine tout seul, on le laisse.
  if roue and roue ~= remises.roue then remises = {roue = roue} end
  while remises[1] and t - remises[1] > 30000 do table.remove(remises, 1) end
  if #remises >= 4 then
    vh.log("the game keeps your own clothes on: the outfit is let go")
    remises = {}
    return oublier()
  end
  remises[#remises + 1] = t
  local mis = {}
  for _, p in ipairs(habits(vh.ped_worn(ped) or {})) do mis[#mis + 1] = string.format("%s %08X", HABITS[p.category], p.item & 0xFFFFFFFF) end
  mis = table.concat(mis, ", ")
  local pieces = {table.unpack(portee.corps)}
  for _, p in ipairs(accessoires(ped)) do pieces[#pieces + 1] = p end
  occupe = true
  local n = habiller(ped, pieces)
  occupe = false
  vh.log(string.format("the game changed your clothes (%s): outfit on again, %d of %d", mis, n, #pieces))
  retenirPieces(pieces)
  aEcrire, essais = vh.ticks() + 700, 0
end

-- ---- La fouille ----
-- Une scene complete du jeu, comme les passants : il s'agenouille, trifouille, et se releve quand on l'arrete.
local HOMME, FEMME = vh.joaat("KNEEL_BROWSE_BOX"), vh.joaat("KNEEL_INSPECT")
local CHANGE = 3000   -- ms apres le debut : la tenue change
local RESTE  = 1500   -- ms encore a genoux apres le changement
local scene = nil     -- {v, etape, depuis, change}

-- Les sauvegardes automatiques attendent un instant : elles partent avec ta vraie tenue, puis tu gardes le deguisement.
local RETENUE = 45000  -- ms
local retenueDepuis
local prochaineGarde, garde = 0, 0  -- garde : temps de jeu en ms, sans les pauses (une sauvegarde attend la fin de la pause)
local function garderSauvegardes()
  local t = vh.ticks()
  if not avant or apres or attente or t < prochaineGarde then return end
  garde = garde + math.min(400 + t - prochaineGarde, 1000)
  prochaineGarde = t + 400
  local ped = moi()
  if not miens or not deguise(ped) then
    if devantGardeRobe() and mise then return end
    if rhabille(ped) then return end  -- pour un chapeau : surveiller() va remettre la tenue
    if not sauvegarde and not aEcrire then
      local l = {}
      for _, p in ipairs(habits(vh.ped_worn(ped) or {})) do l[#l + 1] = string.format("%s %08X", HABITS[p.category], p.item & 0xFFFFFFFF) end
      vh.log("the outfit is gone, you wear: " .. table.concat(l, ", ") .. (roue and string.format(" (wheel %d ms ago)", vh.ticks() - roue) or "") .. (portee and " of " .. #portee.corps or " nothing kept"))
      rendre(avant)
      avant, portee, retenueDepuis = nil, nil, nil
    end
    return
  end
  if not sauvegarde then
    -- Le jeu ne dit pas toujours qu'une sauvegarde attend : retenue trop longtemps, elle ne se ferait jamais.
    -- Au bout de RETENUE, on lui laisse la place de toute facon.
    retenueDepuis = retenueDepuis or garde
    local attend = vrai(vh.hold_saves(1500))
    if attend or garde - retenueDepuis > RETENUE then
      if not ecrire(ped, avant) then return end
      vh.log("autosave: written with your own clothes" .. (attend and "" or " (it had waited long enough)"))
      if not attend then vh.hold_saves(0) end
      sauvegarde = {debut = garde, duree = attend and 15000 or 45000}
      retenueDepuis = nil
    end
  elseif vh.autosave_running() and garde - sauvegarde.debut > (sauvegarde.duree > 15000 and 0 or 1600) then sauvegarde.vue = true
  elseif (sauvegarde.vue and not vh.autosave_running()) or garde - sauvegarde.debut > sauvegarde.duree then
    vh.log(sauvegarde.vue and "autosave: done" or "autosave: none came")
    sauvegarde = nil
    officialiser()
  end
end

local function changer(v, f)
  occupe = true
  local bon, err = pcall(function() if f then f() elseif v then prendre(v) else remettre() end end)
  occupe = false
  cible = nil
  aEcrire, essais = vh.ticks() + 700, 0  -- le temps que le jeu ait fini de l'habiller
  if not bon then vh.log("error: " .. tostring(err)) end
end

local function capVers(ped, e)
  local a, b = ou(ped), ou(e)
  return math.atan(-(b.x - a.x), b.y - a.y)
end

local function finir()
  scene = nil
  vh.native("TASK::CLEAR_PED_TASKS", moi(), true, false)
end

local function jouer()  -- une etape de la fouille, a chaque image
  local t, ped, v = vh.ticks(), moi(), scene.v
  if not existe(v.e) or vh.native("ENTITY::IS_ENTITY_DEAD", ped) or not vh.native("PED::IS_PED_ON_FOOT", ped) then
    vh.log("search interrupted")
    return finir()
  end
  vh.block_input("pad")
  local depuis = t - scene.depuis
  if scene.etape == "approche" then
    if dist(ou(ped), ou(v.e)) < 1.1 or depuis > 2000 then
      vh.native("TASK::CLEAR_PED_TASKS", ped, true, false)
      scene.etape, scene.depuis = "tourne", t
      scene.de = vh.native("ENTITY::GET_ENTITY_HEADING", ped)
    end
  elseif scene.etape == "tourne" then
    local ecart = (capVers(ped, v.e) - scene.de + math.pi) % (2 * math.pi) - math.pi
    vh.native("ENTITY::SET_ENTITY_HEADING", ped, scene.de + ecart * math.min(1, depuis / 300))
    if depuis >= 300 then
      vh.native("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", ped, vh.native("PED::IS_PED_MALE", ped) and HOMME or FEMME, -1, true, 0, -1.0, false)
      scene.etape, scene.depuis = "fouille", t
    end
  elseif not scene.change then
    if depuis >= CHANGE then
      vh.log("kneeling: " .. tostring(vh.native("PED::IS_PED_USING_ANY_SCENARIO", ped, false)))
      changer(v)
      scene.change = vh.ticks()
    end
  elseif t - scene.change >= RESTE then
    finir()
  end
end

local function agir(v)
  if occupe or scene or devantGardeRobe() or not (v or miens) then return end  -- garde-robe ouverte : tu es invisible, on ne touche a rien
  if not v then return changer(nil) end
  scene = {v = v, etape = "approche", depuis = vh.ticks()}
  local ped = moi()
  if dist(ou(ped), ou(v.e)) > 1.1 then
    vh.native("TASK::TASK_GO_TO_COORD_ANY_MEANS", ped, ou(v.e), 1.0, nil, false, 0, -1.0)
  end
end

local function aPied()
  local ped = moi()
  return ped and vh.native("PED::IS_PED_ON_FOOT", ped) and not vh.native("ENTITY::IS_ENTITY_DEAD", ped) and ped
end

-- ---- Les tenues enregistrees ----
local MAX, LIGNES = 30, 8
local tenues = vh.store.get("tenues", {})
local relache = false
-- Menu ouvert, le jeu ne doit rien recevoir. vh.block_input n'arrete pas toutes les manettes (une DualSense lue
-- directement passe a travers), alors on le demande aussi au jeu : ses propres commandes, coupees puis rendues.
local RAISON = vh.joaat("dress_to_kill_menu") & 0xFFFFFFFF
if RAISON >= 0x80000000 then RAISON = RAISON - 0x100000000 end
local COUPEES = {}
for n in ([[PHONE CELLPHONE_UP CELLPHONE_SELECT CELLPHONE_CANCEL GAME_MENU_UP GAME_MENU_DOWN GAME_MENU_LEFT GAME_MENU_RIGHT
  GAME_MENU_ACCEPT GAME_MENU_CANCEL GAME_MENU_OPTION GAME_MENU_LEFT_AXIS_X GAME_MENU_LEFT_AXIS_Y GAME_MENU_STICK_UP
  GAME_MENU_STICK_DOWN GAME_MENU_STICK_LEFT GAME_MENU_STICK_RIGHT FRONTEND_UP FRONTEND_DOWN FRONTEND_LEFT FRONTEND_RIGHT
  FRONTEND_ACCEPT FRONTEND_CANCEL FRONTEND_X FRONTEND_Y FRONTEND_LS CONTEXT_A CONTEXT_B CONTEXT_X CONTEXT_Y CONTEXT
  JUMP SPRINT DUCK ENTER COVER RELOAD MELEE_ATTACK MELEE_ATTACK_LIGHT MELEE_ATTACK_HEAVY SPECIAL_ABILITY REVEAL_HUD
  SHOW_SWITCH_CHARACTER SWITCH_CHARACTER OPEN_WHEEL_MENU MOVE_LR MOVE_UD WHISTLE]]):gmatch("[%w_]+") do COUPEES[#COUPEES + 1] = vh.joaat("INPUT_" .. n) end
local coupe = false
function couper(oui)
  if oui then for _, c in ipairs(COUPEES) do pcall(vh.native, "PAD::DISABLE_CONTROL_ACTION", 0, c, true) end end
  if oui == coupe then return end
  coupe = oui
  -- (DIS)ABLE_PLAYER_CONTROLS_WITH_REASON : le jeu compte les raisons, chacune se rend une fois
  local bon, err = pcall(vh.native, oui and 0x72B00F2F7F2ACB0B or 0xB715BE854CEFEE53, RAISON)
  vh.log("controls " .. (oui and "off" or "back") .. (bon and "" or ": " .. tostring(err)))
end
local menu  -- {choix, haut, avant = boutons deja enfonces, sur = index a confirmer, repete}

local function lesTiennes()  -- celles du personnage joue
  local m, l = tostring(vh.model_key(moi())), {}
  for i, t in ipairs(tenues) do if t.modele == m then l[#l + 1] = {i = i, t = t} end end
  return l
end

local MOTS = {a = true, m = true, f = true, y = true, o = true, s = true, u = true, g = true, cs = true, csb = true, ig = true, mp = true, ped = true, male = true, female = true}
local function joli(modele)  -- "s_m_y_construct_01" -> "Construct"
  local l = {}
  for mot in (modele or ""):lower():gmatch("%a+") do if #mot > 2 and not MOTS[mot] then l[#l + 1] = mot end end
  local n = table.concat(l, " ")
  return n ~= "" and #n <= 24 and n:sub(1, 1):upper() .. n:sub(2) or nil
end

-- Ce que tu as sur toi, avec les cles. Quand le jeu te cache (garde-robe), tes habits ne se lisent plus : on lit alors
-- le double qu'il montre a ta place, ou on reprend la tenue empruntee, que l'on connait deja.
local function tenueActuelle(ped)
  local pourquoi
  local function lire(e)
    local t, bas = {}, false
    local l, err = vh.ped_worn_keys(e)
    pourquoi = pourquoi or err or not l and "nil" or #l .. " pieces"
    for _, p in ipairs(habits(l or {})) do if p.key then t[#t + 1] = p bas = bas or not ACCESSOIRES[p.category] end end
    return bas and t or nil
  end
  local function leDouble()
    local ici, m = ou(ped), vh.model_key(ped)
    regarder(ped, ici)
    for _, v in pairs(vus) do
      if existe(v.e) and v.e ~= ped and vh.model_key(v.e) == m and dist(ou(v.e), ici) < 4 then
        local t = lire(v.e)
        if t then return t end
      end
    end
  end
  local t = not devantGardeRobe() and lire(ped)
  if t then return t end
  t = leDouble()
  if t then return t, "the double" end
  if portee and miens then
    t = {table.unpack(portee.corps)}
    for _, p in ipairs(portee.acc) do t[#t + 1] = p end
    return t, "the outfit you took"
  end
  t = lire(ped)
  if t then return t end
  vh.log(string.format("can't read what you wear: %s, visible %s, fov %.1f, interior %s", tostring(pourquoi), tostring(vh.native("ENTITY::IS_ENTITY_VISIBLE", ped)),
    vh.native("CAM::GET_FINAL_RENDERED_CAM_FOV") or 0, tostring(vh.native("INTERIOR::GET_INTERIOR_FROM_ENTITY", ped))))
end

local function enregistrer()
  local ped, siennes = moi(), lesTiennes()
  if #siennes >= MAX then return vh.notify(T.pleine:format(MAX)) end
  local l = {}
  local lues, source = tenueActuelle(ped)
  if not lues then return vh.notify(T.lire) end
  if source then vh.log("saving from " .. source) end
  local dessus = {}
  for i, p in ipairs(lues) do l[i] = {item = p.item, categorie = p.category, cle = hexa(p.key)} dessus[p.item] = true end
  local prise = miens and portee ~= nil
  if prise then for _, p in ipairs(portee.corps) do prise = prise and dessus[p.item] end end
  local base = (prise or miens and deguise(ped)) and joli(provenance) or T.tenue
  local pris, n, nom = {}, 1, base
  for _, x in ipairs(siennes) do pris[x.t.nom] = true end
  if base == T.tenue then nom = base .. " 1" end
  while pris[nom] do n = n + 1 nom = base .. " " .. n end
  tenues[#tenues + 1] = {nom = nom, modele = tostring(vh.model_key(ped)), pieces = l, pnj = (prise or miens and deguise(ped)) and pnj or nil}
  vh.store.set("tenues", tenues)
  vh.log(string.format("outfit saved: %s, %d pieces", nom, #l))
  vh.notify(T.gardee:format(nom))
end

local function habillerDouble(pieces)  -- le double affiche par la garde-robe, dans la liste des gens autour
  local ped = moi()
  local ici, m, vusP = ou(ped), vh.model_key(ped), 0
  regarder(ped, ici)
  for _, v in pairs(vus) do
    if existe(v.e) and v.e ~= ped and dist(ou(v.e), ici) < 4 then
      vusP = vusP + 1
      if vh.model_key(v.e) == m then
        vh.log(string.format("wardrobe double at %.1f m: %d of %d", dist(ou(v.e), ici), habiller(v.e, pieces, 3000), #pieces))
        return v.e
      end
    end
  end
  vh.log("wardrobe: no double found, " .. vusP .. " people close by")
end

local function laisserChoix()
  vh.log("wardrobe: you picked something in the game's list")
  mise, choisie, aPorter, double = nil, nil, nil, nil
end

local function porter(t, fermee, fois)
  local pieces = {}
  for i, p in ipairs(t.pieces) do pieces[i] = {item = p.item, category = p.categorie, key = octets(p.cle)} end
  pnj = t.pnj
  if devantGardeRobe() then
    -- Garde-robe ouverte : tu es invisible, et le jeu te rhabille en la fermant. On habille le double, et toi apres.
    double = habillerDouble(pieces)
    mise, choisie, aPorter = vh.ticks(), pieces, t
    insiste, lacheA = 0, false
    if not double then vh.notify(T.ferme) end
    return
  end
  local ped = moi()
  local leMien, err = vh.ped_worn_keys(ped)
  if not leMien or #habits(leMien) == 0 and not vh.native("ENTITY::IS_ENTITY_VISIBLE", ped) then  -- le jeu te cache : on habille le double, et toi des que tu reviens
    fois = (fois or 0) + 1
    if fois == 1 then
      vh.log("can't read what you wear yet: " .. tostring(err))
      habillerDouble(pieces)
    end
    if fois > 120 then return vh.notify(T.lire) end
    attente = {t = t, quand = vh.ticks() + 500, fermee = true, fois = fois}
    return
  end
  local debut = vh.ticks()
  local n = enfiler(ped, leMien, pieces, 9000)
  vh.log(string.format("saved outfit %s: %d of %d in %d ms", t.nom, n, #pieces, vh.ticks() - debut))
  if n == 0 then return vh.notify(T.manque) end
  provenance = nil
  if fermee then apres = {t = vh.ticks(), pieces = pieces, fois = 0} end
end

local function ouvrirMenu()
  if menu then menu = nil return end
  if occupe or scene or attente or not aPied() then return end
  menu = {choix = 1, haut = 1, avant = {up = true, down = true, a = true, b = true, x = true, y = true, left = true, right = true, ls = true}}
end

-- Renommer : L3 ou F2 ouvre des lettres a l'ecran. Pas de saisie au clavier : les lettres lanceraient les autres mods.
local LONGUEUR = 24
local LETTRES = langue == "fr" and {"AZERTYUIOP", "QSDFGHJKLM", "WXCVBN-'.!", "1234567890"} or {"QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM'.!", "1234567890"}
local function taper(quoi)
  local n = menu.nom
  if quoi == "up" then n.l = (n.l - 2) % 4 + 1
  elseif quoi == "down" then n.l = n.l % 4 + 1
  elseif quoi == "left" then n.c = (n.c - 2) % 10 + 1
  elseif quoi == "right" then n.c = n.c % 10 + 1
  elseif quoi == "x" then n.texte = n.texte:sub(1, -2)
  elseif #n.texte < LONGUEUR then
    local c = quoi == "y" and " " or LETTRES[n.l]:sub(n.c, n.c)
    if c ~= " " or n.texte ~= "" then n.texte = n.texte .. (n.texte == "" and c or c:lower()) end
  end
end
local function nommer(oui)
  local n = menu.nom
  menu.nom = nil
  local nom = n.texte:gsub("%s+$", "")
  if not oui or nom == "" or nom == n.t.nom then return end
  n.t.nom = nom
  vh.store.set("tenues", tenues)
  vh.log("outfit renamed: " .. nom)
end

local function geste(quoi)
  local l = lesTiennes()
  if menu.nom then
    if quoi == "ls" or quoi == "b" then nommer(quoi == "ls") else taper(quoi) end
    return
  end
  if quoi == "left" or quoi == "right" then return end
  if quoi == "ls" then
    menu.sur = nil
    if l[menu.choix] then menu.nom = {t = l[menu.choix].t, texte = "", l = 1, c = 1} end
    return
  end
  if quoi ~= "y" then menu.sur = nil end
  if quoi == "up" or quoi == "down" then
    if #l > 0 then menu.choix = (menu.choix - 1 + (quoi == "up" and -1 or 1)) % #l + 1 end
  elseif quoi == "b" then menu = nil
  elseif quoi == "x" then
    enregistrer()
    if menu then menu.choix = math.max(1, #lesTiennes()) end
  elseif quoi == "y" and l[menu.choix] then
    if menu.sur ~= menu.choix then menu.sur = menu.choix return end
    table.remove(tenues, l[menu.choix].i)
    vh.store.set("tenues", tenues)
    menu.sur, menu.choix = nil, math.max(1, math.min(menu.choix, #l - 1))
    vh.notify(T.enleve)
  elseif quoi == "a" and l[menu.choix] then
    attente = {t = l[menu.choix].t, quand = vh.ticks() + 120}
    menu = nil
    vh.notify(T.attends)
  end
end

local TOUCHES = {UP = "up", DOWN = "down", ENTER = "a", RETURN = "a", BACKSPACE = "b", BACK = "b", ESCAPE = "b", SPACE = "x", DELETE = "y", F2 = "ls", LEFT = "left", RIGHT = "right"}
vh.on_key(function(touche, enfoncee)
  touche = touche:upper()
  local g = TOUCHES[touche]
  if menu and enfoncee and g then geste(g)
  elseif mise and enfoncee and g == "a" and devantGardeRobe() then laisserChoix() end
end)

-- ---- Dessiner comme le jeu : ses polices, ses boutons, ses menus. Tout est en pixels d'un ecran de 1440 de haut ----
local GRAS, TITRE, FIN = "gta_art_deco_condensed_heavy", "gta_art_deco_condensed_bold", "robin_pro_regular"
local styles = {}
-- Tant que la planche de toutes les polices n'est pas prete, ViceHook place les lettres un peu trop haut, et garde
-- cette image. On demande donc tout des le depart, et on n'ecrit avec une police du jeu que quand tout est la.
local pretes = {}
local function prete(police)
  if pretes[police] then return true end
  local bon, toutes = pcall(vh.game_atlas)
  local bon2, une = pcall(vh.game_atlas_sdf, police)
  pretes[police] = bon and toutes and bon2 and une and true or nil
  return pretes[police]
end
local function toile()
  local w, h = vh.screen()
  w, h = w or 1920, h or 1080
  return h / 1440, w, h
end
local function ecrire(police, texte, x, milieu, taille, couleur, contour, align)
  local u, w, h = toile()
  local cle = taille .. ":" .. couleur .. ":" .. (contour and 1 or 0) .. ":" .. (align or 0)
  if styles[cle] == nil then
    styles[cle] = vh.text_style({size = taille / 1440, color = couleur, align = align or 0, fit = "line", tracking = contour and 0.015 or 0,
      outline = contour and 2 / 1440 or 0, outline_color = 0x000000FF}) or false
  end
  local px, py = x * u / w, (milieu - 0.67 * taille) * u / h  -- le milieu des majuscules
  local jeu = prete(police)
  if not styles[cle] then vh.draw.text(texte, px, py, taille / 1440, couleur, align or 0)
  elseif jeu then vh.draw.game_text(police, texte, px, py, 0, 0, styles[cle])
  else vh.draw.text_styled(texte, px, py, 0, 0, styles[cle]) end
end
local function boite(x, y, l, h, couleur, vers, rayon)
  local u, W, H = toile()
  if not vers and not rayon then return vh.draw.rect(x * u / W, y * u / H, l * u / W, h * u / H, couleur) end
  vh.draw.gradient(x * u / W, y * u / H, l * u / W, h * u / H, couleur, vers or couleur, true, (rayon or 0) / 1440)
end
local function trait(x1, y1, x2, y2, couleur, epais)
  local u, w, h = toile()
  vh.draw.line(x1 * u / w, y1 * u / h, x2 * u / w, y2 * u / h, (epais or 3.8) / 1440, couleur or 0x000000FF)
end
local function polygone(points, couleur)
  local u, w, h = toile()
  local p = {}
  for i = 1, #points, 2 do p[i], p[i + 1] = points[i] * u / w, points[i + 1] * u / h end
  vh.draw.poly(p, couleur)
end
local function disque(x, y, r, couleur, de, a)  -- entier, ou une part a partir du haut
  local pts, n = {}, de and math.max(2, math.ceil((a - de) / 0.12)) or 47
  if de then pts[1], pts[2] = x, y end
  for i = 0, n do
    local angle = de and de + (a - de) * i / n or i * 2 * math.pi / 48
    pts[#pts + 1] = x + math.sin(angle) * r
    pts[#pts + 1] = y - math.cos(angle) * r
  end
  polygone(pts, couleur)
end
local FLECHES = {up = {0, -10, 9, 6, -9, 6}, down = {0, 10, 9, -6, -9, -6}, left = {-10, 0, 6, -9, 6, 9}, right = {10, 0, -6, -9, -6, 9}}
local CLAVIER = {a = "ENTER", x = "SPACE", y = "DEL", b = "BACK", ls = "F2"}
-- Un bouton dont le milieu est en X, Y : rond pour la manette, touche pour le clavier. Rend la moitie de sa largeur.
local function bouton(nom, x, y)
  local pad = vh.pad()
  local f, rond = FLECHES[nom], nom == "a" or nom == "b" or nom == "x" or nom == "y"
  if pad and (f or rond) then
    disque(x, y, 20.8, 0x000000FF)
    disque(x, y, 19.3, 0xFFFFFFFF)
    if f then local p = {} for i = 1, 6 do p[i] = f[i] + (i % 2 == 1 and x or y) end polygone(p, 0x000000FF)
    elseif pad.kind ~= "playstation" then ecrire(GRAS, nom:upper(), x, y, 30, 0x000000FF, false, 1)
    elseif nom == "a" then trait(x - 8.5, y - 8.5, x + 8.5, y + 8.5) trait(x - 8.5, y + 8.5, x + 8.5, y - 8.5)
    elseif nom == "b" then disque(x, y, 11.5, 0x000000FF) disque(x, y, 7.9, 0xFFFFFFFF)
    elseif nom == "x" then boite(x - 10, y - 10, 20, 20, 0x000000FF) boite(x - 6.4, y - 6.4, 12.8, 12.8, 0xFFFFFFFF)
    else polygone({x, y - 14, x + 14.5, y + 10, x - 14.5, y + 10}, 0x000000FF) polygone({x, y - 6.8, x + 8.2, y + 6.4, x - 8.2, y + 6.4}, 0xFFFFFFFF) end
    return 20.8
  end
  if pad and (nom == "ls" or nom == "rs") then
    disque(x, y, 20.8, 0x000000FF)
    disque(x, y, 19.3, 0xFFFFFFFF)
    ecrire(GRAS, pad.kind == "playstation" and (nom == "ls" and "L3" or "R3") or nom:upper(), x, y, 24, 0x000000FF, false, 1)
    return 20.8
  end
  local PS = {lt = "L2", rt = "R2", lb = "L1", rb = "R1", ls = "L3", rs = "R3"}
  local t = pad and (pad.kind == "playstation" and PS[nom] or nom:upper()) or CLAVIER[nom] or nom:upper()
  local d = math.max(20, #t * 7.5 + 9)
  boite(x - d - 1.5, y - 20.5, 2 * d + 3, 41, 0x000000FF, nil, 8)
  boite(x - d, y - 19, 2 * d, 38, 0xFFFFFFFF, nil, 7)
  ecrire(GRAS, t, x, y, 27, 0x000000FF, false, 1)
  return d + 1.5
end

local function portee_est(t)  -- cette tenue est celle que tu as sur toi
  if aPorter then return aPorter == t end
  if not portee or not miens then return false end
  local a = {}
  for _, p in ipairs(t.pieces) do a[p.item] = true end
  for _, p in ipairs(portee.corps) do if not a[p.item] then return false end end
  return true
end
local function nomPropre(n)
  local p = n:gsub("^%a %a%a? ", "")
  return p:sub(1, 1):upper() .. p:sub(2)
end

local function dessinerMenu()  -- a droite, le menu "Tenues sauvegardees" du jeu occupe la gauche
  local l = lesTiennes()
  menu.choix = math.max(1, math.min(menu.choix, math.max(1, #l)))
  if menu.choix < menu.haut then menu.haut = menu.choix elseif menu.choix > menu.haut + LIGNES - 1 then menu.haut = menu.choix - LIGNES + 1 end
  local u, w = toile()
  local L, H, HAUT = 650, 83.4, 190
  local droite = w / u
  local x = droite - L - 60
  boite(x - 330, 0, 330, 1440, 0x26223A00, 0x26223AE8)
  boite(x, 0, droite - x, 1440, 0x26223AE8)
  ecrire(TITRE, T.fil, x + 2, 48, 48, 0xFFFFFF99)
  ecrire(TITRE, T.titre, x + 2, 104, 64, 0xFFFFFFFF)
  if #l == 0 then ecrire(FIN, T.vide, x + 23, HAUT + H / 2, 34, 0xFFFFFF99) boite(x, HAUT + H - 1, L, 2, 0xFFFFFF70, 0xFFFFFF00) end
  local n = math.max(1, math.min(LIGNES, #l))
  for k = 0, n - 1 do
    local e = l[menu.haut + k]
    if not e then break end
    local y, ici = HAUT + k * H, menu.haut + k == menu.choix
    local milieu = y + H / 2 + 1
    local loin = k == 0 and menu.haut > 1 or k == n - 1 and menu.haut + n - 1 < #l
    if ici then
      local c = menu.sur and 0xC0304A00 or 0xFFFFFF00
      boite(x, y, L * 0.62, H, c | 0xFF)
      boite(x + L * 0.62, y, L * 0.38, H, c | 0xFF, c | 0x40)
      local gx, gw = toile()
      vh.draw.outline(x * gx / gw, y / 1440, L * gx / gw, H / 1440, 1.5 / 1440, 0xFFFFFFB0)
    else boite(x, y + H - 1, L, 2, 0xFFFFFF70, 0xFFFFFF00) end
    local couleur = ici and (menu.sur and 0xFFFFFFFF or 0x1C1A2CFF) or loin and 0xFFFFFF70 or 0xFFFFFFFF
    local nom = ici and menu.sur and T.sur or nomPropre(e.t.nom)
    if ici and menu.nom then nom = menu.nom.texte .. (vh.ticks() % 1000 < 550 and "|" or "") end
    ecrire(FIN, nom, x + 23, milieu, 34, couleur)
    if portee_est(e.t) and not (ici and menu.sur) then
      disque(x + L - 42, milieu, 21, 0x000000FF)
      disque(x + L - 42, milieu, 19.5, 0xFFFFFFFF)
      trait(x + L - 52, milieu + 1, x + L - 45, milieu + 8, nil, 4)
      trait(x + L - 45.5, milieu + 8, x + L - 31, milieu - 8, nil, 4)
    end
  end
  if #l > LIGNES then  -- la barre de defilement
    local total = n * H
    boite(x + L + 12, HAUT, 10, total, 0xFFFFFF20, nil, 5)
    boite(x + L + 12, HAUT + total * (menu.haut - 1) / #l, 10, total * LIGNES / #l, 0xFFFFFF80, nil, 5)
  end
  local y = HAUT + n * H + 52
  if #l > 0 then
    ecrire(FIN, tostring(menu.choix), x + 4, y, 34, 0xFFFFFFFF)
    ecrire(FIN, "/  " .. #l, x + 30 + 20 * #tostring(menu.choix), y, 34, 0xFFFFFFB0)
    y = y + 66
  end
  boite(x, y, L, 2, 0xFFFFFF70, 0xFFFFFF00)
  y = y + 44
  local function commande(b, texte, cx)
    local d = bouton(b, cx + 22, y)
    ecrire(GRAS, texte, cx + 22 + d + 11, y, 34, 0xFFFFFFFF, true)
  end
  if menu.nom then
    y = y - 14
    for l = 1, 4 do
      for c = 1, 10 do
        local cx, cy, ici = x + (c - 1) * 65, y + (l - 1) * 58, menu.nom.l == l and menu.nom.c == c
        boite(cx + 2, cy, 61, 54, ici and 0xFFFFFFFF or 0xFFFFFF1A)
        ecrire(FIN, LETTRES[l]:sub(c, c), cx + 32.5, cy + 28, 32, ici and 0x1C1A2CFF or 0xFFFFFFFF, false, 1)
      end
    end
    y = y + 4 * 58 + 34
    commande("a", T.choisir, x)
    commande("x", T.effacer, x + 215)
    commande("y", T.espace, x + 430)
    y = y + 56
    commande("ls", T.valider, x)
    commande("b", T.annuler, x + 215)
    return
  end
  if #l > 0 then commande("a", T.porter, x) commande("y", T.jeter, x + 300) y = y + 60 end
  commande("x", T.garder, x)
  y = y + 60
  commande("b", T.fermer, x)
  if #l > 0 then commande("ls", T.renommer, x + 300) end
end

local function dessinerRappel()  -- devant la garde-robe du jeu, menu ferme : comment ouvrir le notre
  local u, w = toile()
  local x, y = w / u - 710, 104
  local noms = vh.pad() and #boutonsMenu > 0 and boutonsMenu or {cfg.menu_key}
  for i, b in ipairs(noms) do
    if i > 1 then ecrire(GRAS, "+", x + 12, y, 34, 0xFFFFFFFF, true, 1) x = x + 32 end
    x = x + 2 * bouton(b, x + 22, y) + 8
  end
  ecrire(GRAS, T.titre, x + 10, y, 34, 0xFFFFFFFF, true)
end
local function menuImage()
  if not aPied() then menu = nil return end
  vh.block_input("pad")
  vh.block_input("keyboard")
  local pad = vh.pad() or {}
  local t = vh.ticks()
  local etat = {a = pad.a, b = pad.b, x = pad.x, y = pad.y, ls = pad.ls, up = pad.up or (pad.ly or 0) > 0.6, down = pad.down or (pad.ly or 0) < -0.6, left = pad.left or (pad.lx or 0) < -0.6, right = pad.right or (pad.lx or 0) > 0.6}
  for _, g in ipairs({"up", "down", "a", "x", "y", "b", "ls", "left", "right"}) do
    if etat[g] and (not menu.avant[g] or (g == "up" or g == "down" or g == "left" or g == "right") and menu.repete and t >= menu.repete) then
      menu.repete = t + (menu.avant[g] and 110 or 380)
      menu.avant[g] = true
      geste(g)
      if not menu then relache = true return end
    elseif not etat[g] then menu.avant[g] = false end
  end
  dessinerMenu()
end

if not pcall(vh.hotkey, cfg.menu_key, ouvrirMenu) then vh.log("config.ini: unknown key " .. cfg.menu_key) end

local function tabulation()
  local bon, v = pcall(vh.key_down, "TAB")
  return bon and v
end

local function menuDemande(pad)
  if not pad or #boutonsMenu == 0 then return false end
  for _, b in ipairs(boutonsMenu) do
    local v = pad[b]
    if type(v) == "number" then v = v > 0.4 end
    if not v then return false end
  end
  return true
end

local clavier = pcall(vh.hotkey, cfg.key, function()
  local ped = aPied()
  if ped then agir(chercher(ped)) end
end)
if not clavier then vh.log("config.ini: unknown key " .. cfg.key) end

-- L'invite sur le corps, dessinee comme "Fouiller" et "Soulever" : meme police, meme bouton, meme anneau.
-- Croix ou A a la manette, E au clavier, a maintenir.
local croix, croixLibre = nil, false
local tx, ty = vh.buffer(16), vh.buffer(16)
local dos = {}  -- {e, os} : l'os du dos de la victime
local function placeInvite(e)  -- en pixels, sous les deux lignes du jeu
  local w, h = vh.screen()
  w, h = w or 1920, h or 1080
  local u = h / 1440
  local bon, x, y = pcall(function()
    if dos.e ~= e then dos = {e = e, os = vh.native("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", e, vh.joaat("SKEL_Spine2"))} end
    local p = dos.os and dos.os >= 0 and vh.native("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", e, dos.os) or ou(e)
    if vh.native("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", p, tx, ty) then return tx:f32(0) * w, ty:f32(0) * h + 92 * u end
  end)
  if not bon or not x then x, y = w * 0.45, h * 0.80 end
  return math.max(w * 0.05, math.min(w * 0.80, x)), math.max(h * 0.06, math.min(h * 0.92, y)), u, w, h
end
local function dessinerInvite(e, avance)
  local x, y, u = placeInvite(e)
  x, y = x / u, y / u
  disque(x, y, 30.7, 0x000000FF)
  disque(x, y, 29.2, 0x969696FF)
  if avance > 0 then
    local a = 2 * math.pi * math.min(1, avance)
    disque(x, y, 29.2, 0xFFFFFFFF, 0, math.min(a, math.pi))
    if a > math.pi then disque(x, y, 29.2, 0xFFFFFFFF, math.pi, a) end
  end
  disque(x, y, 23.3, 0x000000FF)
  if vh.pad() then bouton("a", x, y)
  else disque(x, y, 19.3, 0xFFFFFFFF) ecrire(GRAS, "E", x, y, 30, 0x000000FF, false, 1) end
  ecrire(GRAS, T.prendre, x + 38.5, y, 34, 0xFFFFFFFF, true)
end
local function maintenue(t, pad)  -- vrai une fois, quand Croix ou E a ete tenue assez longtemps, sans marcher
  local bon, e = pcall(vh.key_down, "E")
  local appuyee = pad and pad.a or bon and e
  local marche = pad and (math.abs(pad.lx or 0) > 0.35 or math.abs(pad.ly or 0) > 0.35)
  if not appuyee then croix, croixLibre = nil, true return false end
  if not croixLibre then return false end  -- elle etait deja enfoncee en arrivant : tu courais
  if marche then croix = nil return false end
  croix = croix or t
  if t - croix < APPUI then return false end
  croix, croixLibre = nil, false
  return true
end

local prochain, debut, fait, prochaineVeille, demande, prochainZoom = 0, nil, false, 0, false, 0
local prochainePolice = 0
vh.on_frame(function()
  if prochainePolice and vh.ticks() >= prochainePolice then  -- au depart, sans attendre le premier menu
    prochainePolice = vh.ticks() + 1000
    local a, b, c = prete(GRAS), prete(TITRE), prete(FIN)
    if a and b and c or vh.ticks() > 120000 then prochainePolice = nil end
  end
  couper(menu ~= nil or relache)
  if occupe then return end
  if aide and vh.ticks() >= aide.fin then congedier() end
  if vh.ticks() >= prochainZoom then
    prochainZoom = vh.ticks() + 200
    local bon, err = pcall(regarderGardeRobe)
    if not bon then gardeRobe = nil prochainZoom = vh.ticks() + 60000 vh.log("wardrobe: " .. tostring(err)) end
  end
  if vh.ticks() >= prochaineVeille then
    prochaineVeille = vh.ticks() + 300
    local bon, err = pcall(surveiller)
    if not bon then occupe = false vh.log("error: " .. tostring(err)) portee = nil end
  end
  if aEcrire and not sauvegarde and not devantGardeRobe() and vh.ticks() >= aEcrire then
    local bon, err = pcall(officialiser)
    if not bon then vh.log("error: " .. tostring(err)) end
  end
  local ok, pourquoi = pcall(garderSauvegardes)
  if not ok then vh.log("error: " .. tostring(pourquoi)) avant = nil end
  if scene then return jouer() end
  if attente and vh.ticks() >= attente.quand then
    local a = attente
    attente = nil
    return changer(nil, function() porter(a.t, a.fermee, a.fois) end)
  end
  local t = vh.ticks()
  local manette = vh.pad()
  if manette and manette.lb or tabulation() then roue = vh.ticks() end
  local veut = menuDemande(manette)
  if veut then vh.block_input("pad") end
  if veut and not demande then ouvrirMenu() end
  demande = veut
  if menu then debut, fait = nil, true return menuImage() end
  if relache then  -- le bouton qui a ferme le menu ne doit pas arriver au jeu
    local tenue = false
    for _, b in ipairs({"a", "b", "x", "y", "ls", "up", "down", "left", "right"}) do tenue = tenue or manette and manette[b] end
    if tenue then vh.block_input("pad") else relache = false end
  end
  if veut then debut, fait = nil, true return end
  if devantGardeRobe() then
    debut, fait = nil, true
    if mise and manette then  -- valider dans la liste du jeu : c'est ce choix-la qui compte
      if not manette.a then lacheA = true elseif lacheA then laisserChoix() end
    end
    if #lesTiennes() > 0 or miens then dessinerRappel() end
    return
  end
  if t >= prochain then
    prochain = t + 400
    local ped = aPied()
    cible = ped and chercher(ped) or nil
  end
  local pad = manette
  local tenu = pad ~= nil and #boutons > 0
  for _, b in ipairs(boutons) do tenu = tenu and pad[b] end
  if tenu then
    if not debut and not cible then
      local ped = aPied()
      if ped then trace(ped) end
    end
    debut = debut or t
    if not fait and (cible or miens) and t - debut >= (cible and APPUI or APPUI_R) and aPied() then
      fait = true
      agir(cible)
      return
    end
  else debut, fait = nil, false end
  if not cible then croix = nil return end
  if maintenue(t, manette) and aPied() then return agir(cible) end
  local depuis = croix or debut and not fait and debut
  dessinerInvite(cible.e, depuis and (t - depuis) / APPUI or 0)
end)
vh.on_unload(function()
  couper(false)
  congedier()
  rendre(avant)
  if scene then vh.native("TASK::CLEAR_PED_TASKS", moi(), true, false) end
end)
vh.log("Dress to Kill 1.1.0 loaded")
