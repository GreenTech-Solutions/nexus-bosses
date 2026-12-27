-- The codex of the signal: the stages and their bosses on the left (killed, log found), the page of the chosen boss on
-- the right. Without a log the page shows the main mechanic and log location; a found log adds resistances and answers.

local cfg = require("lib.nb_data")
local progress = require("scripts.nb_progress")
local expedition = require("scripts.nb_expedition")
local bearing = require("scripts.nb_bearing")
local story = require("scripts.nb_story")
local resistance = require("scripts.nb_resist")
local colossus = require("scripts.bosses.colossus")

local M = {}

local MUTED = { r = 0.6, g = 0.6, b = 0.6 } -- what is not found yet

local NAME = "nexus_bosses_codex"
local CLOSE = "nexus_bosses_codex_close"
local BOSS = "nexus_bosses_codex_boss_"
local PAGE_WIDTH = 440
local VARIANT_WIDTH = 140 -- a column of the table of the Colossus
local FRAME_HEIGHT = 90 -- the title bar and the paddings around the page

---@param player LuaPlayer
---@return LuaGuiElement|nil
local function frame_of(player)
  return player.gui.screen[NAME]
end

---@param parent LuaGuiElement
---@param caption LocalisedString
---@param style string|nil
local function paragraph(parent, caption, style)
  local label = parent.add({ type = "label", caption = caption, style = style })
  label.style.single_line = false
  label.style.maximal_width = PAGE_WIDTH
  return label
end

local EXPEDITION = "expedition"

---One line of tactics: a bold label and its text in one wrapped paragraph.
---@param page LuaGuiElement
---@param label LocalisedString
---@param value LocalisedString
local function tactics_row(page, label, value)
  paragraph(page, { "", "[font=default-bold]", label, "[/font]  ", value })
end

---@param page LuaGuiElement
---@param boss_id string
---@param force_name string
local function add_tactics(page, boss_id, force_name)
  if boss_id == "colossus" then
    paragraph(page, { "nexus-bosses.codex-variants" }, "caption_label")
    local variants = page.add({ type = "table", column_count = 3 })
    variants.add({ type = "label", caption = { "nexus-bosses.codex-variant-name" }, style = "caption_label" })
    variants.add({ type = "label", caption = { "nexus-bosses.codex-weak" }, style = "caption_label" })
    variants.add({ type = "label", caption = { "nexus-bosses.codex-variant-attack" }, style = "caption_label" })
    local defeated = progress.colossus_variants(force_name)
    for _, variant in ipairs(cfg.COLOSSUS_VARIANTS) do
      local entity = cfg.COLOSSUS_PREFIX .. variant.id
      local weak = resistance.of(entity)
      local marks = defeated[variant.id] and "[img=utility/check_mark_green] " or ""
      variants.add({ type = "label", caption = { "", marks, { "entity-name." .. entity } } })
      variants.add({ type = "label", caption = resistance.list_caption(weak) })
      variants.add({ type = "label", caption = { "nexus-bosses.colossus-attack-" .. variant.id } })
    end
    for _, cell in ipairs(variants.children) do
      cell.style.single_line = false
      cell.style.maximal_width = VARIANT_WIDTH
    end
  else
    local spec = cfg.BOSSES[boss_id]
    if spec.entities then
      for _, entity in ipairs(spec.entities) do
        tactics_row(page, { "entity-name." .. entity }, resistance.caption(entity))
      end
    else
      local weak, strong = resistance.of(spec.entity)
      tactics_row(page, { "nexus-bosses.codex-weak" }, resistance.list_caption(weak))
      tactics_row(page, { "nexus-bosses.codex-strong" }, resistance.list_caption(strong))
    end
  end

  tactics_row(page, { "nexus-bosses.codex-mechanic" }, { "nexus-bosses.mechanic-" .. boss_id })
  tactics_row(page, { "nexus-bosses.codex-answer" }, { "nexus-bosses.answer-" .. boss_id })
end

---The page of the expedition: the prologue from its camp and the epilogue from the last stand of its commander.
---@param page LuaGuiElement
---@param force_name string
local function fill_expedition(page, force_name)
  page.clear()
  paragraph(page, { "nexus-bosses.codex-expedition-title" }, "heading_2_label")
  paragraph(page, { "nexus-bosses.codex-expedition-intro" })
  page.add({ type = "line" })
  if story.is_found(force_name, "camp") then
    paragraph(page, { "nexus-bosses.log-camp" })
  else
    paragraph(page, { "nexus-bosses.codex-no-camp" }).style.font_color = MUTED
  end
  page.add({ type = "line" })
  local last_stand = story.is_found(force_name, "last_stand")
  if last_stand then
    paragraph(page, { "nexus-bosses.log-last-stand" })
  else
    paragraph(page, { "nexus-bosses.codex-no-last-stand" }).style.font_color = MUTED
  end
  -- the vault can be opened before the last stand is found: its log shows once found, its hint after the last stand
  if story.is_found(force_name, "vault") then
    page.add({ type = "line" })
    paragraph(page, { "nexus-bosses.log-vault" })
  elseif last_stand then
    page.add({ type = "line" })
    paragraph(page, { "nexus-bosses.codex-no-vault" }).style.font_color = MUTED
  end
end

