-- What each tab shows. `id` is Gen1 Recomp's game id. `soon` marks a game
-- Gen1 Recomp can't run yet: its card only offers Custom Art. Once Recomp adds
-- it, remove `soon` here and add the game to R.GAMES in fe/recomp.lua.
-- `boxes` are the bundled box arts offered by Cust. Art (first = default).

local Catalog = {}

Catalog.tabs = {
  {
    id = "gen12", label = "Gen 1 & 2",
    games = {
      { id = "red", name = "Red", boxes = {
        { "North America", "na_red_box.jpg" }, { "Japan", "jp_red_box.jpg" } } },
      { id = "blue", name = "Blue", boxes = {
        { "North America", "na_blue_box.jpg" }, { "Japan", "jp_blue_box.jpg" },
        { "Green (North America style)", "na_green_box.jpg" },
        { "Green (Japan)", "jp_green_box.jpg" } } },
      { id = "yellow", name = "Yellow", boxes = {
        { "North America", "na_yellow_box.jpg" }, { "Japan", "jp_yellow_box.jpg" } } },
      { id = "gold", name = "Gold", boxes = {
        { "North America", "na_gold_box.jpg" }, { "Japan", "jp_gold_box.jpg" } } },
      { id = "silver", name = "Silver", boxes = {
        { "North America", "na_silver_box.jpg" }, { "Japan", "jp_silver_box.jpg" } } },
      { id = "crystal", name = "Crystal", boxes = {
        { "North America", "na_crystal_box.jpg" }, { "Japan", "jp_crystal_box.jpg" } } },
    },
  },
  {
    id = "gen3", label = "Gen 3",
    games = {
      { id = "firered", name = "Fire Red", boxes = {
        { "North America", "na_firered_box.jpg" }, { "Japan", "jp_firered_box.jpg" } } },
      { id = "leafgreen", name = "Leaf Green", boxes = {
        { "North America", "na_leafgreen_box.jpg" }, { "Japan", "jp_leafgreen_box.jpg" } } },
      { id = "ruby", name = "Ruby", boxes = {
        { "North America", "na_ruby_box.jpg" }, { "Japan", "jp_ruby_box.jpg" } } },
      { id = "sapphire", name = "Sapphire", boxes = {
        { "North America", "na_sapphire_box.jpg" }, { "Japan", "jp_sapphire_box.jpg" } } },
      { id = "emerald", name = "Emerald", boxes = {
        { "North America", "na_emerald_box.jpg" }, { "Japan", "jp_emerald_box.jpg" } } },
    },
  },
  {
    id = "gen4", label = "Gen 4",
    games = {
      { id = "heartgold", name = "Heart Gold", boxes = {
        { "North America", "na_heartgold_box.jpg" }, { "Japan", "jp_heartgold_box.jpg" } } },
      { id = "soulsilver", name = "Soul Silver", boxes = {
        { "North America", "na_soulsilver_box.jpg" }, { "Japan", "jp_sousilver_box.jpg" } } },
      { id = "diamond", name = "Diamond", soon = true, boxes = {
        { "North America", "na_diamond_box.jpg" }, { "Japan", "jp_diamond_box.png" } } },
      { id = "pearl", name = "Pearl", soon = true, boxes = {
        { "North America", "na_pearl_box.jpg" }, { "Japan", "jp_pearl_box.jpg" } } },
      { id = "platinum", name = "Platinum", soon = true, boxes = {
        { "North America", "na_platinum_box.jpg" }, { "Japan", "jp_platinum_box.png" } } },
    },
  },
  {
    id = "gen5", label = "Gen 5",
    games = {
      { id = "black", name = "Black", boxes = {
        { "North America", "na_black_box.png" }, { "Japan", "jp_black_box.jpg" } } },
      { id = "white", name = "White", boxes = {
        { "North America", "na_white_box.jpg" }, { "Japan", "jp_white_box.jpg" } } },
      { id = "black2", name = "Black 2", soon = true, boxes = {
        { "North America", "na_black2_box.jpg" }, { "Japan", "jp_black2_box.jpg" } } },
      { id = "white2", name = "White 2", soon = true, boxes = {
        { "North America", "na_white2_box.jpg" }, { "Japan", "jp_white2_box.jpg" } } },
    },
  },
  { id = "mods", label = "Mods" },
  { id = "launch", label = "Launch G1R" },
}

Catalog.byId = {}
for _, tab in ipairs(Catalog.tabs) do
  for _, g in ipairs(tab.games or {}) do
    Catalog.byId[g.id] = g
  end
end

-- Short labels for the Mods tab's "Show for" chips.
Catalog.modGames = {
  { "red", "Red" }, { "blue", "Blue" }, { "yellow", "Yellow" }, { "gold", "Gold" },
  { "silver", "Silver" }, { "crystal", "Crystal" }, { "firered", "FireRed" },
  { "leafgreen", "LeafGreen" }, { "ruby", "Ruby" }, { "sapphire", "Sapphire" },
  { "emerald", "Emerald" },
}

return Catalog
