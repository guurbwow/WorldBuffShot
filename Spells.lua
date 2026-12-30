local _, ns = ...

-- Buffs tracked by default. A buff matches by ID or by name, so variants that share
-- a name under another ID are covered too.
ns.DEFAULT_BUFFS = {
    15366,  -- Songflower Serenade
    16609,  -- Warchief's Blessing
    22888,  -- Rallying Cry of the Dragonslayer
    24425,  -- Spirit of Zandalar
    460939, -- Might of Stormwind
    -- Sayge's Dark Fortune (Darkmoon Faire)
    23768,  -- Damage
    23769,  -- Resistance
    23767,  -- Armor
    23766,  -- Intelligence
    23738,  -- Spirit
    23737,  -- Stamina
    23735,  -- Strength
    23736,  -- Agility
    -- Dire Maul
    22818,  -- Mol'dar's Moxie
    22817,  -- Fengus' Ferocity
    22820,  -- Slip'kik's Savvy
    -- Blasted Lands
    10667,  -- Rage of Ages
    10668,  -- Spirit of Boar
    10669,  -- Strike of the Scorpok
    10693,  -- Spiritual Domination
    -- Jujus
    16329,  -- Might
    16323,  -- Power
    16322,  -- Flurry
    12450,  -- Flurry (ID used by the original WeakAura)
    16327,  -- Guile
    16321,  -- Escape
    16325,  -- Chill
    16326,  -- Ember
    -- Miscellaneous
    17038,  -- Winterfall Firewater
    15123,  -- Resist Fire (UBRS)
    24382,  -- Spirit of Zanza
    24383,  -- Swiftness of Zanza
    24417,  -- Sheen of Zanza
    -- Season of Discovery
    438536, -- Spark of Inspiration
    446698, -- Fervor of the Temple Explorer
    430352, -- Ashenvale Rallying Cry
    430947, -- Boon of Blackfathom
}