---@param page LuaGuiElement
---@param force_name string
---@param boss_id string
local function fill_page(page, force_name, boss_id)
  if boss_id == EXPEDITION then
    return fill_expedition(page, force_name)
  end
  page.clear()
  local boss = cfg.BOSSES[boss_id]
  local stage = cfg.CIRCLES[boss.circle].stage
  paragraph(page, { "", { "nexus-bosses.boss-" .. boss_id }, " · ", { "nexus-bosses.stage-" .. stage } }, "heading_2_label")
  page.add({ type = "line" })
  local has_log = expedition.has_log(force_name, boss_id)
  if has_log then
    paragraph(page, { "nexus-bosses.log-" .. boss_id })
  else
    paragraph(page, { "nexus-bosses.mechanic-" .. boss_id })
    paragraph(page, { "nexus-bosses.codex-no-log" }).style.font_color = MUTED
  end
  if boss_id == "colossus" then
    local variant = colossus.ensure_next(force_name)
    paragraph(page, { "nexus-bosses.codex-colossus-next", { "entity-name." .. cfg.COLOSSUS_PREFIX .. variant } })
  end
  if has_log then
    add_tactics(page, boss_id, force_name)
  end
  page.add({ type = "line" })
  paragraph(page, { progress.is_defeated(force_name, boss_id) and "nexus-bosses.codex-defeated" or "nexus-bosses.codex-alive" })
  local lair = bearing.lair_position(boss_id)
  if lair and bearing.is_found(force_name, boss_id) then
    local x, y = lair.x, lair.y
    local wins = bearing.wins_of(force_name, boss_id)
    local pylon_quality = bearing.pylon_quality(force_name, boss_id)
    local quality = pylon_quality or bearing.next_quality(force_name, boss_id)
    local frequency = bearing.lair_frequency(force_name, boss_id)
    paragraph(page, { "nexus-bosses.codex-lair", math.floor(x), math.floor(y), cfg.PLANET, wins,
      string.format("[item=%s,quality=%s]", cfg.trophy_name(boss_id), quality) })
    if pylon_quality then
      paragraph(page, { "nexus-bosses.codex-lair-pylon-trade" })
    end
    paragraph(page, { "nexus-bosses.codex-lair-hard", math.floor((frequency - 1) * 100) })
  else
    local technology = game.forces[force_name].technologies[cfg.BEARING_TECH]
    if technology and technology.researched then
      paragraph(page, { "nexus-bosses.codex-no-lair" }).style.font_color = MUTED
    end
  end
end

---@param player LuaPlayer
---@param selected string|nil boss id
function M.open(player, selected)
  local old = frame_of(player)
  if old then
    old.destroy()
  end
  local force_name = player.force.name --[[@as string]]
  selected = selected or cfg.ORDER[1] --[[@as string]]

  local frame = player.gui.screen.add({ type = "frame", name = NAME, direction = "vertical" })
  local titlebar = frame.add({ type = "flow", direction = "horizontal" })
  titlebar.drag_target = frame
  titlebar.add({ type = "label", caption = { "nexus-bosses.codex-title" }, style = "frame_title", ignored_by_interaction = true })
  local filler = titlebar.add({ type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true })
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  titlebar.add({ type = "sprite-button", name = CLOSE, sprite = "utility/close", style = "frame_action_button" })

  local body = frame.add({ type = "flow", direction = "horizontal" })
  local list = body.add({ type = "frame", direction = "vertical", style = "inside_deep_frame" })
  list.style.padding = 8
  local intro = list.add({
    type = "button",
    name = BOSS .. EXPEDITION,
    caption = { "", story.is_found(force_name, "camp") and "[img=utility/check_mark_green] " or "",
      { "nexus-bosses.codex-expedition-title" } },
    tags = { boss = EXPEDITION },
  })
  intro.style.horizontally_stretchable = true
  intro.style.minimal_width = 220
  intro.toggled = selected == EXPEDITION
  for _, circle in ipairs(cfg.CIRCLES) do
    list.add({ type = "label", caption = { "nexus-bosses.stage-" .. circle.stage }, style = "caption_label" })
    for _, id in ipairs(circle.bosses) do
      local marks = (progress.is_defeated(force_name, id) and "[img=utility/check_mark_green] " or "")
        .. (expedition.has_log(force_name, id) and "[item=nexus-trophy-" .. id .. "] " or "")
      local button = list.add({
        type = "button",
        name = BOSS .. id,
        caption = { "", marks, { "nexus-bosses.boss-" .. id } },
        tags = { boss = id },
      })
      button.style.horizontally_stretchable = true
      button.style.minimal_width = 220
      button.toggled = id == selected
    end
  end
  local page = body.add({ type = "frame", name = "page", direction = "vertical", style = "inside_shallow_frame_with_padding" })
  page.style.width = PAGE_WIDTH + 24
  page.style.vertically_stretchable = true
  -- a high interface scale leaves less room than a long page needs
  local content = page.add({ type = "scroll-pane", name = "content", horizontal_scroll_policy = "never" })
  content.style.maximal_height = math.max(200,
    math.floor(player.display_resolution.height / player.display_scale) - FRAME_HEIGHT)
  fill_page(content, force_name, selected)

  frame.force_auto_center()
  player.opened = frame
end

---@param player LuaPlayer
function M.toggle(player)
  local frame = frame_of(player)
  if frame then
    frame.destroy()
  else
    M.open(player)
  end
end

---@param event EventData.on_gui_click
function M.on_gui_click(event)
  local element = event.element
  if not (element and element.valid) then
    return
  end
  local player = game.get_player(event.player_index) --[[@as LuaPlayer]]
  if element.name == CLOSE then
    local frame = frame_of(player)
    if frame then
      frame.destroy()
    end
  elseif element.name:sub(1, #BOSS) == BOSS then
    M.open(player, element.tags.boss --[[@as string]])
  end
end

---@param event EventData.on_gui_closed
function M.on_gui_closed(event)
  local element = event.element
  if element and element.valid and element.name == NAME then
    element.destroy()
  end
end

return M
